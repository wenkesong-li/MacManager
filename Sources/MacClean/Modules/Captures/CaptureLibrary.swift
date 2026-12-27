import Foundation
import QuickLookThumbnailing
import ImageIO
import MacCleanKit
import Vision

struct CaptureSource: Equatable, Sendable {
    let directory: URL
    let recordings: Bool
}

struct CaptureFile: Identifiable, Hashable, Sendable {
    let url: URL
    let date: Date
    let bytes: UInt64
    let isCapture: Bool
    let recording: Bool
    private let device: UInt64
    private let inode: UInt64

    var id: URL { url }
    var name: String { url.lastPathComponent }

    private static let formats: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "webp"]
    private static let videoFormats: Set<String> = ["mp4", "gif", "mov", "m4v"]
    private static let recordingPrefixes = ["mac manager ", "录屏", "屏幕录制", "螢幕錄影", "螢幕錄製", "screen recording"]
    private static let prefixes = ["截屏", "屏幕截图", "截图", "螢幕截圖", "螢幕快照", "截圖",
                                   "screenshot", "screen shot", "screen capture", "cleanshot", "shottr", "annotated screenshot"]

    init?(_ url: URL, recording: Bool = false) {
        guard (recording ? Self.videoFormats : Self.formats).contains(url.pathExtension.lowercased()),
              let info = try? FileManager.default.attributesOfItem(atPath: url.path),
              info[.type] as? FileAttributeType == .typeRegular,
              let device = (info[.systemNumber] as? NSNumber)?.uint64Value,
              let inode = (info[.systemFileNumber] as? NSNumber)?.uint64Value,
              let bytes = (info[.size] as? NSNumber)?.uint64Value, bytes > 0,
              let date = info[.modificationDate] as? Date else { return nil }
        self.url = url
        self.recording = recording
        self.device = device
        self.inode = inode
        self.bytes = bytes
        self.date = date
        let name = url.lastPathComponent.lowercased()
        let prefixes = recording ? Self.recordingPrefixes : Self.prefixes
        isCapture = prefixes.contains(where: name.hasPrefix)
            || getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, XATTR_NOFOLLOW) > 0
    }

    // A file selected in the grid can have been replaced in Finder before an action.
    var unchanged: Bool {
        url.resolvingSymlinksInPath().path == url.path && CaptureFile(url, recording: recording) == self
    }
}

enum CaptureMode {
    case region, window, screen
}

struct CaptureError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

actor CaptureLibrary {
    static let shared = CaptureLibrary()

    func items(in source: CaptureSource) throws -> [CaptureFile] {
        try Task.checkCancellation()
        let urls = try FileManager.default.contentsOfDirectory(
            at: source.directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        var files = [CaptureFile]()
        for url in urls {
            try Task.checkCancellation()
            // Enumeration may expand a system alias (/tmp → /private/tmp).
            // Keep the already-resolved directory's spelling for both the scan
            // and subsequent identity checks. Never resolve a child symlink.
            let child = source.directory.appendingPathComponent(url.lastPathComponent, isDirectory: false)
            if let file = CaptureFile(child, recording: source.recordings) { files.append(file) }
        }
        return files.sorted { $0.date == $1.date ? $0.name < $1.name : $0.date > $1.date }
    }

    // Quick Look handles movies and animated GIFs without loading entire files into memory.
    func recordingPoster(_ file: CaptureFile, pixels: Int) async -> CGImage? {
        guard !Task.isCancelled, file.recording, file.unchanged else { return nil }
        let request = QLThumbnailGenerator.Request(fileAt: file.url, size: CGSize(width: pixels, height: pixels),
                                                   scale: 1, representationTypes: .thumbnail)
        let poster = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
        guard !Task.isCancelled else { return nil }
        return poster?.cgImage
    }

    // Thumbnail decoding is serialized away from the main actor. Large source
    // images are subsampled before being passed into the scrolling grid.
    func thumbnail(_ file: CaptureFile, pixels: Int) -> CGImage? {
        guard !Task.isCancelled, file.unchanged,
              let source = CGImageSourceCreateWithURL(file.url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
    }

    // Edits always use the full oriented raster. Never replace a large original
    // with a grid thumbnail or try to allocate an unbounded decoded bitmap.
    func fullImage(_ file: CaptureFile) throws -> CGImage {
        guard file.unchanged, file.bytes <= 128 * 1024 * 1024,
              let source = CGImageSourceCreateWithURL(file.url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
              let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
              width > 0, height > 0, width <= 32_000_000 / height,
              let image = thumbnail(file, pixels: max(width, height)) else {
            throw CaptureError(L10n.tr("图片已变化、无法读取或超过 3200 万像素 / 128 MB。", "Image changed, unreadable, or larger than 32 MP / 128 MB."))
        }
        return image
    }

    func copyData(_ file: CaptureFile) throws -> Data {
        guard file.bytes <= 128 * 1024 * 1024, file.unchanged else {
            throw CaptureError(L10n.tr("图片超过 128 MB 或文件已变化。", "Image exceeds 128 MB or the file changed."))
        }
        return try Data(contentsOf: file.url)
    }

    // Keep Vision work off both the UI and the gallery's serial actor.
    nonisolated func recognize(_ image: CGImage) async throws -> String {
        try Task.checkCancellation()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true
        let supported = try request.supportedRecognitionLanguages()
        let preferred = ["zh-Hans", "zh-Hant", "en-US"].filter(supported.contains)
        if !preferred.isEmpty { request.recognitionLanguages = preferred }
        try VNImageRequestHandler(cgImage: image).perform([request])
        try Task.checkCancellation()
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func trash(_ files: [CaptureFile], from source: CaptureSource) -> Int {
        var count = 0
        for file in files {
            guard file.recording == source.recordings, source.directory.path == file.url.deletingLastPathComponent().path,
                  !file.name.hasPrefix("."), file.unchanged else { continue }
            do {
                try FileManager.default.trashItem(at: file.url, resultingItemURL: nil)
                count += 1
            } catch { continue }
        }
        return count
    }

    func export(_ image: CGImage, to target: URL) throws {
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
            throw CaptureError(L10n.tr("无法创建 PNG 文件。", "Could not create a PNG file."))
        }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else {
            throw CaptureError(L10n.tr("无法导出图片。", "Could not export the image."))
        }
        try (data as Data).write(to: target, options: .atomic)
    }

    // Encode off the main actor and publish the finished PNG by moving it
    // within the same directory. Clipboard-only captures never enter here.
    func save(_ image: CGImage, in directory: URL) throws -> CaptureFile {
        let fm = FileManager.default
        guard fm.isWritableFile(atPath: directory.path) else {
            throw CaptureError(L10n.tr("无法写入截图目录，请重新选择保存位置。", "Choose a writable screenshot folder."))
        }
        let temp = directory.appendingPathComponent(".capture-\(UUID().uuidString).png")
        defer { try? fm.removeItem(at: temp) }
        guard let output = CGImageDestinationCreateWithURL(temp as CFURL, "public.png" as CFString, 1, nil) else {
            throw CaptureError(L10n.tr("无法创建截图文件，请检查保存位置。", "Unable to create the screenshot file. Check the destination."))
        }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else {
            throw CaptureError(L10n.tr("写入截图失败，请检查剩余空间和保存位置。", "Could not save the screenshot. Check free space and the destination."))
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let base = L10n.tr("截屏", "Screenshot") + " " + formatter.string(from: Date())
        var target = directory.appendingPathComponent(base + ".png")
        var index = 1
        while fm.fileExists(atPath: target.path) {
            index += 1
            target = directory.appendingPathComponent(base + " (\(index)).png")
        }
        try fm.moveItem(at: temp, to: target)
        guard let file = CaptureFile(target) else {
            throw CaptureError(L10n.tr("无法读取刚保存的截图。", "Could not read the saved screenshot."))
        }
        return file
    }
}
