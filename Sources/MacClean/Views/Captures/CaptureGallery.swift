import MacCleanKit
import QuickLook
import SwiftUI

struct CaptureGallery: View {
    let source: CaptureSource
    var history: Binding<URL?>?
    private let manager = CaptureManager.shared
    @State private var query = ""
    @State private var capturesOnly = true
    @State private var selecting = false
    // Selection tracks the original file, not just its path. A replacement
    // written by another app during a refresh must never inherit selection.
    @State private var selected: Set<CaptureFile> = []
    @State private var preview: CaptureFile?
    @State private var movie: URL?
    @State private var removal: [CaptureFile] = []

    private var recordings: Bool { source.recordings }
    private var filtered: [CaptureFile] {
        guard source == manager.source else { return [] }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return manager.files.filter {
            (!capturesOnly || $0.isCapture) && (term.isEmpty || $0.name.localizedCaseInsensitiveContains(term))
        }
    }

    var body: some View {
        let files = filtered
        VStack(spacing: 9) {
            toolbar(files)
            grid(files)
        }
        .onChange(of: files) { _, current in
            selected.formIntersection(current)
            if let preview, !current.contains(preview) { self.preview = nil }
            if let movie, !current.contains(where: { $0.url == movie }) { self.movie = nil }
        }
        .respondsToModuleShortcuts(onScan: { manager.refresh() }, canScan: !manager.busy && !manager.scanning)
        .sheet(item: $preview) { file in
            CapturePreview(file: file, manager: manager)
        }
        .quickLookPreview($movie)
        .alert(L10n.tr("将 \(removal.count) 项移到废纸篓？", "Move \(removal.count) items to Trash?"),
               isPresented: Binding(get: { !removal.isEmpty }, set: { if !$0 { removal = [] } }),
               presenting: removal) { files in
            Button(L10n.tr("取消", "Cancel"), role: .cancel) {}
            Button(L10n.tr("移到废纸篓", "Move to Trash"), role: .destructive) {
                manager.trash(files, from: source)
                selected.removeAll()
                selecting = false
            }
        } message: { files in
            let folder = (source.directory.path as NSString).abbreviatingWithTildeInPath
            let names = files.prefix(5).map(\.name).joined(separator: "\n")
            Text(verbatim: folder + "\n\n" + names + (files.count > 5 ? "\n…" : ""))
        }
    }

    private func toolbar(_ files: [CaptureFile]) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 9) {
                Label(recordings ? L10n.tr("录屏文件", "Recordings") : L10n.tr("截图库", "Screenshots"),
                      systemImage: recordings ? "film" : "photo.on.rectangle").font(.headline)
                Text("\(files.count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if manager.scanning { ProgressView().controlSize(.small) }
                Button { manager.refresh() } label: {
                    Label(L10n.tr("刷新", "Refresh"), systemImage: "arrow.clockwise")
                }
                .disabled(manager.busy || manager.scanning)
                .help(L10n.tr("刷新文件列表 ⌘R", "Refresh files ⌘R"))
                Button(selecting ? L10n.tr("完成", "Done") : L10n.tr("选择", "Select")) {
                    selecting.toggle()
                    selected.removeAll()
                }.disabled((files.isEmpty || manager.busy) && !selecting)
                if selecting {
                    Button(!files.isEmpty && selected.count == files.count ? L10n.tr("取消全选", "Deselect all") : L10n.tr("全选", "Select all")) {
                        selected = selected.count == files.count ? [] : Set(files)
                    }.disabled(files.isEmpty)
                    Button { removal = files.filter(selected.contains) } label: {
                        Label(L10n.tr("删除 \(selected.count) 项", "Delete \(selected.count)"), systemImage: "trash")
                    }
                    .buttonStyle(ToolActionStyle(.destructive, compact: true))
                    .disabled(selected.isEmpty || manager.busy || manager.scanning)
                } else {
                    destination
                }
            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(L10n.tr("搜索文件名", "Search filenames"), text: $query).textFieldStyle(.plain)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).accessibilityLabel(L10n.tr("清空", "Clear"))
                    }
                }
                .padding(.horizontal, 9).frame(height: 29)
                .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
                Picker(L10n.tr("文件范围", "Files"), selection: $capturesOnly) {
                    Text(recordings ? L10n.tr("仅录屏", "Recordings") : L10n.tr("仅截图", "Screenshots")).tag(true)
                    Text(recordings ? L10n.tr("视频与 GIF", "Videos & GIFs") : L10n.tr("全部图片", "All images")).tag(false)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 10).toolSurface()
    }

    @ViewBuilder private var destination: some View {
        Button { NSWorkspace.shared.open(source.directory) } label: {
            Label((source.directory.path as NSString).abbreviatingWithTildeInPath, systemImage: "folder")
                .lineLimit(1).truncationMode(.middle).frame(maxWidth: 190, alignment: .leading)
        }
        .help(source.directory.path)
        .disabled(!FileManager.default.fileExists(atPath: source.directory.path))
        Group {
            if recordings || manager.directory == nil {
                Button(L10n.tr("更改目录", "Change folder")) { chooseFolder() }
            } else {
                Menu {
                    Button(L10n.tr("选择保存位置…", "Choose destination…")) { chooseFolder() }
                    Button(L10n.tr("使用系统截图目录", "Use system screenshot folder")) { manager.changeFolder(nil) }
                } label: {
                    Label(L10n.tr("保存位置", "Destination"), systemImage: "folder.badge.gearshape")
                }.menuStyle(.button)
            }
        }.disabled(manager.busy).fixedSize()
    }

    private func chooseFolder() {
        if recordings { ScreenRecorder.shared.chooseFolder() }
        else if manager.directory == nil, let history {
            manager.chooseFolder(forHistory: { history.wrappedValue = $0 })
        } else { manager.chooseFolder() }
    }

    private func grid(_ files: [CaptureFile]) -> some View {
        Group {
            if !manager.failure.isEmpty {
                ContentUnavailableView {
                    Label(L10n.tr("无法读取文件夹", "Folder unavailable"), systemImage: "folder.badge.questionmark")
                } description: {
                    Text(manager.failure)
                } actions: {
                    Button(L10n.tr("选择文件夹", "Choose folder")) { chooseFolder() }
                        .buttonStyle(ToolActionStyle(.secondary)).disabled(manager.busy)
                }
            } else if manager.scanning && files.isEmpty {
                ProgressView()
            } else if files.isEmpty {
                ContentUnavailableView {
                    Label(recordings ? L10n.tr("未找到录屏", "No recordings") : L10n.tr("未找到图片", "No images"),
                          systemImage: recordings ? "film" : "photo.on.rectangle")
                } description: {
                    if capturesOnly && query.isEmpty {
                        Text(recordings
                            ? L10n.tr("录制完成后会自动显示。切换到“视频与 GIF”查看其他文件。", "Finished recordings appear here. Choose Videos & GIFs to see other files.")
                            : L10n.tr("切换到“全部图片”查看其他文件，或更换文件夹。", "Choose All images or select a different folder."))
                    } else { Text(L10n.tr("请更换文件夹或搜索词。", "Try another folder or search term.")) }
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 194, maximum: 310), spacing: 15)], spacing: 18) {
                        ForEach(files) { file in card(file) }
                    }
                    .padding(15)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 17)).toolSurface()
    }

    private func open(_ file: CaptureFile) {
        guard file.unchanged else { manager.refresh(); return }
        if recordings { movie = file.url } else { preview = file }
    }

    private func card(_ file: CaptureFile) -> some View {
        let checked = selected.contains(file)
        return VStack(alignment: .leading, spacing: 4) {
            Button {
                if selecting {
                    if checked { selected.remove(file) } else { selected.insert(file) }
                } else { open(file) }
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Rectangle().fill(Color.primary.opacity(0.055))
                        .aspectRatio(1.85, contentMode: .fit)
                        .overlay { CaptureImage(file: file, pixels: 620) }
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10).strokeBorder(
                                checked ? Color.accentColor : .primary.opacity(0.09), lineWidth: checked ? 3 : 1)
                        }
                        .overlay(alignment: .topTrailing) {
                            if selecting {
                                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(checked ? Color.white : Color.primary, Color.accentColor)
                                    .font(.title2).background(.regularMaterial, in: Circle()).padding(8)
                            } else if recordings {
                                Text(file.url.pathExtension.uppercased()).font(.caption.bold())
                                    .padding(.horizontal, 6).padding(.vertical, 3).background(.regularMaterial, in: Capsule()).padding(7)
                            }
                        }
                    Text(verbatim: file.name).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                    HStack {
                        Text(file.date.formatted(date: .numeric, time: .shortened))
                        Spacer(minLength: 4)
                        Text(FileSizeFormatter.format(file.bytes))
                    }.font(.caption).lineLimit(1).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(checked ? .isSelected : [])
            .help(file.name)
            if !selecting {
                HStack(spacing: 6) {
                    Button { open(file) } label: {
                        Label(recordings ? L10n.tr("播放", "Play") : L10n.tr("查看", "View"),
                              systemImage: recordings ? "play.fill" : "eye")
                    }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                    Spacer(minLength: 0)
                    if recordings {
                        Button { manager.copyRecording(file) } label: {
                            Image(systemName: "doc.on.doc")
                        }.buttonStyle(ToolIconStyle())
                            .accessibilityLabel(L10n.tr("复制录屏文件", "Copy recording file"))
                            .help(L10n.tr("复制录屏文件", "Copy recording file"))
                            .disabled(manager.busy)
                    } else if #available(macOS 15, *) {
                        Button { manager.recognize(file, translate: true) } label: {
                            Image(systemName: DesktopShortcut.translate.icon)
                        }.buttonStyle(ToolIconStyle())
                            .accessibilityLabel(L10n.tr("翻译图片文字", "Translate image text"))
                            .help(L10n.tr("翻译图片文字", "Translate image text"))
                            .disabled(manager.busy)
                    }
                    Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: {
                        Image(systemName: "folder")
                    }.buttonStyle(ToolIconStyle())
                        .accessibilityLabel(L10n.tr("在访达中显示", "Reveal in Finder"))
                        .help(L10n.tr("在访达中显示", "Reveal in Finder"))
                    Button { removal = [file] } label: { Image(systemName: "trash") }
                        .buttonStyle(ToolIconStyle(destructive: true))
                        .accessibilityLabel(L10n.tr("删除", "Delete"))
                        .help(L10n.tr("移到废纸篓…", "Move to Trash…"))
                        .disabled(manager.busy || manager.scanning)
                }
            }
        }
        .contextMenu {
            Button(L10n.tr("预览", "Preview")) { open(file) }
            if recordings {
                Button(L10n.tr("复制录屏文件", "Copy recording file")) { manager.copyRecording(file) }
                    .disabled(manager.busy)
                Button(L10n.tr("使用默认应用打开", "Open in default app")) {
                    if file.unchanged { NSWorkspace.shared.open(file.url) }
                }
            } else {
                Button(L10n.tr("标注与马赛克", "Annotate & pixelate")) { manager.edit(file) }.disabled(manager.busy)
                Button(L10n.tr("提取配色", "Extract palette")) { manager.palette(file) }.disabled(manager.busy)
                Button(L10n.tr("贴到桌面", "Pin to screen")) { manager.pin(file) }.disabled(manager.busy)
                Button(L10n.tr("识别文字", "Recognize text")) { manager.recognize(file) }.disabled(manager.busy)
                if #available(macOS 15, *) {
                    Button(L10n.tr("翻译图片文字", "Translate image text")) {
                        manager.recognize(file, translate: true)
                    }.disabled(manager.busy)
                }
                Button(L10n.tr("复制图片", "Copy image")) { manager.copyImage(file) }.disabled(manager.busy)
            }
            Button(L10n.tr("在访达中显示", "Reveal in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
            Divider()
            Button(L10n.tr("移到废纸篓…", "Move to Trash…"), role: .destructive) { removal = [file] }
                .disabled(manager.busy || manager.scanning)
        }
    }
}

private struct CaptureImage: View {
    let file: CaptureFile
    let pixels: Int
    @State private var image: CGImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            } else if failed {
                Image(systemName: file.recording ? "film" : "photo.badge.exclamationmark").foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: file) {
            failed = false
            image = nil
            let result: CGImage?
            if file.recording { result = await CaptureLibrary.shared.recordingPoster(file, pixels: pixels) }
            else { result = await CaptureLibrary.shared.thumbnail(file, pixels: pixels) }
            guard !Task.isCancelled else { return }
            image = result
            failed = result == nil
        }
        .onDisappear { image = nil }
    }
}

private struct CapturePreview: View {
    @Environment(\.dismiss) private var dismiss
    let file: CaptureFile
    let manager: CaptureManager

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text(verbatim: file.name).font(.headline).truncationMode(.middle).lineLimit(1).textSelection(.enabled)
                Spacer()
                Button(L10n.tr("完成", "Done")) { dismiss() }
                    .buttonStyle(ToolActionStyle(.secondary)).keyboardShortcut(.cancelAction)
            }
            CaptureImage(file: file, pixels: 2048)
                .frame(maxWidth: .infinity, maxHeight: .infinity).toolSurface()
            HStack(spacing: 6) {
                Text(FileSizeFormatter.format(file.bytes)).foregroundStyle(.secondary).font(.callout)
                Spacer(minLength: 0)
                if manager.busy { ProgressView().controlSize(.small) }
                Button { dismiss(); manager.edit(file) } label: {
                    Label(L10n.tr("标注", "Annotate"), systemImage: "pencil.tip")
                }.disabled(manager.busy)
                Button { manager.recognize(file) } label: {
                    Label(L10n.tr("识别文字", "Grab text"), systemImage: "text.viewfinder")
                }.disabled(manager.busy)
                if #available(macOS 15, *) {
                    Button { manager.recognize(file, translate: true) } label: {
                        Label(L10n.tr("翻译", "Translate"), systemImage: DesktopShortcut.translate.icon)
                    }.disabled(manager.busy)
                }
                Button { manager.pin(file) } label: {
                    Label(L10n.tr("贴图", "Pin"), systemImage: "pin.fill")
                }.disabled(manager.busy)
                Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: {
                    Label(L10n.tr("在访达中显示", "Reveal in Finder"), systemImage: "folder")
                }.labelStyle(.iconOnly).help(L10n.tr("在访达中显示", "Reveal in Finder"))
                Button { manager.copyImage(file) } label: {
                    Label(L10n.tr("复制图片", "Copy image"), systemImage: "doc.on.doc")
                }.buttonStyle(ToolActionStyle(.primary, compact: true)).disabled(manager.busy)
            }
            .buttonStyle(ToolActionStyle(.secondary, compact: true))
            if !manager.notice.isEmpty { Text(manager.notice).font(.callout).foregroundStyle(.secondary) }
        }
        .padding(20).frame(width: 710, height: 472)
    }
}
