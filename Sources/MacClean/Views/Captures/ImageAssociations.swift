import AppKit
import MacCleanKit
import SwiftUI
import UniformTypeIdentifiers

/// A type-level preference, separate from individual documents' Open With overrides.
@MainActor
struct ImageAssociations: View {
    @Environment(\.dismiss) private var dismiss
    @State private var current: [String: Handler] = [:]
    @State private var previous: [String: Handler] = [:]
    @State private var progress: Batch?
    @State private var note: String?
    @State private var failures: [String: String] = [:]
    @State private var stopRequested = false

    private static let key = "imageViewer.previousApplications.v1"
    private nonisolated static let destination = URL(fileURLWithPath: "/Applications/Mac Manager.app", isDirectory: true)
    private static let formats: [Format] = [
        Format("PNG", .png), Format("JPEG", .jpeg), Format("HEIC", .heic),
        Format("WebP", .webP), Format("GIF", .gif), Format("TIFF", .tiff), Format("BMP", .bmp)
    ]

    private struct Format: Identifiable {
        let title: String
        let type: UTType
        var id: String { type.identifier }
        init(_ title: String, _ type: UTType) {
            self.title = title
            self.type = type
        }
    }

    private struct Handler: Codable, Equatable {
        let path: String
        let identifier: String
        var url: URL { URL(fileURLWithPath: path, isDirectory: true) }
        var name: String { FileManager.default.displayName(atPath: path) }
        var isInstalledCopy: Bool {
            path == ImageAssociations.destination.path && identifier == MCConstants.bundleIdentifier
        }

        init?(_ url: URL) {
            guard url.isFileURL, url.pathExtension.lowercased() == "app",
                  let identifier = Bundle(url: url)?.bundleIdentifier, !identifier.isEmpty else { return nil }
            self.path = url.standardizedFileURL.path
            self.identifier = identifier
        }

        // Never resolve an old bundle identifier to a different copy (e.g. a QA build).
        var canRestore: Bool {
            guard identifier != MCConstants.bundleIdentifier,
                  !identifier.lowercased().hasPrefix(MCConstants.bundleIdentifier.lowercased() + "."),
                  !url.lastPathComponent.lowercased().hasPrefix("mac manager qa"),
                  Handler(url) == self,
                  let executable = Bundle(url: url)?.executableURL else { return false }
            return FileManager.default.isExecutableFile(atPath: executable.path)
        }
    }

    private struct Batch {
        let format: Format
        let position: Int
        let total: Int
    }

    private static var officialInstallation: Bool {
        let app = Bundle.main
        let executable = destination.appending(path: "Contents/MacOS/MacManager").path
        return app.bundleIdentifier == MCConstants.bundleIdentifier
            && app.bundleURL.path == destination.path
            && app.bundleURL.resolvingSymlinksInPath().path == destination.path
            && app.executableURL?.resolvingSymlinksInPath().path == executable
    }

    private var assignable: [Format] {
        Self.formats.filter { current[$0.id]?.isInstalledCopy == false }
    }

    private var allAssigned: Bool {
        Self.formats.allSatisfy { current[$0.id]?.isInstalledCopy == true }
    }

    private var restorable: [Format] {
        Self.formats.filter { current[$0.id]?.isInstalledCopy == true && previous[$0.id] != nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                ManagerSymbol("photo.on.rectangle").foregroundStyle(.tint)
                Text(L10n.tr("默认看图应用", "Default image viewer"))
                    .font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: refresh) {
                    Label(L10n.tr("刷新", "Refresh"), managerSymbol: "arrow.clockwise")
                }.disabled(progress != nil)
                Button(L10n.tr("完成", "Done")) { dismiss() }
                    .keyboardShortcut(.cancelAction).disabled(progress != nil)
            }
            status
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Self.formats) { format in
                        row(format)
                        if format.id != Self.formats.last?.id { Divider() }
                    }
                }
                .padding(.horizontal, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.09)))
            HStack {
                if let progress {
                    TaskTrack(progress: Double(progress.position - 1) / Double(max(1, progress.total)))
                        .accessibilityLabel(progress.format.title)
                    Text("\(progress.position) / \(progress.total)").monospacedDigit()
                    if progress.position < progress.total {
                        Button(stopRequested ? L10n.tr("正在停止…", "Stopping…") : L10n.tr("停止后续操作", "Stop after current")) { stopRequested = true }
                            .buttonStyle(ToolActionStyle(.secondary, compact: true))
                            .disabled(stopRequested)
                    }
                } else {
                    Button(L10n.tr("恢复原应用", "Restore previous apps")) { start(restorable, restore: true) }
                        .disabled(restorable.isEmpty || !Self.officialInstallation)
                        .help(L10n.tr("仅恢复仍由 Mac Manager 打开的格式。", "Restore only types still assigned to Mac Manager."))
                    Spacer()
                    Button(allAssigned ? L10n.tr("已全部设置", "All set") :
                           L10n.tr("全部设为 Mac Manager", "Set all to Mac Manager")) { start(assignable, restore: false) }
                        .buttonStyle(ToolActionStyle(.primary))
                        .disabled(assignable.isEmpty || !Self.officialInstallation)
                }
            }.controlSize(.large)
        }
        .padding(18)
        .frame(width: 552, height: 412)
        .interactiveDismissDisabled(progress != nil)
        .onAppear(perform: refresh)
        .onDisappear { stopRequested = true }
    }

    @ViewBuilder private var status: some View {
        if !Self.officialInstallation {
            Text(L10n.tr("请从 /Applications/Mac Manager.app 启动正式版后再修改默认应用。",
                         "Launch the installed copy at /Applications/Mac Manager.app to change defaults."))
                .foregroundStyle(.orange)
        } else if let progress {
            Text(L10n.format("正在处理 \(progress.format.title)，如有系统提示，请在弹窗中确认。",
                         "Updating \(progress.format.title). Confirm any prompts from macOS."))
        } else {
            Text(note ?? (allAssigned
                ? L10n.tr("所有格式均已设置，无需再次确认。", "All types are assigned. No further confirmation needed.")
                : L10n.tr("仅设置尚未关联的格式。macOS 可能逐项询问，原应用会保留以便恢复。",
                          "Only unassigned types are requested. macOS may ask for each. Previous apps are saved.")))
                .foregroundStyle(failures.isEmpty ? Color.secondary : Color.orange)
        }
    }

    private func row(_ format: Format) -> some View {
        let app = current[format.id]
        let ours = app?.isInstalledCopy == true
        let saved = previous[format.id]
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(format.title).fontWeight(.semibold).frame(width: 52, alignment: .leading)
                if let app {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.path))
                        .resizable().frame(width: 20, height: 20).accessibilityHidden(true)
                    Text(verbatim: app.name).lineLimit(1).truncationMode(.middle).help(app.path)
                } else {
                    Text(L10n.tr("无法读取原应用", "Previous app unavailable")).foregroundStyle(.secondary)
                }
                Spacer(minLength: 3)
                if progress?.format.id == format.id {
                    TaskSpinner(size: 15).accessibilityLabel(format.title)
                } else if ours && saved == nil {
                    Label(L10n.tr("已设为默认", "Default"), managerSymbol: "checkmark").foregroundStyle(.secondary)
                } else if ours, let saved {
                    Button(L10n.format("恢复为 \(saved.name)", "Restore \(saved.name)")) {
                        start([format], restore: true)
                    }
                    .lineLimit(1).frame(maxWidth: 184, alignment: .trailing)
                    .help(saved.path)
                    .accessibilityLabel(format.title + L10n.tr(" 恢复原应用", " Restore previous app"))
                } else {
                    Button(L10n.tr("设为 Mac Manager", "Set to Mac Manager")) { start([format], restore: false) }
                        .disabled(app == nil)
                        .accessibilityLabel(format.title + L10n.tr(" 设为 Mac Manager", " Set to Mac Manager"))
                }
            }
            .frame(minHeight: 25)
            .controlSize(.small)
            .disabled(progress != nil || !Self.officialInstallation)
            if let reason = failures[format.id] {
                Text(reason).font(.callout).foregroundStyle(.red).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 5)
    }

    private func read(_ format: Format) -> Handler? {
        NSWorkspace.shared.urlForApplication(toOpen: format.type).flatMap(Handler.init)
    }

    private func refresh() {
        guard progress == nil else { return }
        if let data = UserDefaults.standard.data(forKey: Self.key) {
            previous = (try? JSONDecoder().decode([String: Handler].self, from: data)) ?? [:]
        }
        for format in Self.formats { current[format.id] = read(format) }
        failures.removeAll()
        note = nil
    }

    private func remember(_ handler: Handler?, for format: Format) throws {
        var records = previous
        records[format.id] = handler
        let encoded = try JSONEncoder().encode(records)
        UserDefaults.standard.set(encoded, forKey: Self.key)
        guard UserDefaults.standard.data(forKey: Self.key) == encoded else { throw CocoaError(.fileWriteUnknown) }
        previous = records
    }

    private func start(_ formats: [Format], restore: Bool) {
        guard Self.officialInstallation, progress == nil, let first = formats.first else { return }
        stopRequested = false
        failures.removeAll()
        progress = Batch(format: first, position: 1, total: formats.count)
        Task { @MainActor in
            var verified = 0
            for (offset, format) in formats.enumerated() {
                guard !stopRequested, !Task.isCancelled else { break }
                progress = Batch(format: format, position: offset + 1, total: formats.count)
                do {
                    try await update(format, restore: restore)
                    verified += 1
                } catch {
                    failures[format.id] = error.localizedDescription
                    let failure = error as NSError
                    if (failure.domain == NSCocoaErrorDomain && failure.code == NSUserCancelledError)
                        || (failure.domain == NSOSStatusErrorDomain && failure.code == -128) {
                        stopRequested = true
                    }
                }
                current[format.id] = read(format)
            }
            let failed = failures.count
            let skipped = formats.count - verified - failed
            note = L10n.format("已核实 \(verified) 项，失败 \(failed) 项，跳过 \(skipped) 项。",
                           "Verified \(verified), failed \(failed), skipped \(skipped).")
            progress = nil
        }
    }

    private struct Problem: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }

    private func update(_ format: Format, restore: Bool) async throws {
        guard Self.officialInstallation, let before = read(format), before == current[format.id],
              before.isInstalledCopy == restore else {
            throw Problem(reason: L10n.tr("当前应用已改变，请刷新后重试。", "The current app changed. Refresh and try again."))
        }
        let priorRecord = previous[format.id]
        let target: Handler
        if restore {
            guard let saved = previous[format.id], saved.canRestore else {
                throw Problem(reason: L10n.tr("原应用不可用或已移位，请检查原路径。", "Previous app unavailable or moved. Check its original location."))
            }
            target = saved
        } else {
            guard before.canRestore, let installed = Handler(Self.destination), installed.isInstalledCopy else {
                throw Problem(reason: L10n.tr("无法验证原应用或正式版，已保留当前设置。", "Could not verify the current or installed app. Default unchanged."))
            }
            target = installed
            // Record the exact previous copy before requesting the change. Repeated
            // clicks and partial batches must not overwrite it with Mac Manager.
            try remember(before, for: format)
        }
        do {
            try await NSWorkspace.shared.setDefaultApplication(at: target.url, toOpen: format.type)
        } catch {
            // A rejected request that left the original app in place is not an undo point.
            if !restore, read(format) == before { try remember(priorRecord, for: format) }
            throw error
        }
        for delay in [0, 120, 250, 450] {
            if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
            if read(format) == target {
                if restore { try remember(nil, for: format) }
                return
            }
        }
        throw Problem(reason: L10n.tr("系统回读的默认应用不一致，请刷新或在访达中核对。",
                                      "macOS reported a different default. Refresh or verify in Finder."))
    }
}
