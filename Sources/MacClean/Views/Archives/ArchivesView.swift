import SwiftUI
import AppKit
import MacCleanKit
import UniformTypeIdentifiers

struct ArchivesView: View {
    @Environment(AppState.self) private var appState
    @State private var extracting = false
    @State private var sources: [URL] = []
    @State private var format = ArchiveFormat.zip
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

    private var ready: Bool { extracting ? preview != nil : !sources.isEmpty }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                ToolHeader(item: .archives, subtitle: L10n.tr("打包文件与文件夹，预览并解压所需内容", "Pack files and folders or extract selected items"))
                Picker("", selection: $extracting) {
                    Text(L10n.tr("压缩", "Compress")).tag(false)
                    Text(L10n.tr("解压", "Extract")).tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 170)
                    .disabled(progress != nil)
                    .onChange(of: extracting) { _, _ in resetOutput() }
            }
            Group {
                if let progress {
                    working(progress)
                } else if let output {
                    completed(output)
                } else if extracting, let preview {
                    contents(preview)
                } else if !extracting && !sources.isEmpty {
                    inputs
                } else {
                    empty
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .toolSurface()
            .overlay {
                if !ready || targeted {
                    RoundedRectangle(cornerRadius: 17).strokeBorder(SidebarItem.archives.theme.accentColor.opacity(targeted ? 1 : 0.4),
                        style: StrokeStyle(lineWidth: targeted ? 2 : 1, dash: [6, 5]))
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .dropDestination(for: URL.self) { urls, _ in
                guard progress == nil, !urls.isEmpty, urls.allSatisfy(\.isFileURL) else { return false }
                if !ready, urls.count == 1, let first = urls.first, !first.hasDirectoryPath {
                    extracting = ArchiveFormat.extensions.contains { first.lastPathComponent.lowercased().hasSuffix("." + $0) }
                }
                accept(urls)
                return true
            } isTargeted: { targeted = $0 }
            if ready && progress == nil && output == nil { destination }
        }
        .padding(24)
        .task(id: appState.incomingFiles) {
            guard !appState.incomingFiles.isEmpty else { return }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            let urls = appState.incomingFiles
            appState.incomingFiles = []
            guard progress == nil else {
                error = L10n.tr("请等待当前任务完成后重新选择文件。", "Wait for the current job to finish and select the files again.")
                return
            }
            extracting = urls.count == 1 && !urls[0].hasDirectoryPath &&
                ArchiveFormat.extensions.contains { urls[0].lastPathComponent.lowercased().hasSuffix("." + $0) }
            if extracting { preview = nil }
            accept(urls)
        }
        .alert(L10n.tr("无法处理所选文件", "Unable to process files"),
               isPresented: Binding(get: { !error.isEmpty }, set: { if !$0 { error = "" } })) {
            Button(L10n.tr("好", "OK"), role: .cancel) { error = "" }
        } message: { Text(verbatim: error) }
    }

    private var empty: some View {
        VStack(spacing: 13) {
            Image(systemName: extracting ? "archivebox.fill" : "folder.badge.plus")
                .font(.system(size: 44, weight: .medium))
                .foregroundStyle(SidebarItem.archives.theme.buttonGradient)
                .frame(width: 90, height: 78)
                .background(SidebarItem.archives.theme.accentColor.opacity(targeted ? 0.19 : 0.09), in: RoundedRectangle(cornerRadius: 23))
            Text(extracting ? L10n.tr("拖入压缩包以预览", "Drop an archive to preview")
                            : L10n.tr("拖入文件或文件夹", "Drop files or folders here"))
                .font(.title2.bold())
            Text(extracting ? "ZIP · 7z · TAR · TAR.GZ · TAR.BZ2 · TAR.XZ · RAR" : "ZIP · 7z · TAR.GZ")
                .font(.callout).foregroundStyle(.secondary)
            Button { choose() } label: {
                Label(extracting ? L10n.tr("选择压缩包", "Choose archive") : L10n.tr("添加文件或文件夹", "Add files or folders"),
                      systemImage: "plus")
            }.buttonStyle(ToolActionStyle(.primary)).padding(.top, 4)
        }
    }

    private var inputs: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L10n.tr("已添加 \(sources.count) 项", "\(sources.count) items")).font(.headline)
                Spacer()
                Button(L10n.tr("清空", "Clear")) { sources = []; resetOutput() }
                Button { choose() } label: { Label(L10n.tr("继续添加", "Add more"), systemImage: "plus") }
            }.buttonStyle(ToolActionStyle(.secondary, compact: true)).padding(12)
            Divider()
            List(sources, id: \.path) { url in
                HStack(spacing: 10) {
                    Button { reveal(url) } label: {
                        HStack(spacing: 12) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 32, height: 32)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: url.lastPathComponent).fontWeight(.medium).lineLimit(1)
                                Text(verbatim: abbreviated(url.deletingLastPathComponent()))
                                    .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                        }.padding(.vertical, 6).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(url.path)
                    Button {
                        sources.removeAll { $0 == url }
                        if sources.isEmpty { resetOutput() }
                    } label: { Image(systemName: "xmark") }
                        .buttonStyle(ToolIconStyle()).help(L10n.tr("移出列表", "Remove from list"))
                }
            }.listStyle(.inset).scrollContentBackground(.hidden)
        }
    }

    private func contents(_ archive: ArchivePreview) -> some View {
        let rows = search.isEmpty ? archive.items : archive.items.filter { $0.path.localizedCaseInsensitiveContains(search) }
        return VStack(spacing: 0) {
            HStack {
                Image(systemName: "doc.zipper").foregroundStyle(SidebarItem.archives.theme.accentColor)
                Text(verbatim: archive.url.lastPathComponent).font(.headline).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(FileSizeFormatter.format(archive.bytes)).font(.callout).foregroundStyle(.secondary)
                Button(L10n.tr("更换", "Change")) { choose() }
            }.buttonStyle(ToolActionStyle(.secondary, compact: true)).padding(12)
            HStack {
                TextField(L10n.tr("筛选文件路径", "Filter paths"), text: $search).textFieldStyle(.roundedBorder)
                Text("\(selected.count) / \(archive.items.count)").monospacedDigit().foregroundStyle(.secondary)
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
                        Image(systemName: item.directory ? "folder.fill" : "doc").foregroundStyle(SidebarItem.archives.theme.accentColor).frame(width: 18)
                        Text(verbatim: item.path).lineLimit(1).truncationMode(.middle).help(item.path)
                        Spacer()
                        if !item.directory {
                            Text(FileSizeFormatter.format(item.size)).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 5)
                }.toggleStyle(ToolRowToggleStyle())
            }
            .listStyle(.inset).scrollContentBackground(.hidden)
            .overlay { if rows.isEmpty { Text(L10n.tr("没有匹配的条目", "No matching entries")).foregroundStyle(.secondary) } }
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

    private var destination: some View {
        VStack(spacing: 10) {
            HStack {
                Text(extracting ? L10n.tr("新文件夹", "New folder") : L10n.tr("文件名", "Name"))
                TextField(L10n.tr("输出名称", "Output name"), text: $name).textFieldStyle(.roundedBorder)
                if !extracting {
                    Picker("", selection: $format) {
                        ForEach(ArchiveFormat.allCases, id: \.self) { value in Text(value.rawValue.uppercased()).tag(value) }
                    }.labelsHidden().frame(width: 112)
                }
            }
            HStack {
                Button { chooseFolder() } label: {
                    HStack {
                        Image(systemName: "folder")
                        Text(verbatim: folder.map(abbreviated) ?? L10n.tr("选择保存位置", "Choose destination"))
                            .lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                    }.contentShape(Rectangle())
                }.buttonStyle(ToolActionStyle(.secondary)).help(folder?.path ?? "")
                Button(extracting ? L10n.tr("解压所选", "Extract selected") : L10n.tr("开始压缩", "Compress")) { start() }
                    .buttonStyle(ToolActionStyle(.primary))
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || folder == nil || extracting && selected.isEmpty)
            }
            Text(L10n.tr("重名时自动编号，保留原文件。", "Conflicts get a numbered name. Originals stay unchanged."))
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func working(_ job: Progress) -> some View {
        VStack(spacing: 14) {
            Text(status).font(.headline)
            ProgressView(job).frame(maxWidth: 320)
            Button(L10n.tr("停止", "Stop")) { job.cancel() }.buttonStyle(ToolActionStyle(.secondary))
        }
    }

    private func completed(_ url: URL) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 46)).foregroundStyle(.green)
            Text(extracting ? L10n.tr("解压完成", "Extracted") : L10n.tr("压缩完成", "Compressed")).font(.title2.bold())
            Text(verbatim: abbreviated(url)).lineLimit(2).truncationMode(.middle).textSelection(.enabled)
            HStack {
                Button(L10n.tr("完成", "Done")) {
                    if extracting { preview = nil; selected = [] } else { sources = [] }
                    resetOutput()
                }.buttonStyle(ToolActionStyle(.secondary))
                Button(L10n.tr("在访达中显示", "Show in Finder")) { reveal(url) }.buttonStyle(ToolActionStyle(.primary))
            }
        }.padding(18)
    }

    private func abbreviated(_ url: URL) -> String { (url.path as NSString).abbreviatingWithTildeInPath }
    private func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = !extracting
        panel.allowsMultipleSelection = !extracting
        panel.resolvesAliases = false
        if extracting {
            panel.allowedContentTypes = (ArchiveFormat.extensions + ["gz", "bz2", "xz"]).compactMap { UTType(filenameExtension: $0) }
        }
        if panel.runModal() == .OK { accept(panel.urls) }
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
        let source = extracting ? preview?.url : sources.first
        folder = source?.deletingLastPathComponent()
        if extracting, let source {
            name = ArchiveFormat.baseName(source)
        } else {
            name = sources.count == 1 ? (source?.lastPathComponent ?? "") : L10n.tr("归档", "Archive")
        }
    }

    private func accept(_ urls: [URL]) {
        if extracting {
            guard urls.count == 1, let archive = urls.first else {
                error = L10n.tr("每次请选择一个压缩包。", "Choose one archive at a time.")
                return
            }
            run(L10n.tr("正在读取目录…", "Reading archive…")) { job in
                try ArchiveService.preview(archive, progress: job)
            } done: { archive in
                preview = archive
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

    private func start() {
        guard let folder else { return }
        let name = name.trimmingCharacters(in: .whitespaces)
        if extracting, let archive = preview {
            let files = selected
            run(L10n.tr("正在解压…", "Extracting…")) { job in
                try ArchiveService.extract(archive, selected: files, folder: folder, name: name, progress: job)
            } done: { output = $0 }
        } else {
            let files = sources
            let format = format
            let suffix = "." + format.rawValue
            let stem = name.lowercased().hasSuffix(suffix) ? String(name.dropLast(suffix.count)) : name
            run(L10n.tr("正在压缩…", "Compressing…")) { job in
                try ArchiveService.create(files, format: format, folder: folder, name: stem, progress: job)
            } done: { output = $0 }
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
                let value = try await Task.detached(priority: .userInitiated) { try action(job) }.value
                done(value)
            } catch is CancellationError {
                // Keep the original selection for another attempt.
            } catch { self.error = error.localizedDescription }
        }
    }
}
