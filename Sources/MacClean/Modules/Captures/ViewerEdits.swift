import Darwin
import Foundation
import ImageIO
import MacCleanKit
import UniformTypeIdentifiers

enum ViewerEdits {
    static func transform(_ image: CGImage, turns: Int, mirrored: Bool) async throws -> CGImage {
        try Task.checkCancellation()
        let rotation = (turns % 4 + 4) % 4
        guard rotation != 0 || mirrored else { return image }
        let swap = !rotation.isMultiple(of: 2)
        return try render(image, width: swap ? image.height : image.width,
                          height: swap ? image.width : image.height, turns: rotation, mirrored: mirrored)
    }

    static func resize(_ image: CGImage, width: Int, height: Int) async throws -> CGImage {
        try Task.checkCancellation()
        guard width != image.width || height != image.height else { return image }
        return try render(image, width: width, height: height, turns: 0, mirrored: false)
    }

    private static func validate(width: Int, height: Int) throws {
        guard (1...32_768).contains(width), (1...32_768).contains(height), width * height <= 32_000_000 else {
            throw CaptureError(L10n.tr("宽高须在 1 至 32,768 像素之间，总像素不超过 3200 万。",
                                       "Use 1–32,768 pixels per side and up to 32 megapixels in total."))
        }
    }

    private static func render(_ image: CGImage, width: Int, height: Int, turns: Int, mirrored: Bool) throws -> CGImage {
        try validate(width: width, height: height)
        let space = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB)
        guard let space,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw CocoaError(.fileReadTooLarge) }

        // Same axes and operation order as ViewerSurface. Mirror in screen
        // coordinates, including after a 90° turn, and keep odd sizes centered.
        let size = turns.isMultiple(of: 2) ? CGSize(width: width, height: height) : CGSize(width: height, height: width)
        context.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
        if mirrored { context.scaleBy(x: -1, y: 1) }
        context.rotate(by: -CGFloat(turns) * .pi / 2)
        context.interpolationQuality = size.width == CGFloat(image.width) && size.height == CGFloat(image.height) ? .none : .high
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height))
        try Task.checkCancellation()
        guard let result = context.makeImage() else { throw CocoaError(.fileReadTooLarge) }
        return result
    }

    // Only the caller's explicitly selected destination is ever published.
    // Stream the encoder into its directory so a failed or cancelled export
    // cannot truncate an existing image, even on a different volume.
    static func save(_ image: CGImage, to url: URL) async throws {
        try Task.checkCancellation()
        try validate(width: image.width, height: image.height)
        guard url.isFileURL, !url.hasDirectoryPath else { throw CocoaError(.fileWriteInvalidFileName) }
        let type: UTType
        switch url.pathExtension.lowercased() {
        case "png": type = .png
        case "jpg", "jpeg": type = .jpeg
        case "tif", "tiff": type = .tiff
        case "heic": type = .heic
        default:
            throw CaptureError(L10n.tr("请选择 PNG、JPEG、TIFF 或 HEIC 格式。", "Choose PNG, JPEG, TIFF or HEIC."))
        }

        var previous = stat()
        let replacing = lstat(url.path, &previous) == 0
        guard replacing ? (previous.st_mode & S_IFMT) == S_IFREG : errno == ENOENT else {
            throw CocoaError(.fileWriteNoPermission)
        }
        let temp = url.deletingLastPathComponent().appendingPathComponent(".viewer-\(UUID().uuidString).\(url.pathExtension)")
        // Reserve the path before handing it to ImageIO. An existing private
        // file must not become readable by other users after replacement.
        let mode: mode_t = replacing ? previous.st_mode & 0o666 : 0o666
        let descriptor = open(temp.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, mode)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        close(descriptor)
        defer { unlink(temp.path) }
        guard let consumer = CGDataConsumer(url: temp as CFURL),
              let output = CGImageDestinationCreateWithDataConsumer(consumer, type.identifier as CFString, 1, nil) else {
            throw CaptureError(L10n.tr("无法创建图片，请检查保存位置和格式。", "Check the save location and format."))
        }
        var options: [CFString: Any] = [:]
        if type == .jpeg || type == .heic { options[kCGImageDestinationLossyCompressionQuality] = 0.94 }
        if type == .jpeg { options[kCGImageDestinationBackgroundColor] = CGColor(gray: 1, alpha: 1) }
        CGImageDestinationAddImage(output, image, options as CFDictionary)
        guard CGImageDestinationFinalize(output) else {
            throw CaptureError(L10n.tr("图片编码失败，请检查剩余空间或换一种格式。", "Check free space or try a different image format."))
        }
        try Task.checkCancellation()
        if replacing {
            var current = stat()
            guard lstat(url.path, &current) == 0, previous.st_dev == current.st_dev, previous.st_ino == current.st_ino,
                  previous.st_ctimespec.tv_sec == current.st_ctimespec.tv_sec,
                  previous.st_ctimespec.tv_nsec == current.st_ctimespec.tv_nsec else {
                throw CaptureError(L10n.tr("保存期间目标文件已变化，请重新选择。", "The destination changed. Choose it again."))
            }
        }
        // RENAME_EXCL also protects a new file that appeared while encoding.
        if renamex_np(temp.path, url.path, replacing ? 0 : UInt32(RENAME_EXCL)) != 0 {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
