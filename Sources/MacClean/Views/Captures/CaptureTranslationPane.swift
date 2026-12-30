import MacCleanKit
import NaturalLanguage
import SwiftUI
import Translation

/// Each result panel owns its language choices and translation task. Screenshots
/// stay in the OCR pipeline. Only the editable transcript goes to Translation.
@available(macOS 15, *)
struct CaptureTranslationPane<Original: View>: View {
    let text: String
    let waiting: Bool
    @Binding var translation: String
    let original: Original

    private struct Query: Equatable {
        let text: String
        let source: String
        let target: String
        let attempt: Int
    }

    private struct Job: Identifiable {
        let id = UUID()
        let query: Query
        let source: Locale.Language
        let target: Locale.Language
    }

    @State private var source = ""
    @State private var target = ""
    @State private var detected = ""
    @State private var languages: [String] = []
    @State private var attempt = 0
    @State private var job: Job?
    @State private var problem: String?
    @State private var needsDownload = false

    private var query: Query {
        Query(text: text.trimmingCharacters(in: .whitespacesAndNewlines), source: source, target: target, attempt: attempt)
    }

    private var input: String { source.isEmpty ? detected : source }
    private var output: String {
        if !target.isEmpty { return target }
        return input.hasPrefix("zh") ? "en" : "zh-Hans"
    }

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 8) {
                languageMenu(original: true)
                original
            }
            VStack(spacing: 8) {
                languageMenu(original: false)
                result
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(14).toolSurface()
                    .taskStage(translation.isEmpty && problem == nil)
            }
        }
        .task {
            let supported = await supportedTranslationLanguages()
            guard !Task.isCancelled else { return }
            languages = Array(Set(supported.map { Self.identifier($0) }))
                .sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
        }
        .task(id: query) { await schedule(query) }
        .background {
            // Give each edit its own session, even if the language pair didn't
            // change. An old completion must never replace a newer translation.
            if let job, job.query == query {
                Color.clear
                    .translationTask(source: job.source, target: job.target, action: translateText(job.query.text) { response in
                        guard !Task.isCancelled, self.job?.id == job.id else { return }
                        switch response {
                        case .success(let translated) where !translated.isEmpty:
                            translation = translated
                        case .success:
                            problem = L10n.tr("未得到译文，请调整原文后重试。", "No translation. Edit the text and try again.")
                        case .failure(let error):
                            problem = message(for: error)
                        }
                    })
                    .id(job.id)
            }
        }
    }

    @ViewBuilder private var result: some View {
        if let problem {
            ScrollView {
                VStack(spacing: 10) {
                    TaskResultMark(systemName: "exclamationmark.circle", tint: .orange, size: 23)
                    Text(problem).multilineTextAlignment(.center).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(L10n.tr("重试", "Retry")) { attempt += 1 }
                        .buttonStyle(ToolActionStyle(.secondary, compact: true))
                }.frame(maxWidth: .infinity).padding(.top, 12)
            }
        } else if waiting || query.text.isEmpty {
            Text(waiting ? L10n.tr("等待识别…", "Waiting for text…") : L10n.tr("没有可翻译的文字", "No text to translate"))
                .foregroundStyle(.secondary)
        } else if translation.isEmpty {
            TaskActivity(L10n.tr("正在翻译…", "Translating…"),
                         detail: needsDownload ? L10n.tr("首次使用请在系统提示中下载语言包", "Allow the system to download the languages on first use.") : nil)
                .frame(maxWidth: 320)
        } else {
            ScrollView {
                Text(verbatim: translation).textSelection(.enabled)
                    .font(.system(size: 14)).lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.id(job?.id)
        }
    }

    private func languageMenu(original: Bool) -> some View {
        let selection = original ? $source : $target
        let current = original ? input : output
        let auto = original ? L10n.tr("自动检测", "Detect language") : L10n.tr("自动中英互译", "Auto (Chinese / English)")
        let label = original ? L10n.tr("原文", "Original") : L10n.tr("译文", "Translation")
        let prefix = selection.wrappedValue.isEmpty ? L10n.tr("自动 · ", "Auto · ") : ""
        let title = current.isEmpty ? auto : prefix + name(current)
        return HStack(spacing: 6) {
            Text(label).font(.callout).foregroundStyle(.secondary)
            Spacer(minLength: 2)
            Menu {
                Picker(label, selection: selection) {
                    Text(auto).tag("")
                    Divider()
                    ForEach(languages, id: \.self) { id in
                        Text(name(id)).tag(id)
                    }
                }.pickerStyle(.inline)
            } label: {
                Text(title).fontWeight(.medium).lineLimit(1)
            }
            .menuStyle(.borderlessButton).fixedSize(horizontal: true, vertical: false)
            .frame(minHeight: 25)
            .accessibilityLabel(label + " " + title)
        }.padding(.horizontal, 4)
    }

    private func name(_ id: String) -> String {
        let locale = Locale(identifier: AppLanguage.current.localeIdentifier)
        return locale.localizedString(forIdentifier: id) ?? id
    }

    private static func identifier(_ language: Locale.Language) -> String {
        if language.languageCode?.identifier == "zh" {
            return language.script?.identifier == "Hant" ? "zh-Hant" : "zh-Hans"
        }
        return language.minimalIdentifier
    }

    // Menus contain many isolated product names, numbers and units. Use
    // script evidence before passing that noisy text to the language model.
    private static func sourceLanguage(_ text: String) -> NLLanguage? {
        let sample = String(text.prefix(3000))
        var han = ""
        var others = 0
        var hasKanaOrHangul = false
        for scalar in sample.unicodeScalars where scalar.properties.isAlphabetic {
            switch scalar.value {
            case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0x20000...0x2FA1F:
                han.unicodeScalars.append(scalar)
            case 0x3040...0x30FF, 0x31F0...0x31FF, 0xAC00...0xD7AF, 0xFF66...0xFF9F:
                hasKanaOrHangul = true
            default:
                others += 1
            }
        }
        if !hasKanaOrHangul, han.count >= 2, han.count * 3 >= others {
            return NLLanguageRecognizer.dominantLanguage(for: han) == .traditionalChinese
                ? .traditionalChinese : .simplifiedChinese
        }
        let words = sample.split { !$0.isLetter }.joined(separator: " ")
        return NLLanguageRecognizer.dominantLanguage(for: words)
    }

    private func schedule(_ request: Query) async {
        job = nil
        translation = ""
        problem = nil
        needsDownload = false
        detected = ""
        guard !request.text.isEmpty else { return }
        // Debounce edits to the recognized text before handing them to macOS.
        do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
        guard !Task.isCancelled else { return }
        guard request.text.contains(where: \.isLetter) else {
            problem = L10n.tr("只识别到数字或符号，请选择包含文字的区域。", "Select an area containing words to translate.")
            return
        }
        if request.source.isEmpty {
            guard let language = Self.sourceLanguage(request.text) else {
                problem = L10n.tr("无法判断语言，请在原文上方选择语言。", "Select the language above the original text.")
                return
            }
            detected = Self.identifier(Locale.Language(identifier: language.rawValue))
        }
        let from = Locale.Language(identifier: input)
        let to = Locale.Language(identifier: output)
        guard from.languageCode != to.languageCode else {
            problem = L10n.tr("原文和译文语言相同，请更换目标语言。", "Choose a different target language.")
            return
        }
        let status = await LanguageAvailability().status(from: from, to: to)
        guard !Task.isCancelled else { return }
        guard status != .unsupported else {
            problem = L10n.tr("系统暂不支持这组语言，请检查原文语言或更换目标语言。",
                              "This language pair is unavailable. Check the source or choose another target.")
            return
        }
        needsDownload = status == .supported
        job = Job(query: request, source: from, target: to)
    }

    private func message(for error: Error) -> String {
        switch error {
        case TranslationError.unableToIdentifyLanguage:
            L10n.tr("请选择原文的语言后重试。", "Select the source language and try again.")
        case TranslationError.unsupportedLanguagePairing, TranslationError.unsupportedSourceLanguage,
             TranslationError.unsupportedTargetLanguage:
            L10n.tr("系统不支持这组语言，请更换语言。", "Choose a supported language pair.")
        case is CancellationError:
            L10n.tr("已取消翻译，可重试。", "Translation cancelled. Try again when ready.")
        default:
            needsDownload ? L10n.tr("语言包尚未就绪，请联网下载后重试。", "Check your connection and download the languages to retry.")
                          : error.localizedDescription
        }
    }
}

// Keep the non-Sendable session within the system-provided task. Only the
// resulting string or error crosses back to the view on the main actor.
@available(macOS 15, *)
private func translateText(_ text: String, completion: @escaping @MainActor (Result<String, Error>) -> Void)
    -> (TranslationSession) async -> Void {
    { session in
        do {
            let response = try await session.translate(text)
            await completion(.success(response.targetText))
        } catch {
            await completion(.failure(error))
        }
    }
}

@available(macOS 15, *)
private func supportedTranslationLanguages() async -> [Locale.Language] {
    await LanguageAvailability().supportedLanguages
}
