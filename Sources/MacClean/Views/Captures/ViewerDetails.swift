import AppKit
import MacCleanKit
import SwiftUI
import UniformTypeIdentifiers

struct ViewerFilmstrip: View {
    let files: [URL]
    let index: Int
    let select: (Int) -> Void
    @Environment(\.reduceWorkspaceMotion) private var reduced

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 7) {
                    ForEach(files.indices, id: \.self) { position in
                        let file = files[position]
                        Button { select(position) } label: {
                            FilmstripImage(url: file, selected: position == index)
                                .id(file)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(file.lastPathComponent)
                        .accessibilityValue(L10n.format("第 \(position + 1) 张，共 \(files.count) 张",
                                                    "\(position + 1) of \(files.count)"))
                        .accessibilityAddTraits(position == index ? .isSelected : [])
                        .help(file.lastPathComponent)
                        .id(position)
                    }
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 82)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onChange(of: index, initial: true) { previous, current in
                guard files.indices.contains(current) else { return }
                // Avoid decoding all the intermediate cells on a long jump.
                if !reduced, files.indices.contains(previous), abs(current - previous) == 1 {
                    withAnimation(.easeOut(duration: 0.16)) { reader.scrollTo(current, anchor: .center) }
                } else {
                    reader.scrollTo(current, anchor: .center)
                }
            }
            .onChange(of: files.first) {
                if files.indices.contains(index) { reader.scrollTo(index, anchor: .center) }
            }
        }
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .accessibilityLabel(L10n.tr("图片缩略图", "Image thumbnails"))
    }
}

private struct FilmstripImage: View {
    let url: URL
    let selected: Bool
    @State private var thumbnail: CGImage?
    @State private var unavailable = false
    @State private var hovered = false

    var body: some View {
        let border = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let tint = selected || hovered ? Color.managerAccent : Color.primary
        ZStack {
            if let thumbnail {
                Image(decorative: thumbnail, scale: 1)
                    .resizable().scaledToFit()
            } else {
                ManagerSymbol(unavailable ? "photo.badge.exclamationmark" : "photo")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 74, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .padding(4)
        .background(tint.opacity(selected ? 0.13 : 0.05), in: border)
        .overlay {
            border.strokeBorder(tint.opacity(selected ? 1 : hovered ? 0.65 : 0.08),
                                lineWidth: selected ? 2 : 1)
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .task(id: url) {
            unavailable = false
            let result = await ImageLibrary.thumbnail(url)
            guard !Task.isCancelled else { return }
            thumbnail = result
            unavailable = result == nil
        }
        .onDisappear { thumbnail = nil }
    }
}

struct ViewerInfo: View {
    let url: URL
    let frame: ViewerFrame
    @State private var copied: URL?

    var body: some View {
        // The decoder reports the detected format first when it has a preferred
        // extension. Remaining fields may be missing, so keep their original order.
        let format = frame.details.first.flatMap { candidate -> String? in
            guard UTType(filenameExtension: candidate.lowercased())?.conforms(to: .image) == true else { return nil }
            return candidate
        }
        let metadata = frame.details.dropFirst(format == nil ? 0 : 1)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(verbatim: url.lastPathComponent)
                    .font(.system(size: 14, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                Divider()
                VStack(spacing: 10) {
                    fact(L10n.tr("格式", "Format"), format ?? url.pathExtension.uppercased())
                    fact(L10n.tr("原始尺寸", "Original"), "\(frame.width) × \(frame.height) px")
                    if frame.image.width != frame.width || frame.image.height != frame.height {
                        fact(L10n.tr("预览采样", "Sampled"), "\(frame.image.width) × \(frame.image.height) px")
                    }
                    fact(L10n.tr("文件大小", "File size"), FileSizeFormatter.format(frame.bytes))
                }
                if !metadata.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 7) {
                        heading(L10n.tr("图像信息", "Image metadata"))
                        ForEach(metadata.indices, id: \.self) { position in
                            Text(verbatim: metadata[position]).textSelection(.enabled)
                        }
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    heading(L10n.tr("文件路径", "File path"))
                    Text(verbatim: url.path).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        let board = NSPasteboard.general
                        board.clearContents()
                        if board.setString(url.path, forType: .string) { copied = url }
                    } label: {
                        Label(copied == url ? L10n.tr("已复制", "Copied") : L10n.tr("复制路径", "Copy path"),
                              managerSymbol: copied == url ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: {
                        Label(L10n.tr("在访达中显示", "Reveal in Finder"), managerSymbol: "folder")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(ToolActionStyle(.secondary, compact: true))
            }
            .font(.system(size: 12))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(15)
        }
        .scrollBounceBehavior(.basedOnSize)
        .id(url)
        .background(Color.managerPanel)
        .overlay(alignment: .leading) { Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 1) }
        .task(id: copied) {
            guard copied != nil else { return }
            do { try await Task.sleep(for: .seconds(1.4)) } catch { return }
            copied = nil
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).fontWeight(.semibold).foregroundStyle(Color.managerMuted)
            .accessibilityAddTraits(.isHeader)
    }

    private func fact(_ name: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(name).foregroundStyle(Color.managerMuted)
            Spacer(minLength: 0)
            Text(verbatim: value).monospacedDigit().textSelection(.enabled)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}
