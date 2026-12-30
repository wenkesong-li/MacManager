import MacCleanKit
import QuickLook
import SwiftUI

struct CaptureGallery: View {
    let source: CaptureSource
    var history: Binding<URL?>?
    private let manager = CaptureManager.shared
    @State private var query = ""
    private enum Ordering: String { case recent, largest, name }
    @State private var ordering = Ordering.recent
    @State private var recentDays = 0
    private var hasFilters: Bool { !query.isEmpty || recentDays != 0 }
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
        let since = recentDays == 0 ? Date.distantPast : Date.now.addingTimeInterval(-Double(recentDays) * 86_400)
        let rows = manager.files.filter {
            $0.date >= since && (!capturesOnly || $0.isCapture)
                && (term.isEmpty || $0.name.localizedStandardContains(term))
        }
        switch ordering {
        case .recent: return rows
        case .largest: return rows.sorted { $0.bytes > $1.bytes }
        case .name: return rows.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    var body: some View {
        let files = filtered
        VStack(spacing: 0) {
            toolbar(files)
            Divider()
            grid(files)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .toolSurface()
        .onChange(of: files) { _, current in
            selected.formIntersection(current)
            if current.isEmpty && !manager.scanning { selecting = false }
            if let preview, !current.contains(preview) { self.preview = nil }
            if let movie, !current.contains(where: { $0.url == movie }) { self.movie = nil }
        }
        .respondsToModuleShortcuts(onScan: { manager.refresh() }, canScan: !manager.busy && !manager.scanning)
        .sheet(item: $preview) { file in
            CapturePreview(file: file, manager: manager)
        }
        .quickLookPreview($movie)
        .alert(L10n.format("将 \(removal.count) 项移到废纸篓？", "Move \(removal.count) items to Trash?"),
               isPresented: Binding(get: { !removal.isEmpty }, set: { if !$0 { removal = [] } }),
               presenting: removal) { files in
            Button(L10n.tr("取消", "Cancel"), role: .cancel) {}
            Button(L10n.tr("移到废纸篓", "Move to Trash"), role: .destructive) {
                guard source == manager.source, !manager.busy, !manager.scanning,
                      Set(files).isSubset(of: Set(manager.files)) else { return }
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

    private var dateFilter: some View {
        Menu {
            Picker(L10n.tr("修改时间", "Modified"), selection: $recentDays) {
                Text(L10n.tr("全部时间", "Any time")).tag(0)
                Text(L10n.tr("最近 24 小时", "Last 24 hours")).tag(1)
                Text(L10n.tr("最近 7 天", "Last 7 days")).tag(7)
            }.pickerStyle(.inline)
        } label: {
            Label(recentDays == 0 ? L10n.tr("时间", "Date") : recentDays == 1 ? "24h" : "7d",
                  systemImage: recentDays == 0 ? "calendar" : "calendar.badge.clock")
                .foregroundStyle(recentDays == 0 ? Color.managerMuted : Color.managerAccent)
        }.menuStyle(.borderlessButton).fixedSize()
        .accessibilityLabel(L10n.tr("按修改时间筛选", "Filter by modification time"))
    }

    private func displaySize(_ files: [CaptureFile]) -> String {
        var total: UInt64 = 0
        for file in files where !selecting || selected.contains(file) {
            let (sum, overflow) = total.addingReportingOverflow(file.bytes)
            total = overflow ? UInt64.max : sum
        }
        return FileSizeFormatter.format(total)
    }

    private func toolbar(_ files: [CaptureFile]) -> some View {
        VStack(spacing: 8) {
            ToolHeadingLayout(spacing: 7, minimumTitleWidth: 138) {
                HStack(spacing: 7) {
                    ManagerSymbol(recordings ? "film" : "photo.on.rectangle")
                        .foregroundStyle(Color.managerAccent).accessibilityHidden(true)
                    Text(selecting ? L10n.format("已选 \(selected.count) 项", "\(selected.count) selected")
                         : recordings ? L10n.tr("录屏文件", "Recordings") : L10n.tr("截图库", "Screenshots"))
                        .font(.headline).fixedSize(horizontal: false, vertical: true).layoutPriority(1)
                    if !selecting {
                        Text(files.count.formatted()).font(.caption.monospacedDigit()).foregroundStyle(Color.managerMuted)
                    }
                    if !files.isEmpty {
                        ViewThatFits(in: .horizontal) {
                            Text(displaySize(files))
                            .font(.caption.monospacedDigit()).foregroundStyle(Color.managerMuted).fixedSize()
                            Color.clear.frame(width: 0, height: 0)
                        }
                    }
                }
                if manager.scanning && !files.isEmpty {
                    TaskSpinner(size: 15).accessibilityLabel(L10n.tr("正在读取目录…", "Reading folder…"))
                }
                if !selecting {
                    Button { manager.refresh() } label: { ManagerSymbol("arrow.clockwise") }
                        .buttonStyle(ToolIconStyle())
                        .accessibilityLabel(L10n.tr("刷新文件列表", "Refresh files"))
                        .disabled(manager.busy || manager.scanning)
                        .help(ShortcutCenter.shared.hint(.scan, label: L10n.tr("刷新文件列表", "Refresh files")))
                }
                Button(selecting ? L10n.tr("完成", "Done") : L10n.tr("选择", "Select")) {
                    selecting.toggle()
                    selected.removeAll()
                }.disabled((files.isEmpty || manager.busy) && !selecting)
                if selecting {
                    let allSelected = !files.isEmpty && files.allSatisfy(selected.contains)
                    Button(allSelected ? L10n.tr("取消全选", "Deselect all") : L10n.tr("全选", "Select all")) {
                        selected = allSelected ? [] : Set(files)
                    }.disabled(files.isEmpty || manager.scanning || manager.busy)
                    Button { removal = files.filter(selected.contains) } label: {
                        Label(L10n.tr("移到废纸篓…", "Move to Trash…"), managerSymbol: "trash")
                    }
                    .buttonStyle(ToolActionStyle(.destructive, compact: true))
                    .disabled(selected.isEmpty || manager.busy || manager.scanning)
                } else {
                    destination
                }
            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
            FilterToolbar(filterFirst: false, searchWidth: 280, spacing: 8) {
                HStack(spacing: 8) {
                    ToolSearchField(L10n.tr("搜索文件名", "Search filenames"), text: $query)
                    dateFilter
                    Menu {
                        Picker(L10n.tr("排序", "Sort"), selection: $ordering) {
                            Text(L10n.tr("最近修改", "Newest first")).tag(Ordering.recent)
                            Text(L10n.tr("占用最大", "Largest first")).tag(Ordering.largest)
                            Text(L10n.tr("文件名", "Filename")).tag(Ordering.name)
                        }.pickerStyle(.inline)
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .foregroundStyle(ordering == .recent ? Color.secondary : .managerAccent)
                            .frame(width: 28, height: 28).contentShape(Rectangle())
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel(L10n.tr("文件排序", "Sort files"))
                    .help(L10n.tr("按修改时间、占用大小或文件名排序", "Sort by modification time, size or filename"))
                }
                ToolFilter(title: L10n.tr("文件范围", "Files"), selection: $capturesOnly, options: [
                    .init(true, recordings ? L10n.tr("仅录屏", "Recordings") : L10n.tr("仅截图", "Screenshots"),
                          recordings ? "record.circle" : "viewfinder"),
                    .init(false, recordings ? L10n.tr("视频与 GIF", "Videos & GIFs") : L10n.tr("全部图片", "All images"),
                          recordings ? "film" : "photo.on.rectangle")
                ])
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 10)
    }

    @ViewBuilder private var destination: some View {
        Button { NSWorkspace.shared.open(source.directory) } label: {
            Label(source.directory.path == "/" ? "/" : source.directory.lastPathComponent, managerSymbol: "folder")
                .lineLimit(1).truncationMode(.middle).frame(maxWidth: 145, alignment: .leading)
        }
        .help(source.directory.path)
        .accessibilityLabel(L10n.tr("在访达中打开", "Open in Finder") + " " + source.directory.path)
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
            if manager.scanning && files.isEmpty {
                TaskActivity(L10n.tr("正在读取目录…", "Reading folder…"), detail: source.directory.lastPathComponent)
                    .frame(maxWidth: 340).padding(.horizontal, 16)
            } else if !manager.failure.isEmpty {
                ContentUnavailableView {
                    Label(L10n.tr("无法读取文件夹", "Folder unavailable"), managerSymbol: "folder.badge.questionmark")
                } description: {
                    Text(manager.failure)
                } actions: {
                    Button(L10n.tr("重新读取", "Retry")) { manager.refresh() }
                        .buttonStyle(ToolActionStyle(.primary)).disabled(manager.busy || manager.scanning)
                    Button(L10n.tr("选择文件夹", "Choose folder")) { chooseFolder() }
                        .buttonStyle(ToolActionStyle(.secondary)).disabled(manager.busy)
                }
            } else if files.isEmpty {
                FitOrScroll {
                    VStack(spacing: 9) {
                        ManagerSymbol(recordings ? "film" : "photo.on.rectangle")
                            .font(.title2).foregroundStyle(Color.managerAccent)
                        Text(recordings ? L10n.tr("未找到录屏", "No recordings") : L10n.tr("未找到图片", "No images")).font(.headline)
                        if hasFilters {
                            Button(L10n.tr("清除筛选", "Clear filters")) { query = ""; recentDays = 0 }
                                .buttonStyle(ToolActionStyle(.secondary, compact: true))
                        } else if capturesOnly && !manager.files.isEmpty {
                            Button(recordings ? L10n.tr("查看视频与 GIF", "Show videos and GIFs") : L10n.tr("查看全部图片", "Show all images")) {
                                capturesOnly = false
                            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                        } else {
                            Text(recordings ? L10n.tr("录制完成后会自动显示在此处。", "Finished recordings will appear here.")
                                            : manager.directory == nil ? L10n.tr("正在查看历史目录，新截图仅复制到剪贴板。", "Viewing history. New captures go to the clipboard only.")
                                            : L10n.tr("截图会自动显示在此处，也可以拖入图片进行标注。", "Saved captures appear here. Drop an image to annotate it."))
                                .font(.callout).foregroundStyle(.secondary)
                            Button(L10n.tr("选择其他文件夹…", "Choose another folder…")) { chooseFolder() }
                                .buttonStyle(ToolActionStyle(.secondary, compact: true)).disabled(manager.busy)
                        }
                    }.padding(10).multilineTextAlignment(.center)
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 205, maximum: 320), spacing: 12)], spacing: 18) {
                        ForEach(files) { file in card(file) }
                    }
                    .padding(15)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .taskStage(manager.scanning && files.isEmpty)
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
                    Rectangle().fill(Color.managerCanvas)
                        .aspectRatio(1.85, contentMode: .fit)
                        .overlay { CaptureImage(file: file, pixels: 620) }
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10).strokeBorder(
                                checked ? Color.managerAccent : .primary.opacity(0.09), lineWidth: checked ? 3 : 1)
                        }
                        .overlay(alignment: .topTrailing) {
                            if selecting {
                                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(checked ? Color.white : Color.primary, Color.managerAccent)
                                    .font(.title2).background(.regularMaterial, in: Circle()).padding(8)
                            } else if recordings {
                                Text(file.url.pathExtension.uppercased()).font(.caption.bold())
                                    .padding(.horizontal, 6).padding(.vertical, 3).background(.regularMaterial, in: Capsule()).padding(7)
                            }
                        }
                    Text(verbatim: file.name).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                    HStack {
                        Text(file.date.displayString(date: .numeric, time: .shortened))
                        Spacer(minLength: 4)
                        Text(FileSizeFormatter.format(file.bytes))
                    }.font(.caption).lineLimit(1).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(ToolFeedback(radius: 10, tint: .managerAccent))
            .accessibilityAddTraits(checked ? .isSelected : [])
            .help(file.name)
            .accessibilityHint(selecting ? L10n.tr("切换选择", "Toggle selection") : L10n.tr("预览文件", "Preview file"))
            if !selecting {
                HStack(spacing: 6) {
                    Button { open(file) } label: {
                        Label(recordings ? L10n.tr("播放", "Play") : L10n.tr("查看", "View"),
                              managerSymbol: recordings ? "play.fill" : "eye")
                    }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                    Spacer(minLength: 0)
                    if recordings {
                        Button { manager.copyRecording(file) } label: {
                            ManagerSymbol("doc.on.doc")
                        }.buttonStyle(ToolIconStyle())
                            .accessibilityLabel(L10n.tr("复制录屏文件", "Copy recording file"))
                            .help(L10n.tr("复制录屏文件", "Copy recording file"))
                            .disabled(manager.busy)
                    } else if #available(macOS 15, *) {
                        Button { manager.recognize(file, translate: true) } label: {
                            ManagerSymbol(DesktopShortcut.translate.icon)
                        }.buttonStyle(ToolIconStyle())
                            .accessibilityLabel(L10n.tr("翻译图片文字", "Translate image text"))
                            .help(L10n.tr("翻译图片文字", "Translate image text"))
                            .disabled(manager.busy)
                    }
                    Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: {
                        ManagerSymbol("folder")
                    }.buttonStyle(ToolIconStyle())
                        .accessibilityLabel(L10n.tr("在访达中显示", "Reveal in Finder"))
                        .help(L10n.tr("在访达中显示", "Reveal in Finder"))
                    Button { removal = [file] } label: { ManagerSymbol("trash") }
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
                Button(L10n.tr("图片预览", "Image Viewer")) { ImageViewer.shared.open([file.url]) }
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
                ManagerSymbol(file.recording ? "film" : "photo.badge.exclamationmark").foregroundStyle(.secondary)
            } else if pixels >= 2048 {
                TaskActivity(L10n.tr("正在读取…", "Loading…"), detail: file.name).frame(maxWidth: 320)
            } else {
                // Avoid starting a separate animation clock for every visible thumbnail.
                ManagerSymbol("photo").foregroundStyle(Color.managerMuted)
                    .accessibilityLabel(L10n.tr("正在读取…", "Loading…"))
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
                if manager.busy { TaskSpinner(size: 15) }
                Button { dismiss(); manager.edit(file) } label: {
                    Label(L10n.tr("标注", "Annotate"), managerSymbol: "pencil.tip")
                }.disabled(manager.busy)
                Button { manager.recognize(file) } label: {
                    Label(L10n.tr("识别文字", "Grab text"), managerSymbol: "text.viewfinder")
                }.disabled(manager.busy)
                if #available(macOS 15, *) {
                    Button { manager.recognize(file, translate: true) } label: {
                        Label(L10n.tr("翻译", "Translate"), managerSymbol: DesktopShortcut.translate.icon)
                    }.disabled(manager.busy)
                }
                Button { manager.pin(file) } label: {
                    Label(L10n.tr("贴图", "Pin"), managerSymbol: "pin.fill")
                }.disabled(manager.busy)
                Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: {
                    Label(L10n.tr("在访达中显示", "Reveal in Finder"), managerSymbol: "folder")
                }.labelStyle(.iconOnly).help(L10n.tr("在访达中显示", "Reveal in Finder"))
                Button { manager.copyImage(file) } label: {
                    Label(L10n.tr("复制图片", "Copy image"), managerSymbol: "doc.on.doc")
                }.buttonStyle(ToolActionStyle(.primary, compact: true)).disabled(manager.busy)
            }
            .buttonStyle(ToolActionStyle(.secondary, compact: true))
            if !manager.notice.isEmpty { Text(manager.notice).font(.callout).foregroundStyle(.secondary) }
        }
        .padding(20).frame(width: 710, height: 472)
    }
}
