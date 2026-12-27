import Foundation
import ImageIO
import MacCleanKit

struct CaptureFile: Identifiable, Hashable, Sendable {
    let url: URL
    let date: Date
    let bytes: UInt64
    let isScreenshot: Bool
    private let inode: UInt64

    var id: URL { url }
    var name: String { url.lastPathComponent }

    private static let formats: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "webp"]
    private static let prefixes = ["截屏", "屏幕截图", "截图", "螢幕截圖", "螢幕快照", "截圖",
                                   "screenshot", "screen shot", "screen capture", "cleanshot", "shottr"]

    init?(_ url: URL) {
        guard Self.formats.contains(url.pathExtension.lowercased()),
              let info = try? FileManager.default.attributesOfItem(atPath: url.path),
              info[.type] as? FileAttributeType == .typeRegular,
              let inode = (info[.systemFileNumber] as? NSNumber)?.uint64Value,
              let bytes = (info[.size] as? NSNumber)?.uint64Value, bytes > 0,
              let date = info[.modificationDate] as? Date else { return nil }
        self.url = url
        self.inode = inode
        self.bytes = bytes
        self.date = date
        let name = url.lastPathComponent.lowercased()
        isScreenshot = Self.prefixes.contains(where: name.hasPrefix)
            || getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, XATTR_NOFOLLOW) > 0
    }

    // A file selected in the grid can have been replaced in Finder before an action.
    var unchanged: Bool {
        url.resolvingSymlinksInPath().path == url.path && CaptureFile(url) == self
    }
}

enum CaptureMode {
    case region, window, screen

    var arguments: [String] {
        switch self {
        case .region: ["-i", "-s"]
        case .window: ["-i", "-w", "-o"]
        case .screen: ["-m"]
        }
    }
}

struct CaptureError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

actor CaptureLibrary {
    static let shared = CaptureLibrary()

    func images(in directory: URL) throws -> [CaptureFile] {
        try Task.checkCancellation()
        let urls = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        var files = [CaptureFile]()
        for url in urls {
            try Task.checkCancellation()
            if let file = CaptureFile(url) { files.append(file) }
        }
        return files.sorted { $0.date == $1.date ? $0.name < $1.name : $0.date > $1.date }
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

    func copyData(_ file: CaptureFile) throws -> Data {
        guard file.bytes <= 128 * 1024 * 1024, file.unchanged else {
            throw CaptureError(L10n.tr("图片超过 128 MB 或文件已变化。", "Image exceeds 128 MB or the file changed."))
        }
        return try Data(contentsOf: file.url)
    }

    func trash(_ files: [CaptureFile], from directory: URL) -> Int {
        var count = 0
        for file in files {
            guard directory.path == file.url.deletingLastPathComponent().path, file.unchanged else { continue }
            do {
                try FileManager.default.trashItem(at: file.url, resultingItemURL: nil)
                count += 1
            } catch { continue }
        }
        return count
    }

    private func run(_ mode: CaptureMode, output: [String]) async throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x"] + mode.arguments + output
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { task in continuation.resume(returning: task.terminationStatus) }
            do { try process.run() }
            catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }

    // Let macOS write directly to the pasteboard, without a temporary file.
    func captureToClipboard(_ mode: CaptureMode) async throws -> Bool {
        try await run(mode, output: ["-c"]) == 0
    }

    /// Give screencapture a private, non-existing target, then publish a complete
    /// image under a readable, collision-free name. Escape creates no file.
    func capture(_ mode: CaptureMode, in directory: URL) async throws -> CaptureFile? {
        let fm = FileManager.default
        guard fm.isWritableFile(atPath: directory.path) else {
            throw CaptureError(L10n.tr("无法写入截图目录，请重新选择保存位置。", "Choose a writable screenshot folder."))
        }
        let temp = directory.appendingPathComponent(".capture-\(UUID().uuidString).png")
        defer { try? fm.removeItem(at: temp) }
        let status = try await run(mode, output: ["-t", "png", temp.path])
        guard status == 0, CaptureFile(temp) != nil else {
            if mode != .screen, !fm.fileExists(atPath: temp.path) { return nil }
            throw CaptureError(L10n.tr("截图失败，请检查屏幕录制权限和保存位置。", "Capture failed. Check screen recording permission and the destination."))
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
        return CaptureFile(target)
    }
}
