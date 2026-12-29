import Darwin
import Foundation
import ImageIO
import MacCleanKit
import UniformTypeIdentifiers

struct ViewerFrame: Sendable {
    let image: CGImage
    let width: Int
    let height: Int
    let bytes: Int64
    let details: [String]
    let animated: Data?
}

enum ImageLibrary {
    // Some ImageIO decoders also accept documents. Neither the extension filter
    // nor the decoder should accept those, even when a file was renamed.
    private static let imageTypes: [UTType] = {
        let identifiers = CGImageSourceCopyTypeIdentifiers() as? [String] ?? []
        return identifiers.compactMap { UTType($0) }.filter { $0.conforms(to: .image) && !$0.conforms(to: .pdf) }
    }()
    private static let extensions = Set(imageTypes.flatMap { $0.tags[.filenameExtension] ?? [] }.map { $0.lowercased() })

    static func supports(_ url: URL) -> Bool {
        url.isFileURL && !url.hasDirectoryPath && extensions.contains(url.pathExtension.lowercased())
    }

    // Directory listing only inspects metadata. Never follow an alias, expand a
    // package, or ask a cloud provider to materialize an offline placeholder.
    private static func localItem(_ url: URL, directory: Bool) -> stat? {
        guard url.isFileURL else { return nil }
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_flags & UInt32(SF_DATALESS) == 0,
              (info.st_mode & S_IFMT) == (directory ? S_IFDIR : S_IFREG),
              directory || info.st_size > 0,
              let values = try? url.resourceValues(forKeys: [
                .isAliasFileKey, .isPackageKey, .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey
              ]),
              values.isAliasFile != true, !directory || values.isPackage != true else { return nil }
        if values.isUbiquitousItem == true {
            guard let status = values.ubiquitousItemDownloadingStatus, status != .notDownloaded else { return nil }
        }
        return info
    }

    private static func siblings(in folder: URL) -> [URL] {
        guard localItem(folder, directory: true) != nil,
              let contents = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
              ) else { return [] }
        var files = [URL]()
        for entry in contents {
            if Task.isCancelled { return [] }
            guard supports(entry), localItem(entry, directory: false) != nil else { continue }
            files.append(folder.appendingPathComponent(entry.lastPathComponent, isDirectory: false))
        }
        return files.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    static func sequence(_ urls: [URL]) async -> [URL] {
        var seen = Set<URL>()
        var files = [URL]()
        for url in urls {
            guard !Task.isCancelled else { return [] }
            if supports(url), localItem(url, directory: false) != nil {
                if urls.count == 1 {
                    let nearby = siblings(in: url.deletingLastPathComponent())
                    // An explicitly opened hidden file or a sandbox grant for
                    // only one file still needs to yield a usable selection.
                    return nearby.contains(url) ? nearby : [url]
                }
                if seen.insert(url.standardizedFileURL).inserted { files.append(url) }
            } else {
                for item in siblings(in: url) where seen.insert(item.standardizedFileURL).inserted {
                    files.append(item)
                }
            }
        }
        return files
    }

    // Keep a large decode and a thumbnail decode independent. Rapid navigation
    // can cancel queued jobs without launching a decoder for each cell.
    private static let fullSize = Decoder()
    private static let previews = Decoder()

    static func decode(_ url: URL, maxPixels: Int) async throws -> ViewerFrame {
        try await fullSize.load(url, maxPixels: maxPixels)
    }

    static func thumbnail(_ url: URL) async -> CGImage? {
        await previews.thumbnail(url)
    }

    private actor Decoder {
        private let cache = NSCache<NSString, CGImage>()

        init() {
            cache.countLimit = 120
            cache.totalCostLimit = 24 * 1024 * 1024
        }

        func thumbnail(_ url: URL) -> CGImage? {
            guard !Task.isCancelled, supports(url), let info = localItem(url, directory: false) else { return nil }
            let key = "\(info.st_dev):\(info.st_ino):\(info.st_mtimespec.tv_sec):\(info.st_mtimespec.tv_nsec):\(info.st_size)" as NSString
            if let cached = cache.object(forKey: key) { return cached }
            guard let image = try? render(url, bytes: info.st_size, maxPixels: 224, preview: true).image else { return nil }
            cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
            return image
        }

        func load(_ url: URL, maxPixels: Int) throws -> ViewerFrame {
            try Task.checkCancellation()
            guard supports(url), let info = localItem(url, directory: false) else {
                throw CaptureError(L10n.tr("图片不可用，请确认文件已下载到本机。", "This image is unavailable. Check that it is downloaded."))
            }
            return try render(url, bytes: info.st_size, maxPixels: maxPixels, preview: false)
        }

        private func render(_ url: URL, bytes: Int64, maxPixels: Int, preview: Bool) throws -> ViewerFrame {
            guard bytes <= 512 * 1024 * 1024 else {
                throw CaptureError(L10n.tr("图片文件超过 512 MB 预览上限。", "This image exceeds the 512 MB preview limit."))
            }
            let options = [kCGImageSourceShouldCache: false] as CFDictionary
            guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
                  let identifier = CGImageSourceGetType(source) as String?,
                  let type = imageTypes.first(where: { $0.identifier == identifier }) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let index = CGImageSourceGetPrimaryImageIndex(source)
            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, options) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int,
                  width > 0, height > 0 else { throw CocoaError(.fileReadCorruptFile) }
            let longest = max(width, height)
            guard longest <= 131_072, width * height <= 300_000_000 else {
                throw CaptureError(L10n.tr("图片尺寸过大，无法安全预览。", "Image dimensions are too large to preview safely."))
            }
            let scale = min(1, sqrt(24_000_000 / Double(width * height)))
            let target = min(8192, max(1, maxPixels), Int(Double(longest) * scale))
            try Task.checkCancellation()
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: target,
                kCGImageSourceShouldCacheImmediately: true
            ] as CFDictionary) else { throw CocoaError(.fileReadCorruptFile) }
            try Task.checkCancellation()
            let rotated = (5...8).contains(properties[kCGImagePropertyOrientation] as? Int ?? 1)
            let gif = !preview && type == .gif ? animation(url, source: source, bytes: bytes, pixels: width * height) : nil
            return ViewerFrame(image: image, width: rotated ? height : width, height: rotated ? width : height,
                               bytes: bytes, details: preview ? [] : details(type, properties), animated: gif)
        }

        private func details(_ type: UTType, _ properties: [CFString: Any]) -> [String] {
            let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
            let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
            let items: [String?] = [
                type.preferredFilenameExtension?.uppercased(),
                properties[kCGImagePropertyProfileName] as? String ?? properties[kCGImagePropertyColorModel] as? String,
                tiff?[kCGImagePropertyTIFFModel] as? String,
                exif?[kCGImagePropertyExifDateTimeOriginal] as? String ?? tiff?[kCGImagePropertyTIFFDateTime] as? String
            ]
            return items.compactMap { value in
                guard let text = value?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
                return String(text.prefix(100))
            }
        }

        // AppKit plays GIFs at their native resolution. Cap the decoded cost
        // separately from the compressed bytes and fall back to the first frame.
        private func animation(_ url: URL, source: CGImageSource, bytes: Int64, pixels: Int) -> Data? {
            guard bytes <= 12 * 1024 * 1024 else { return nil }
            let count = CGImageSourceGetCount(source)
            guard (2...180).contains(count), pixels * count <= 16_000_000,
                  let file = try? FileHandle(forReadingFrom: url) else { return nil }
            defer { try? file.close() }
            guard let data = try? file.read(upToCount: Int(bytes)), data.count == bytes else { return nil }
            return data
        }
    }
}
