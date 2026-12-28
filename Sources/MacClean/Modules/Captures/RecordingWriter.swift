import Foundation
import CoreImage
import ImageIO
import MacCleanKit
@preconcurrency import AVFoundation
@preconcurrency import ScreenCaptureKit

/// All encoder state and both kinds of sample buffer are confined to queue.
final class RecordingWriter: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "MacManager.capture.writer", qos: .userInitiated)
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let audio: AVAssetWriterInput?
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let size: CGSize
    private let crop: CGRect?
    private let stopped: @Sendable (String) -> Void
    private lazy var context = CIContext(options: [.cacheIntermediates: false])
    private var first: CMTime?
    private var pauseAt: CMTime?
    private var stopAt: CMTime?
    private var skipped = CMTime.zero
    private var lastVideo = CMTime.invalid
    private var lastAudio = CMTime.invalid
    private var lastFrame: CVPixelBuffer?
    private var closing = false
    private var reportedFailure = false

    init(url: URL, size: CGSize, crop: CGRect?, fps: Int, channels: Int,
         stopped: @escaping @Sendable (String) -> Void) throws {
        self.size = size
        self.crop = crop
        self.stopped = stopped
        let file = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer = file
        let rate = min(45_000_000, max(1_200_000, Int(size.width * size.height) * fps / 6))
        let picture = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: rate,
                AVVideoExpectedSourceFrameRateKey: fps, AVVideoMaxKeyFrameIntervalKey: fps * 2, AVVideoAllowFrameReorderingKey: false]
        ])
        video = picture
        picture.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: picture, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
        ])
        guard file.canAdd(picture) else {
            throw CaptureError(L10n.tr("当前尺寸无法编码，请缩小录制区域。", "Unsupported size. Choose a smaller area."))
        }
        file.add(picture)
        if channels > 0 {
            let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: channels,
                AVEncoderBitRateKey: channels == 1 ? 96_000 : 160_000
            ])
            sound.expectsMediaDataInRealTime = true
            guard file.canAdd(sound) else {
                throw CaptureError(L10n.tr("音频编码不可用，请重试或选择静音。", "Audio unavailable. Retry or use Mute."))
            }
            file.add(sound)
            audio = sound
        } else { audio = nil }
        super.init()
        guard file.startWriting() else { throw file.error ?? CaptureError(L10n.tr("无法创建录屏文件。", "Cannot create recording.")) }
    }

    private var now: CMTime { CMClockGetTime(CMClockGetHostTimeClock()) }

    func setPaused(_ paused: Bool) {
        let timestamp = now
        queue.async { [self] in
            if paused && pauseAt == nil { pauseAt = timestamp }
            else if !paused, let start = pauseAt {
                if first != nil { skipped = skipped + (timestamp - start) }
                pauseAt = nil
            }
        }
    }

    // Stop the recording clock at the button press, before ScreenCaptureKit
    // drains its buffers and tears down the stream.
    func markStopped() {
        let timestamp = now
        queue.async { [self] in stopAt = pauseAt ?? timestamp }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        queue.async { [self] in
            if !closing { stopped(error.localizedDescription) }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard !closing, pauseAt == nil, sample.isValid, !reportedFailure else { return }
        if writer.status == .failed { fail(); return }
        let pts = sample.presentationTimeStamp
        guard pts.isNumeric, stopAt.map({ pts <= $0 }) ?? true else { return }
        if type == .screen {
            guard let buffer = sample.imageBuffer,
                  let data = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  let raw = data.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete else { return }
            if first == nil {
                first = pts
                writer.startSession(atSourceTime: .zero)
            }
            guard let first, video.isReadyForMoreMediaData else { return }
            let time = pts - first - skipped
            guard time >= .zero, !lastVideo.isValid || time > lastVideo else { return }
            guard let frame = convert(buffer) else { fail(); return }
            guard adaptor.append(frame, withPresentationTime: time) else { fail(); return }
            lastVideo = time
            lastFrame = frame
        } else if let first, let audio, audio.isReadyForMoreMediaData {
            let time = pts - first - skipped
            guard time >= .zero, !lastAudio.isValid || time > lastAudio else { return }
            var stamp = CMSampleTimingInfo()
            guard CMSampleBufferGetSampleTimingInfo(sample, at: 0, timingInfoOut: &stamp) == noErr else { return }
            stamp.presentationTimeStamp = time
            stamp.decodeTimeStamp = .invalid
            var adjusted: CMSampleBuffer?
            guard CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault, sampleBuffer: sample,
                sampleTimingEntryCount: 1, sampleTimingArray: &stamp, sampleBufferOut: &adjusted) == noErr,
                  let adjusted, audio.append(adjusted) else { fail(); return }
            lastAudio = time
        }
    }

    private func fail() {
        guard !reportedFailure else { return }
        reportedFailure = true
        stopped(writer.error?.localizedDescription ?? L10n.tr("编码中断。", "Encoding interrupted."))
    }

    // A desktop-independent window stream ignores SCStreamConfiguration.sourceRect.
    // Crop its BGRA buffer before encoding so pixels outside the box are never written.
    private func convert(_ source: CVPixelBuffer) -> CVPixelBuffer? {
        let width = CGFloat(CVPixelBufferGetWidth(source)), height = CGFloat(CVPixelBufferGetHeight(source))
        if crop == nil && width == size.width && height == size.height { return source }
        guard let pool = adaptor.pixelBufferPool else { return nil }
        var destination: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &destination) == kCVReturnSuccess, let destination else { return nil }
        let part = crop ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        let rect = CGRect(x: part.minX*width, y: (1-part.maxY)*height, width: part.width*width, height: part.height*height)
        let picture = CIImage(cvPixelBuffer: source).cropped(to: rect)
            .transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
            .transformed(by: CGAffineTransform(scaleX: size.width/rect.width, y: size.height/rect.height))
        context.render(picture, to: destination)
        return destination
    }

    func discard() {
        queue.async { [self] in
            closing = true
            lastFrame = nil
            if writer.status == .writing { writer.cancelWriting() }
        }
    }

    func finish() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async { [self] in
                closing = true
                guard let first, let lastFrame, writer.status == .writing else {
                    if writer.status == .writing { writer.cancelWriting() }
                    continuation.resume(throwing: writer.error ?? CaptureError(L10n.tr("未收到有效画面。", "No video frames received.")))
                    return
                }
                // Static desktops stop producing frames. Hold the final frame through stop.
                let end = max(lastVideo + CMTime(value: 1, timescale: 60), (stopAt ?? pauseAt ?? now) - first - skipped)
                if video.isReadyForMoreMediaData && end > lastVideo + CMTime(value: 1, timescale: 20) {
                    _ = adaptor.append(lastFrame, withPresentationTime: end - CMTime(value: 1, timescale: 60))
                }
                self.lastFrame = nil
                writer.endSession(atSourceTime: end)
                video.markAsFinished()
                audio?.markAsFinished()
                writer.finishWriting { [self] in
                    if writer.status == .completed { continuation.resume() }
                    else { continuation.resume(throwing: writer.error ?? CaptureError(L10n.tr("录屏保存失败。", "Could not save recording."))) }
                }
            }
        }
    }
}

enum AnimatedRecording {
    static let limit = 60

    // GIF delays are integral hundredths of a second. Round absolute timestamps,
    // not each interval, so a 30 fps source doesn't gain or lose time per frame.
    private struct Frame {
        let sample: Int
        let start: Int
    }

    private static func frames(in asset: AVAsset, track: AVAssetTrack, end: Int) throws -> [Frame] {
        // ImageIO needs the final frame count up front. Inspect only compressed
        // samples on this pass. RecordingWriter disables frame reordering.
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw CocoaError(.fileReadCorruptFile) }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
        var frames: [Frame] = []
        var index = 0
        while let sample = output.copyNextSampleBuffer() {
            // AVAssetReader emits timing-only markers around edit lists.
            // They have no corresponding pixel buffer on the decoded pass.
            guard sample.numSamples > 0 else { continue }
            defer { index += 1 }
            let seconds = sample.presentationTimeStamp.seconds
            guard seconds.isFinite, seconds >= 0, seconds < Double(limit) else { continue }
            let start = frames.isEmpty ? 0 : Int((seconds * 100).rounded())
            // Many viewers treat a delay of 0 or 1 as 100 ms. Merge a short
            // interval into the preceding frame, including any short tail.
            guard start + 2 <= end, start >= (frames.last?.start ?? -2) + 2 else { continue }
            frames.append(Frame(sample: index, start: start))
        }
        guard reader.status == .completed, !frames.isEmpty else {
            throw reader.error ?? CocoaError(.fileReadCorruptFile)
        }
        return frames
    }

    static func convert(_ movie: URL, to url: URL) async throws {
        let asset = AVURLAsset(url: movie)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0, let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let end = max(2, Int((min(duration, Double(limit)) * 100).rounded()))
        let timeline = try frames(in: asset, track: track, end: end)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw CocoaError(.fileReadCorruptFile) }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadCorruptFile) }
        defer { if reader.status == .reading { reader.cancelReading() } }
        guard let sink = CGImageDestinationCreateWithURL(url as CFURL, "com.compuserve.gif" as CFString, timeline.count, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationSetProperties(sink, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let context = CIContext(options: [.cacheIntermediates: false])
        var sampleIndex = 0
        for (index, frame) in timeline.enumerated() {
            try Task.checkCancellation()
            let next = index + 1 < timeline.count ? timeline[index + 1].start : end
            let delay = Double(next - frame.start) / 100
            try autoreleasepool {
                while sampleIndex < frame.sample {
                    guard output.copyNextSampleBuffer() != nil else { throw CocoaError(.fileReadCorruptFile) }
                    sampleIndex += 1
                }
                guard let buffer = output.copyNextSampleBuffer()?.imageBuffer else {
                    throw reader.error ?? CocoaError(.fileReadCorruptFile)
                }
                sampleIndex += 1
                let source = CIImage(cvPixelBuffer: buffer)
                guard let image = context.createCGImage(source, from: source.extent) else { throw CocoaError(.fileReadCorruptFile) }
                CGImageDestinationAddImage(sink, image, [kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFDelayTime: delay, kCGImagePropertyGIFUnclampedDelayTime: delay
                ]] as CFDictionary)
            }
        }
        guard CGImageDestinationFinalize(sink) else { throw CocoaError(.fileWriteUnknown) }
    }
}
