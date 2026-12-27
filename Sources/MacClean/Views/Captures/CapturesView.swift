import SwiftUI
import MacCleanKit

struct CapturesView: View {
    @Environment(\.moduleIsSelected) private var visible
    @State private var manager = CaptureManager.shared
    @State private var query = ""
    @State private var screenshotsOnly = true
    @AppStorage(CaptureManager.copyKey) private var copyAfterCapture = false
    @State private var selecting = false
    @State private var selected: Set<URL> = []
    @State private var preview: CaptureFile?
    @State private var removal: [CaptureFile] = []

    private var filtered: [CaptureFile] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return manager.files.filter { file in
            (!screenshotsOnly || file.isScreenshot) &&
                (term.isEmpty || file.name.localizedCaseInsensitiveContains(term))
        }
    }

    var body: some View {
        let files = filtered
        VStack(spacing: 13) {
            HStack(spacing: 8) {
                ToolHeader(item: .captures, subtitle: L10n.tr("截图时自动隐藏本窗口", "This window hides during capture"))
                Button { manager.capture(.screen) } label: {
                    Label(L10n.tr("全屏", "Screen"), systemImage: "display")
                }.buttonStyle(ToolActionStyle(.secondary))
                    .help(L10n.tr("截取主显示器", "Capture the main display"))
                Button { manager.capture(.window) } label: {
                    Label(L10n.tr("窗口", "Window"), systemImage: "macwindow")
                }.buttonStyle(ToolActionStyle(.secondary))
                Button { manager.capture(.region) } label: {
                    Label(L10n.tr("区域截图", "Selection"), systemImage: "viewfinder")
                }.buttonStyle(ToolActionStyle(.primary))
            }
            .disabled(manager.busy)

            if manager.needsPermission {
                HStack {
                    Label(L10n.tr("请允许屏幕录制，重启应用后再试。", "Allow screen recording, then restart the app."),
                          systemImage: "lock.circle")
                    Spacer()
                    Button(L10n.tr("打开设置", "Open Settings")) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                    }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                }.padding(10).toolSurface()
            }

            outputControls
            if let directory = manager.directory {
                galleryToolbar(directory: directory, count: files.count)
            }
            Group {
                if manager.directory != nil {
                    gallery(files)
                } else {
                    clipboardOnly
                }
            }
            .overlay(alignment: .bottom) {
                if !manager.notice.isEmpty {
                    Text(manager.notice)
                        .font(.callout.weight(.medium)).padding(.horizontal, 15).padding(.vertical, 9)
                        .background(.regularMaterial, in: Capsule()).padding(.bottom, 10).allowsHitTesting(false)
                }
            }

            if selecting, manager.directory != nil {
                HStack {
                    Button(selected.count == files.count ? L10n.tr("取消全选", "Deselect all") : L10n.tr("全选", "Select all")) {
                        selected = selected.count == files.count ? [] : Set(files.map(\.id))
                    }.buttonStyle(ToolActionStyle(.secondary, compact: true)).disabled(files.isEmpty)
                    Text(L10n.tr("已选择 \(selected.count) 项", "\(selected.count) selected")).foregroundStyle(.secondary)
                    Spacer()
                    Button { removal = files.filter { selected.contains($0.id) } } label: {
                        Label(L10n.tr("移到废纸篓", "Move to Trash"), systemImage: "trash")
                    }.buttonStyle(ToolActionStyle(.destructive)).disabled(selected.isEmpty || manager.busy)
                }
            }
        }
        .padding(24)
        .onChange(of: visible, initial: true) { _, active in
            manager.setVisible(active)
            if !active { preview = nil; selecting = false; selected.removeAll() }
        }
        .onDisappear { manager.setVisible(false) }
        .onChange(of: manager.directory) { _, _ in
            query = ""
            preview = nil
            removal = []
            screenshotsOnly = true
            selected.removeAll()
            selecting = false
        }
        .onChange(of: files.map(\.id)) { _, ids in selected.formIntersection(ids) }
        .respondsToModuleShortcuts(onScan: { manager.refresh() }, canScan: !manager.busy && manager.directory != nil)
        .sheet(item: $preview) { file in
            CapturePreview(file: file, manager: manager)
        }
        .alert(L10n.tr("将 \(removal.count) 项移到废纸篓？", "Move \(removal.count) items to Trash?"),
               isPresented: Binding(get: { !removal.isEmpty }, set: { if !$0 { removal = [] } }),
               presenting: removal) { files in
            Button(L10n.tr("取消", "Cancel"), role: .cancel) {}
            Button(L10n.tr("移到废纸篓", "Move to Trash"), role: .destructive) {
                manager.trash(files)
                selected.removeAll()
                selecting = false
            }
        } message: { files in
            Text(verbatim: files.prefix(5).map(\.name).joined(separator: "\n") + (files.count > 5 ? "\n…" : ""))
        }
    }

    private var outputControls: some View {
        HStack(spacing: 16) {
            Toggle(L10n.tr("保存到文件", "Save to file"),
                   isOn: Binding(get: { manager.directory != nil }, set: { manager.setSaving($0) }))
            Spacer(minLength: 4)
            if manager.directory != nil {
                Toggle(L10n.tr("同时复制到剪贴板", "Also copy to clipboard"), isOn: $copyAfterCapture)
            } else {
                Label(L10n.tr("仅复制到剪贴板", "Clipboard only"), systemImage: "doc.on.clipboard")
                    .foregroundStyle(.secondary)
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .font(.callout.weight(.medium))
        .padding(.horizontal, 14).padding(.vertical, 11).toolSurface()
        .disabled(manager.busy)
    }

    private var clipboardOnly: some View {
        VStack(spacing: 10) {
            Image(systemName: "clipboard.fill")
                .font(.system(size: 38, weight: .medium))
                .foregroundStyle(Color.accentColor.gradient)
                .accessibilityHidden(true)
            Text(L10n.tr("截图后按 ⌘V 粘贴", "Press ⌘V to paste your screenshot"))
                .font(.system(size: 18, weight: .semibold, design: .rounded))
            Text(L10n.tr("不会生成图片文件，也不会读取截图目录。", "No files are created and no screenshot folder is read."))
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolSurface()
    }

    @ViewBuilder private func galleryToolbar(directory: URL, count: Int) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L10n.tr("搜索文件名", "Search filenames"), text: $query).textFieldStyle(.plain)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).accessibilityLabel(L10n.tr("清空", "Clear"))
            }
            Picker("", selection: $screenshotsOnly) {
                Text(L10n.tr("仅截图", "Screenshots")).tag(true)
                Text(L10n.tr("全部图片", "All images")).tag(false)
            }.labelsHidden().pickerStyle(.segmented).fixedSize()
            Button(selecting ? L10n.tr("完成", "Done") : L10n.tr("选择", "Select")) {
                selecting.toggle()
                selected.removeAll()
            }.buttonStyle(ToolActionStyle(.secondary, compact: true))
                .disabled(count == 0 && !selecting)
        }
        .padding(.horizontal, 13).padding(.vertical, 9).toolSurface()

        HStack(spacing: 8) {
            Button { NSWorkspace.shared.open(directory) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill").foregroundStyle(Color.accentColor)
                    Text(verbatim: (directory.path as NSString).abbreviatingWithTildeInPath)
                        .lineLimit(1).truncationMode(.middle)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help(directory.path)
            Text(L10n.tr("\(count) 张", "\(count) images"))
                .foregroundStyle(.secondary).monospacedDigit().fixedSize()
            Spacer(minLength: 2)
            if manager.busy || manager.scanning { ProgressView().controlSize(.small) }
            Menu {
                Button(L10n.tr("选择保存位置…", "Choose destination…")) { manager.chooseFolder() }
                Button(L10n.tr("使用系统截图目录", "Use system screenshot folder")) { manager.changeFolder(nil) }
            } label: {
                Label(L10n.tr("保存位置", "Destination"), systemImage: "folder.badge.gearshape")
            }.menuStyle(.button).buttonStyle(ToolActionStyle(.secondary, compact: true))
                .fixedSize().disabled(manager.busy)
            Button { manager.refresh() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(ToolIconStyle()).disabled(manager.busy || manager.scanning)
                .accessibilityLabel(L10n.tr("刷新", "Refresh"))
        }
    }

    @ViewBuilder private func gallery(_ files: [CaptureFile]) -> some View {
        Group {
            if !manager.failure.isEmpty {
                ContentUnavailableView {
                    Label(L10n.tr("无法读取文件夹", "Folder unavailable"), systemImage: "folder.badge.questionmark")
                } description: {
                    Text(manager.failure)
                } actions: {
                    Button(L10n.tr("选择文件夹", "Choose folder")) { manager.chooseFolder() }
                        .buttonStyle(ToolActionStyle(.secondary))
                }
            } else if manager.scanning && files.isEmpty {
                ProgressView()
            } else if files.isEmpty {
                ContentUnavailableView {
                    Label(L10n.tr("未找到图片", "No images found"), systemImage: "photo.on.rectangle")
                } description: {
                    Text(screenshotsOnly && query.isEmpty
                         ? L10n.tr("截取一张新图，或切换到“全部图片”查看其他文件。", "Take a screenshot or switch to All images to browse this folder.")
                         : L10n.tr("请更换文件夹或搜索词。", "Try another folder or search term."))
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 194, maximum: 310), spacing: 15)], spacing: 18) {
                        ForEach(files) { file in
                            card(file)
                        }
                    }
                    .padding(15)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 17)).toolSurface()
    }

    private func card(_ file: CaptureFile) -> some View {
        let checked = selected.contains(file.id)
        return Button {
            if selecting {
                if checked { selected.remove(file.id) } else { selected.insert(file.id) }
            } else { preview = file }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Rectangle().fill(Color.primary.opacity(0.055))
                    .aspectRatio(1.65, contentMode: .fit)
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
                                .foregroundStyle(checked ? Color.white : .primary, Color.accentColor)
                                .font(.title2).background(.regularMaterial, in: Circle()).padding(8)
                        }
                    }
                Text(verbatim: file.name).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                HStack {
                    Text(file.date.formatted(date: .numeric, time: .shortened))
                    Spacer(minLength: 4)
                    Text(FileSizeFormatter.format(file.bytes))
                }.font(.caption).lineLimit(1).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(checked ? .isSelected : [])
        .help(file.name)
        .contextMenu {
            Button(L10n.tr("预览", "Preview")) { preview = file }
            Button(L10n.tr("复制图片", "Copy image")) { manager.copyImage(file) }
            Button(L10n.tr("在访达中显示", "Reveal in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
            Divider()
            Button(L10n.tr("移到废纸篓…", "Move to Trash…"), role: .destructive) { removal = [file] }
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
                Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: file) {
            failed = false
            image = nil
            let result = await CaptureLibrary.shared.thumbnail(file, pixels: pixels)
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
            HStack {
                Text(FileSizeFormatter.format(file.bytes)).foregroundStyle(.secondary)
                Spacer()
                Button { NSWorkspace.shared.activateFileViewerSelecting([file.url]) } label: {
                    Label(L10n.tr("在访达中显示", "Reveal in Finder"), systemImage: "folder")
                }.buttonStyle(ToolActionStyle(.secondary))
                Button { manager.copyImage(file) } label: {
                    Label(L10n.tr("复制图片", "Copy image"), systemImage: "doc.on.doc")
                }.buttonStyle(ToolActionStyle(.primary)).disabled(manager.busy)
            }
            if !manager.notice.isEmpty { Text(manager.notice).font(.callout).foregroundStyle(.secondary) }
        }
        .padding(20).frame(width: 710, height: 472)
    }
}
