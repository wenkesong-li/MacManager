import SwiftUI
import AppKit
import MacCleanKit
import UniformTypeIdentifiers

struct ArchivesView: View {
    @Environment(AppState.self) private var appState
    @State private var extracting = false
    @State private var sources: [URL] = []
    @State private var format = ArchiveFormat.zip
    @State private var level = ArchiveLevel.balanced
    @AppStorage("archiveVerifyAfterWriting") private var verifyAfterWriting = false
    @AppStorage("archiveCollapseRoot") private var collapseMatchingRoot = true
    @AppStorage("archiveRevealOutput") private var revealOutput = false
    @State private var encryptZIP = false
    @State private var sharedPassword = false
    @State private var passwordPrompt: PasswordPrompt?
    @State private var verified = false
    @State private var batch: [ArchiveBatchEntry] = []
    @State private var preview: ArchivePreview?
    @State private var selected: Set<String> = []
    @State private var folder: URL?
    @State private var name = ""
    @State private var search = ""
    @State private var targeted = false
    @State private var progress: Progress?
    @State private var status = ""
    @State private var error = ""
    @State private var output: URL?

    private enum PasswordPrompt: Identifiable {
        case create, extract, verify, batchExtract, batchVerify
        var id: Self { self }
        var isBatch: Bool { self == .batchExtract || self == .batchVerify }
    }

    private var batching: Bool { extracting && !batch.isEmpty }
    private var ready: Bool { extracting ? preview != nil || batching : !sources.isEmpty }
    private var remaining: Int { batch.lazy.filter { $0.output == nil }.count }

    var body: some View {
        VStack(spacing: 12) {
            ToolHeadingLayout(spacing: 9) {
                ToolHeader(item: .archives, subtitle: L10n.tr("单包预览与选择解压，多包批量校验与解压", "Preview one archive or verify and extract several at once"))
                Menu {
                    Toggle(L10n.tr("合并同名外层文件夹", "Collapse matching top-level folder"), isOn: $collapseMatchingRoot)
                    Toggle(L10n.tr("完成后在访达中显示", "Show in Finder when done"), isOn: $revealOutput)
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 32, height: 32).contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .modifier(ToolFeedback(radius: 8, tint: .managerAccent))
                .help(L10n.tr("压缩与解压选项", "Archive options"))
                .accessibilityLabel(L10n.tr("压缩与解压选项", "Archive options"))
                .disabled(progress != nil)
                ShortcutSettingsLink()
                ToolFilter(title: L10n.tr("操作", "Operation"), selection: $extracting, options: [
                    .init(false, L10n.tr("压缩", "Compress"), "archivebox"),
                    .init(true, L10n.tr("解压", "Extract"), "square.and.arrow.up")
                ])
                .disabled(progress != nil)
                .onChange(of: extracting) { _, _ in resetOutput() }
            }
            Group {
                if let progress {
                    working(progress)
                } else if let output {
                    completed(output)
                } else if batching {
                    queue
                } else if extracting, let preview {
                    contents(preview)
                } else if !extracting && !sources.isEmpty {
                    inputs
                } else {
                    FitOrScroll { empty.padding(12) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .taskStage(progress != nil)
            .toolSurface()
            .overlay {
                if progress == nil && (!ready || targeted) {
                    RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.managerAccent.opacity(targeted ? 1 : 0.4),
                        style: StrokeStyle(lineWidth: targeted ? 2 : 1, dash: [6, 5]))
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .dropDestination(for: URL.self) { urls, _ in
                guard progress == nil, !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return false }
                if !ready || output != nil { startSelection(urls) }
                else { accept(urls) }
                return true
            } isTargeted: { targeted = $0 }
            if ready && progress == nil && output == nil { destination }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .task(id: appState.archivePickerRequest) {
            guard let extract = appState.archivePickerRequest else { return }
            appState.archivePickerRequest = nil
            guard progress == nil, NSApp.modalWindow == nil else { return }
            choose(newJobExtracting: extract)
        }
        .task(id: appState.incomingFiles) {
            guard !appState.incomingFiles.isEmpty else { return }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            let urls = appState.incomingFiles
            appState.incomingFiles = []
            guard progress == nil else {
                error = L10n.tr("请等待当前任务完成后重新选择文件。", "Wait for the current job to finish and select the files again.")
                return
            }
            startSelection(urls)
        }
        .sheet(item: $passwordPrompt) { prompt in
            ArchivePasswordView(creating: prompt == .create, batch: prompt.isBatch) { password in
                switch prompt {
                case .create, .extract, .batchExtract: start(password: password)
                case .verify: if let preview { verify(preview, password: password) }
                case .batchVerify: processBatch(.verify, password: password)
                }
            }
        }
        .alert(L10n.tr("无法处理所选文件", "Unable to process files"),
               isPresented: Binding(get: { !error.isEmpty }, set: { if !$0 { error = "" } })) {
            Button(L10n.tr("好", "OK"), role: .cancel) { error = "" }
        } message: { Text(verbatim: error) }
    }

    private var empty: some View {
        VStack(spacing: 13) {
            ManagerSymbol(extracting ? "archivebox.fill" : "folder.badge.plus")
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(Color.managerAccent)
                .frame(width: 90, height: 78)
                .background(Color.managerAccent.opacity(targeted ? 0.19 : 0.09), in: RoundedRectangle(cornerRadius: 23))
            Text(targeted ? L10n.tr("松开以添加文件", "Release to add files")
                 : extracting ? L10n.tr("拖入一个或多个压缩包", "Drop one or more archives")
                            : L10n.tr("拖入文件或文件夹", "Drop files or folders here"))
                .font(.title2.bold()).multilineTextAlignment(.center)
            Text(extracting ? "ZIP · 7z · TAR · TAR.GZ · TAR.BZ2 · TAR.XZ · RAR" : "ZIP · 7z · TAR.GZ")
                .font(.callout).foregroundStyle(.secondary)
                .environment(\.layoutDirection, .leftToRight)
            Button { choose() } label: {
                Label(extracting ? L10n.tr("选择压缩包", "Choose archives") : L10n.tr("添加文件或文件夹", "Add files or folders"),
                      managerSymbol: "plus")
            }.buttonStyle(ToolActionStyle(.primary)).padding(.top, 4)
        }
    }

    private var inputs: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L10n.format("已添加 \(sources.count) 项", "\(sources.count) items")).font(.headline)
                Spacer()
                Button(L10n.tr("清空", "Clear")) { sources = []; resetOutput() }
                Button { choose() } label: { Label(L10n.tr("继续添加", "Add more"), managerSymbol: "plus") }
            }.buttonStyle(ToolActionStyle(.secondary, compact: true)).padding(12)
            Divider()
            List(sources, id: \.path) { url in
                HStack(spacing: 10) {
                    Button { reveal(url) } label: {
                        HStack(spacing: 12) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 32, height: 32)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: url.lastPathComponent).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                                Text(verbatim: abbreviated(url.deletingLastPathComponent()))
                                    .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                        }.padding(.vertical, 6).contentShape(Rectangle())
                    }.buttonStyle(.plain).modifier(ToolFeedback(radius: 8, tint: .managerAccent)).help(url.path)
                    .accessibilityHint(L10n.tr("在访达中显示", "Show in Finder"))
                    Button {
                        sources.removeAll { $0 == url }
                        if sources.isEmpty { resetOutput() }
                    } label: { ManagerSymbol("xmark") }
                        .buttonStyle(ToolIconStyle()).help(L10n.tr("移出列表", "Remove from list"))
                        .accessibilityLabel(L10n.tr("移出列表", "Remove from list"))
                        .accessibilityValue(url.lastPathComponent)
                }
            }.listStyle(.inset).scrollContentBackground(.hidden)
        }
    }

    private func contents(_ archive: ArchivePreview) -> some View {
        let rows = search.isEmpty ? archive.items : archive.items.filter { $0.path.localizedCaseInsensitiveContains(search) }
        return VStack(spacing: 0) {
            ToolHeadingLayout(minimumTitleWidth: 150) {
                Label(archive.url.lastPathComponent, managerSymbol: archive.encrypted ? "lock.fill" : "doc.zipper")
                    .font(.headline).lineLimit(1).truncationMode(.middle).help(archive.url.path)
                Text(FileSizeFormatter.format(archive.packedBytes) + " → " + FileSizeFormatter.format(archive.bytes))
                    .font(.callout).foregroundStyle(.secondary).fixedSize()
                    .help(L10n.tr("压缩包大小与展开大小", "Archive size and unpacked size"))
                Button {
                    if archive.encrypted { passwordPrompt = .verify } else { verify(archive) }
                } label: {
                    Label(verified ? L10n.tr("校验通过", "Verified") : L10n.tr("校验", "Verify"),
                          managerSymbol: verified ? "checkmark.seal.fill" : "checkmark.shield")
                }.help(L10n.tr("读取整个压缩包，检查是否损坏，不写入文件。", "Read every entry without extracting files."))
                Button(L10n.tr("更换", "Change")) { choose() }
            }.buttonStyle(ToolActionStyle(.secondary, compact: true)).padding(12)
            ToolHeadingLayout(minimumTitleWidth: 172) {
                ToolSearchField(L10n.tr("筛选文件路径", "Filter paths"), text: $search).frame(idealWidth: 200)
                Text(L10n.format("已选 \(selected.count) / \(archive.items.count)", "\(selected.count) / \(archive.items.count) selected"))
                    .font(.callout.monospacedDigit()).foregroundStyle(Color.managerMuted)
                    .help(L10n.tr("包含筛选后隐藏的已选条目", "Includes selected entries hidden by the filter"))
                Button(search.isEmpty ? L10n.tr("全选", "Select all") : L10n.tr("仅选结果", "Only results")) {
                    selected = Set(rows.map(\.id))
                }.disabled(rows.isEmpty)
                Button(L10n.tr("清空选择", "Clear")) { selected.removeAll() }.disabled(selected.isEmpty)
            }.buttonStyle(ToolActionStyle(.secondary, compact: true)).padding(.horizontal, 12).padding(.bottom, 10)
            Divider()
            List(rows) { item in
                Toggle(isOn: Binding(get: { selected.contains(item.id) }, set: { on in
                    updateSelection(item, on: on, in: archive)
                })) {
                    HStack(spacing: 9) {
                        ManagerSymbol(item.directory ? "folder.fill" : item.encrypted ? "lock.fill" : "doc").foregroundStyle(Color.managerAccent).frame(width: 18)
                        Text(verbatim: item.path).lineLimit(1).truncationMode(.middle).help(item.path)
                        Spacer()
                        if !item.directory {
                            Text(FileSizeFormatter.format(item.size)).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 5)
                }.toggleStyle(ToolRowToggleStyle())
            }
            .listStyle(.inset).scrollContentBackground(.hidden)
            .overlay {
                if rows.isEmpty {
                    VStack(spacing: 10) {
                        if search.isEmpty {
                            Label(L10n.tr("压缩包中没有文件", "This archive is empty"), managerSymbol: "archivebox")
                        } else {
                            Label(L10n.tr("没有匹配的条目", "No matching entries"), managerSymbol: "magnifyingglass")
                            Button(L10n.tr("清空筛选", "Clear filter")) { search = "" }
                                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                        }
                    }.foregroundStyle(Color.managerMuted)
                }
            }
        }
    }

    private func updateSelection(_ item: ArchiveItem, on: Bool, in archive: ArchivePreview) {
        var edited = selected
        if on {
            edited.insert(item.path)
        } else {
            edited.remove(item.path)
            var parent = (item.path as NSString).deletingLastPathComponent
            while !parent.isEmpty {
                edited.remove(parent)
                parent = (parent as NSString).deletingLastPathComponent
            }
        }
        if item.directory {
            let prefix = item.path + "/"
            for child in archive.items where child.path.hasPrefix(prefix) {
                if on { edited.insert(child.path) } else { edited.remove(child.path) }
            }
        }
        selected = edited
    }

    private var queue: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L10n.format("批量处理 · \(batch.count) 个包", "Batch · \(batch.count) archives")).font(.headline)
                Spacer()
                Button(L10n.tr("清空", "Clear")) { clearExtraction() }
                Button { choose() } label: {
                    Label(L10n.tr("继续添加", "Add more"), managerSymbol: "plus")
                }
            }.buttonStyle(ToolActionStyle(.secondary, compact: true)).padding(12)
            Divider()
            List(batch) { row in
                ArchiveQueueRow(entry: row) {
                    batch.removeAll { $0.id == row.id }
                    if batch.isEmpty { clearExtraction() }
                }
            }.listStyle(.inset).scrollContentBackground(.hidden)
            Divider()
            ToolHeadingLayout(minimumTitleWidth: 180) {
                Text(batchSummary).font(.callout).foregroundStyle(Color.managerMuted).monospacedDigit().fixedSize(horizontal: false, vertical: true)
                if remaining > 0 {
                    Toggle(L10n.tr("统一密码", "Shared password"), isOn: $sharedPassword)
                        .toggleStyle(.checkbox)
                        .help(L10n.tr("批量校验或解压时，为所有加密 ZIP 输入同一密码。", "Use one password for all encrypted ZIPs in this batch."))
                    Button {
                        if sharedPassword { passwordPrompt = .batchVerify } else { processBatch(.verify) }
                    } label: {
                        Label(L10n.tr("批量校验", "Verify pending"), managerSymbol: "checkmark.shield")
                    }
                    .buttonStyle(ToolActionStyle(.secondary, compact: true))
                    .help(L10n.tr("仅检查尚未解压的压缩包，不写入文件。", "Test archives not yet extracted without writing files."))
                }
            }.padding(12)
        }
    }

    private var batchSummary: String {
        var failed = 0, verified = 0
        for row in batch {
            switch row.result {
            case .verified: verified += 1
            case .failed: failed += 1
            default: break
            }
        }
        let extracted = batch.count - remaining
        return L10n.format("已解压 \(extracted) · 已校验 \(verified) · 失败 \(failed)",
                       "Extracted \(extracted) · Verified \(verified) · Failed \(failed)")
    }

    private var outputStem: String {
        let value = name.trimmingCharacters(in: .whitespaces)
        let suffix = "." + format.rawValue
        return !extracting && value.lowercased().hasSuffix(suffix) ? String(value.dropLast(suffix.count)) : value
    }

    // Reject invalid names before asking for a password or processing a large archive.
    private var validOutput: Bool {
        guard !batching else { return true }
        let stem = outputStem
        return !stem.isEmpty && stem != "." && stem != ".." && stem.utf8.count <= 4096
            && !stem.contains("/") && !stem.contains("\\") && !stem.contains(":")
            && stem.rangeOfCharacter(from: .controlCharacters) == nil
    }

    private var destination: some View {
        VStack(spacing: 10) {
            if !batching {
                HStack {
                    Text(extracting ? L10n.tr("新文件夹", "New folder") : L10n.tr("文件名", "Name"))
                    TextField(L10n.tr("输出名称", "Output name"), text: $name).textFieldStyle(.roundedBorder)
                    if !extracting {
                        Picker(L10n.tr("压缩格式", "Format"), selection: $format) {
                            ForEach(ArchiveFormat.allCases, id: \.self) { value in Text(value.rawValue.uppercased()).tag(value) }
                        }.labelsHidden().frame(width: 100)
                        .accessibilityLabel(L10n.tr("压缩格式", "Format"))
                    }
                }
                if !validOutput {
                    Label(L10n.tr("请换一个输出名称。", "Choose a different output name."), managerSymbol: "exclamationmark.triangle")
                        .font(.callout).foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if !extracting {
                ToolHeadingLayout {
                    Picker(L10n.tr("压缩级别", "Compression"), selection: $level) {
                        ForEach(ArchiveLevel.allCases, id: \.self) { value in Text(value.title).tag(value) }
                    }.fixedSize()
                    if format == .zip {
                        Toggle(isOn: $encryptZIP) {
                            Label(L10n.tr("加密", "Encrypt"), managerSymbol: encryptZIP ? "lock.fill" : "lock.open")
                        }
                        .toggleStyle(.checkbox)
                        .help(L10n.tr("使用 AES-256 保护 ZIP 内文件内容。文件名仍可见。", "Protect ZIP file contents with AES-256. Names remain visible."))
                    }
                    Toggle(L10n.tr("压缩后校验", "Verify after writing"), isOn: $verifyAfterWriting)
                        .toggleStyle(.switch)
                        .help(L10n.tr("自动测试压缩包，通过后才保存。", "Only publish the archive after a successful check."))
                }
            }
            if batching && remaining == 0 {
                HStack {
                    Spacer()
                    Button(L10n.tr("完成", "Done")) { clearExtraction() }.buttonStyle(ToolActionStyle(.secondary))
                    Button(L10n.tr("在访达中显示", "Show in Finder")) {
                        NSWorkspace.shared.activateFileViewerSelecting(batch.compactMap(\.output))
                    }.buttonStyle(ToolActionStyle(.primary))
                }
            } else {
                ToolHeadingLayout(minimumTitleWidth: 175) {
                    Button { chooseFolder() } label: {
                        HStack {
                            ManagerSymbol("folder")
                            Text(verbatim: folder.map(abbreviated) ?? L10n.tr("选择保存位置", "Choose destination"))
                                .lineLimit(1).truncationMode(.middle)
                            Spacer()
                            ManagerSymbol("chevron.up.chevron.down")
                        }.contentShape(Rectangle())
                    }.buttonStyle(ToolActionStyle(.secondary))
                        .frame(minWidth: 150, idealWidth: 250, maxWidth: .infinity)
                        .help(folder?.path ?? L10n.tr("选择保存位置", "Choose destination"))
                        .accessibilityLabel(L10n.tr("选择保存位置", "Choose destination"))
                        .accessibilityValue(folder?.path ?? "")
                    Button(startTitle) {
                        if !extracting && format == .zip && encryptZIP {
                            passwordPrompt = .create
                        } else if batching && sharedPassword {
                            passwordPrompt = .batchExtract
                        } else if extracting, let preview, preview.items.contains(where: { $0.encrypted && selected.contains($0.id) }) {
                            passwordPrompt = .extract
                        } else {
                            start()
                        }
                    }
                        .buttonStyle(ToolActionStyle(.primary))
                        .disabled(folder == nil || !validOutput || (!batching && extracting && selected.isEmpty))
                }
                Text(batching
                     ? L10n.tr("每个压缩包解压到独立文件夹，重名自动编号，跳过已完成项。", "Use a separate folder per archive. Conflicts get numbered and completed items are skipped.")
                     : L10n.tr("重名时自动编号，保留原文件。", "Conflicts get a numbered name. Originals stay unchanged."))
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var startTitle: String {
        if batching { return L10n.format("批量解压 (\(remaining))", "Extract (\(remaining))") }
        if !extracting && format == .zip && encryptZIP { return L10n.tr("加密压缩…", "Encrypt ZIP…") }
        return extracting ? L10n.tr("解压所选", "Extract selected") : L10n.tr("开始压缩", "Compress")
    }

    private func working(_ job: Progress) -> some View {
        VStack(spacing: 14) {
            // The archive backend discovers its byte and item counts as it reads.
            TimelineView(.periodic(from: .now, by: 0.25)) { _ in
                let fraction = job.totalUnitCount > 0 && !job.isCancelled ? job.fractionCompleted : nil
                let detail = batching || (!extracting && verifyAfterWriting) ? job.localizedAdditionalDescription : nil
                TaskActivity(status, detail: detail, progress: fraction)
                    .frame(maxWidth: 380)
                    .help(detail ?? status)
            }
            .padding(.horizontal, 22)
            Button(job.isCancelled ? L10n.tr("正在停止…", "Stopping…") : L10n.tr("停止", "Stop")) {
                job.cancel()
                status = L10n.tr("正在停止…", "Stopping…")
            }
            .buttonStyle(ToolActionStyle(.secondary))
            .disabled(job.isCancelled)
        }
    }

    private func completed(_ url: URL) -> some View {
        VStack(spacing: 14) {
            TaskResultMark(systemName: "checkmark.circle.fill", tint: .green, size: 46)
            Text(extracting ? L10n.tr("解压完成", "Extracted") : L10n.tr("压缩完成", "Compressed")).font(.title2.bold())
            Text(verbatim: abbreviated(url)).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
            HStack {
                Button(L10n.tr("完成", "Done")) {
                    if extracting { clearExtraction() } else { sources = []; resetOutput() }
                }.buttonStyle(ToolActionStyle(.secondary))
                Button(L10n.tr("在访达中显示", "Show in Finder")) { reveal(url) }.buttonStyle(ToolActionStyle(.primary))
            }
        }.padding(18)
    }

    private func abbreviated(_ url: URL) -> String { (url.path as NSString).abbreviatingWithTildeInPath }
    private func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    private func choose(newJobExtracting: Bool? = nil) {
        // A global shortcut starts a new job. Do not change the current
        // mode, output or queue if the user dismisses the picker.
        let shouldExtract = newJobExtracting ?? extracting
        let panel = NSOpenPanel()
        panel.canChooseDirectories = !shouldExtract
        panel.allowsMultipleSelection = true
        panel.resolvesAliases = false
        if shouldExtract {
            panel.allowedContentTypes = (ArchiveFormat.extensions + ["gz", "bz2", "xz"]).compactMap { UTType(filenameExtension: $0) }
        }
        guard panel.runModal() == .OK, !panel.urls.isEmpty, progress == nil else { return }
        if let newJobExtracting { startSelection(panel.urls, extracting: newJobExtracting) }
        else { accept(panel.urls) }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = folder
        if panel.runModal() == .OK { folder = panel.url }
    }

    private func resetOutput() {
        output = nil
        search = ""
        let source = extracting ? (batch.first?.source ?? preview?.url) : sources.first
        folder = source?.deletingLastPathComponent()
        if extracting, let source {
            name = ArchiveFormat.baseName(source)
        } else {
            name = sources.count == 1 ? (source?.lastPathComponent ?? "") : L10n.tr("归档", "Archive")
        }
    }

    private func clearExtraction() {
        preview = nil
        verified = false
        selected = []
        batch = []
        sharedPassword = false
        resetOutput()
    }

    // Finder services and File Browser actions start a new selection. A
    // previously hidden compression queue must not leak into the new archive.
    private func startSelection(_ urls: [URL], extracting requestedMode: Bool? = nil) {
        extracting = requestedMode ?? urls.allSatisfy(ArchiveFormat.recognizes)
        if extracting { clearExtraction() }
        else { sources.removeAll(); resetOutput() }
        accept(urls)
    }

    private func accept(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        if extracting {
            var seen = Set(batch.map(\.id))
            let additions = urls.filter { seen.insert($0.path).inserted }
            guard let archive = additions.first else { return }
            if additions.count > 1 || !batch.isEmpty {
                let first = batch.isEmpty
                preview = nil
                verified = false
                selected = []
                batch += additions.map { ArchiveBatchEntry(source: $0) }
                if first { resetOutput() }
                return
            }
            run(L10n.tr("正在读取目录…", "Reading archive…")) { job in
                try ArchiveService.preview(archive, progress: job)
            } done: { archive in
                preview = archive
                verified = false
                selected = Set(archive.items.map(\.id))
                resetOutput()
            }
        } else {
            let first = sources.isEmpty || output != nil
            if output != nil { sources.removeAll() }
            var seen = Set(sources.map(\.path))
            sources += urls.filter { seen.insert($0.path).inserted }
            if first { resetOutput() }
        }
    }

    private func verify(_ archive: ArchivePreview, password: String? = nil) {
        verified = false
        run(L10n.tr("正在校验压缩包…", "Verifying archive…")) { job in
            try ArchiveService.verify(archive, password: password, progress: job)
        } done: { verified = true }
    }

    private func processBatch(_ action: ArchiveService.BatchAction, password: String? = nil) {
        let title: String = switch action {
        case .verify: L10n.tr("正在批量校验…", "Verifying archives…")
        case .extract: L10n.tr("正在批量解压…", "Extracting archives…")
        }
        let entries = batch
        let collapse = collapseMatchingRoot
        run(title) { job in
            ArchiveService.batch(entries, action: action, password: password, collapseMatchingRoot: collapse, progress: job)
        } done: { rows in
            batch = rows
            if revealOutput, case .extract = action {
                let outputs = zip(entries, rows).compactMap { $0.output == nil ? $1.output : nil }
                if !outputs.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(outputs) }
            }
        }
    }

    private func finish(_ url: URL) {
        output = url
        if revealOutput { reveal(url) }
    }

    private func start(password: String? = nil) {
        guard let folder else { return }
        if batching {
            processBatch(.extract(to: folder), password: password)
            return
        }
        guard validOutput else { return }
        let name = outputStem
        if extracting, let archive = preview {
            let files = selected
            let collapse = collapseMatchingRoot
            run(L10n.tr("正在解压…", "Extracting…")) { job in
                try ArchiveService.extract(archive, selected: files, password: password, collapseMatchingRoot: collapse,
                                           folder: folder, name: name, progress: job)
            } done: { finish($0) }
        } else {
            let files = sources
            let format = format
            let level = level
            let verifyAfterWriting = verifyAfterWriting
            run(L10n.tr("正在压缩…", "Compressing…")) { job in
                try ArchiveService.create(files, format: format, level: level, verifyAfterWriting: verifyAfterWriting,
                                          password: password, folder: folder, name: name, progress: job)
            } done: { finish($0) }
        }
    }

    private func run<T: Sendable>(_ title: String, action: @escaping @Sendable (Progress) throws -> T, done: @escaping (T) -> Void) {
        guard progress == nil else { return }
        let job = Progress(totalUnitCount: -1)
        progress = job
        status = title
        Task {
            defer { progress = nil }
            do {
                let token = try await AppOperationActivity.shared.begin()
                defer { AppOperationActivity.shared.end(token) }
                let value = try await Task.detached(priority: .userInitiated) { try action(job) }.value
                done(value)
            } catch is CancellationError {
                // Keep the original selection for another attempt.
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct ArchiveQueueRow: View {
    let entry: ArchiveBatchEntry
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([entry.output ?? entry.source])
            } label: {
                HStack(spacing: 12) {
                    ManagerSymbol(icon).font(.title2).foregroundStyle(tint).frame(width: 26)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: entry.source.lastPathComponent).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                        Text(verbatim: detail).font(.callout).foregroundStyle(tint).lineLimit(2).truncationMode(.middle)
                    }
                    Spacer()
                    ManagerSymbol("folder").foregroundStyle(.secondary)
                }.padding(.vertical, 7).contentShape(Rectangle())
            }.buttonStyle(.plain).modifier(ToolFeedback(radius: 8, tint: .managerAccent)).help((entry.output ?? entry.source).path + "\n" + detail)
            .accessibilityHint(L10n.tr("在访达中显示", "Show in Finder"))
            Button(action: remove) { ManagerSymbol("xmark") }
                .buttonStyle(ToolIconStyle()).help(L10n.tr("移出列表", "Remove from list"))
                .accessibilityLabel(L10n.tr("移出列表", "Remove from list"))
                .accessibilityValue(entry.source.lastPathComponent)
        }
    }

    private var icon: String {
        switch entry.result {
        case .waiting: "doc.zipper"
        case .verified: "checkmark.seal.fill"
        case .extracted: "checkmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    private var tint: Color {
        switch entry.result {
        case .waiting: .secondary
        case .verified, .extracted: .green
        case .failed: .red
        }
    }

    private var detail: String {
        switch entry.result {
        case .waiting:
            return (entry.source.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        case .verified(let count, let bytes):
            return L10n.format("校验通过 · \(count) 项 · ", "Verified · \(count) items · ") + FileSizeFormatter.format(bytes)
        case .extracted(let url):
            return L10n.tr("已解压 · ", "Extracted · ") + (url.path as NSString).abbreviatingWithTildeInPath
        case .failed(let reason):
            return reason
        }
    }
}

/// No password is persisted with the job, app preferences or archive preview.
private struct ArchivePasswordView: View {
    let creating: Bool
    let batch: Bool
    let submit: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirmation = ""
    @FocusState private var focused: Bool

    private var mismatch: Bool {
        creating && !password.utf8.elementsEqual(confirmation.utf8)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label(creating ? L10n.tr("设置 ZIP 密码", "Set ZIP password") : L10n.tr("输入 ZIP 密码", "Enter ZIP password"),
                  managerSymbol: "lock.fill").font(.title2.bold())
            Text(creating
                 ? L10n.tr("使用 AES-256 加密文件内容，文件名仍可见。密码不会保存，请妥善保管。",
                           "AES-256 protects file contents. Names remain visible. This password is not saved.")
                 : batch
                 ? L10n.tr("本次密码仅用于批量任务中的加密 ZIP，其他压缩包照常处理。", "Only encrypted ZIPs in this batch will use this password.")
                 : L10n.tr("密码仅用于本次操作。", "The password is used only for this operation."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            SecureField(L10n.tr("密码", "Password"), text: $password).focused($focused)
            if creating {
                SecureField(L10n.tr("再次输入密码", "Confirm password"), text: $confirmation)
                if mismatch && !confirmation.isEmpty {
                    Text(L10n.tr("两次密码不一致", "Passwords do not match.")).foregroundStyle(.red).font(.callout)
                }
            }
            HStack {
                Spacer()
                Button(L10n.tr("取消", "Cancel")) { dismiss() }
                    .buttonStyle(ToolActionStyle(.secondary)).keyboardShortcut(.cancelAction)
                Button(L10n.tr("继续", "Continue")) {
                    let passphrase = password
                    password = ""
                    confirmation = ""
                    dismiss()
                    submit(passphrase)
                }
                .buttonStyle(ToolActionStyle(.primary)).keyboardShortcut(.defaultAction)
                .disabled(password.isEmpty || password.utf8.contains(0) || mismatch)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(24).frame(width: 400)
        .onAppear { focused = true }
    }
}
