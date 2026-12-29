import Foundation
import CoreGraphics

/// File type category for treemap color coding (inspired by Space Sniffer).
public enum FileTypeCategory: String, Sendable, CaseIterable {
    case folders
    case documents
    case images
    case video
    case audio
    case archives
    case code
    case diskImages
    case applications
    case system
    case other

    public var label: String {
        switch self {
        case .folders: L10n.tr("文件夹", "Folders", "Папки")
        case .documents: L10n.tr("文档", "Documents", "Документы")
        case .images: L10n.tr("图片", "Images", "Изображения")
        case .video: L10n.tr("视频", "Video", "Видео")
        case .audio: L10n.tr("音频", "Audio", "Аудио")
        case .archives: L10n.tr("压缩包", "Archives", "Архивы")
        case .code: L10n.tr("代码", "Code", "Код")
        case .diskImages: L10n.tr("磁盘映像", "Disk Images", "Образы дисков")
        case .applications: L10n.tr("应用程序", "Applications", "Приложения")
        case .system: L10n.tr("系统", "System", "Система")
        case .other: L10n.tr("其他", "Other", "Другое")
        }
    }

    private static let types: [String: FileTypeCategory] = {
        let groups: [(FileTypeCategory, String)] = [
            (.applications, "app pkg mpkg ipa"),
            (.archives, "7z bz2 gz lz4 rar tar tbz2 tgz txz xz zip zst"),
            (.audio, "aac aiff alac caf flac m4a mp3 ogg opus wav wma"),
            (.code, "c cpp cs css go h html java js json jsx kt m mm php plist py rb rs sh swift toml ts tsx xml yaml yml entitlements"),
            (.diskImages, "dmg img iso sparsebundle sparseimage vdi vmdk"),
            (.documents, "csv doc docx epub key md numbers ods odt pages pdf ppt pptx rtf txt xls xlsx"),
            (.images, "avif bmp dng gif heic heif jpeg jpg png raw svg tif tiff webp"),
            (.system, "bundle cache db dylib framework kext log sqlite sqlite3"),
            (.video, "avi flv m4v mkv mov mp4 mpeg webm wmv")
        ]
        var index = [String: FileTypeCategory]()
        for (type, extensions) in groups {
            for ext in extensions.split(separator: " ") { index[String(ext)] = type }
        }
        return index
    }()

    public static func category(forFileExtension ext: String, isDirectory: Bool) -> FileTypeCategory {
        guard !isDirectory else { return .folders }
        return types[ext.lowercased()] ?? .other
    }
}

public struct TreemapNode: Sendable {
    fileprivate let identity = UUID()
    public let name: String
    public let size: UInt64
    public let url: URL
    public let isDirectory: Bool
    public let fileExtension: String
    public let children: [TreemapNode]

    public init(
        name: String, size: UInt64, url: URL, isDirectory: Bool,
        fileExtension: String = "", children: [TreemapNode] = []
    ) {
        self.url = url
        self.name = name
        self.size = size
        self.isDirectory = isDirectory
        self.fileExtension = fileExtension
        self.children = children
    }

    public var fileTypeCategory: FileTypeCategory {
        .category(forFileExtension: fileExtension.isEmpty ? url.pathExtension : fileExtension,
                  isDirectory: isDirectory)
    }

    public var formattedSize: String {
        if let bytes = Int64(exactly: size) { return FileSizeFormatter.format(bytes) }
        return (Double(size) / 1e18).formatted(.number.precision(.fractionLength(2))) + " EB"
    }
}

public struct TreemapRect: Identifiable, Sendable {
    // Preserve SwiftUI identity when a resize lays out the same nodes again.
    public var id: UUID { node.identity }
    public let node: TreemapNode
    public let rect: CGRect

    public init(node: TreemapNode, rect: CGRect) {
        self.node = node
        self.rect = rect
    }
}

/// Squarified treemap (Bruls, Huijing and van Wijk). Work in byte weights
/// until the final split, so there is no need to create a pixel-area array.
public enum SquarifiedTreemap {
    public static func layout(nodes: [TreemapNode], in rect: CGRect) -> [TreemapRect] {
        guard rect.size.width > 0, rect.size.height > 0,
              rect.minX.isFinite, rect.maxX.isFinite,
              rect.minY.isFinite, rect.maxY.isFinite else { return [] }

        let ranked = nodes.sorted { $0.size > $1.size }
        guard let last = ranked.lastIndex(where: { $0.size > 0 }) else { return [] }

        // Summing from the smallest value keeps tiny trailing files measurable
        // even if the largest one is many orders of magnitude bigger.
        var suffix = Array(repeating: 0.0, count: last + 2)
        for i in (0...last).reversed() {
            suffix[i] = Double(ranked[i].size) + suffix[i + 1]
        }

        var free = rect
        var cells = [TreemapRect]()
        cells.reserveCapacity(ranked.count)
        var start = 0
        while start <= last {
            let horizontal = free.width >= free.height
            let long = max(free.width, free.height)
            let short = min(free.width, free.height)
            let largest = Double(ranked[start].size)
            let remaining = suffix[start]
            var end = start
            var sum = 0.0
            var best = Double.infinity

            // The extreme sizes determine a strip’s worst aspect ratio.
            // Each candidate needs constant work and no slice allocation.
            while end <= last {
                let smallest = Double(ranked[end].size)
                let candidate = sum + smallest
                let thickness = long * (candidate / remaining)
                let score = aspect(smallest: smallest, largest: largest,
                                   squareWeight: candidate * (thickness / short))
                if end > start && score > best { break }
                best = score
                sum = candidate
                end += 1
            }

            let extent = end > last ? long : long * min(1, sum / remaining)
            let split = free.divided(atDistance: extent, from: horizontal ? .minXEdge : .minYEdge)
            free = split.remainder
            var strip = split.slice
            var used = 0.0
            for i in start..<end {
                used += Double(ranked[i].size)
                let position = short * min(1, used / sum)
                let available = horizontal ? strip.height : strip.width
                let length = i == end - 1 ? available : max(0, position - (short - available))
                let part = strip.divided(atDistance: min(length, available),
                                         from: horizontal ? .minYEdge : .minXEdge)
                cells.append(TreemapRect(node: ranked[i], rect: part.slice))
                strip = part.remainder
            }
            start = end
        }

        // Keep zero-byte rows in the ranked list without giving them area.
        let empty = CGRect(x: rect.maxX, y: rect.maxY, width: 0, height: 0)
        for node in ranked.dropFirst(last + 1) {
            cells.append(TreemapRect(node: node, rect: empty))
        }
        return cells
    }

    private static func aspect(smallest: Double, largest: Double, squareWeight: Double) -> Double {
        guard smallest > 0, squareWeight > 0, squareWeight.isFinite else { return .infinity }
        return max(largest / squareWeight, squareWeight / smallest)
    }

    public static func worstAspectRatio(
        areas: [Double], totalArea: Double, sideLength: Double
    ) -> Double {
        guard totalArea > 0, sideLength > 0, let lower = areas.min(), let upper = areas.max(),
              areas.allSatisfy({ $0.isFinite }) else { return .infinity }
        let width = totalArea / sideLength
        return aspect(smallest: lower, largest: upper, squareWeight: width * width)
    }
}
