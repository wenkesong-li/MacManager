import CoreGraphics
import Foundation
import Vision

enum TextEngine: Hashable, Sendable {
    case quick, system
}

struct Transcript: Sendable {
    var text: String
    let engine: TextEngine
    let milliseconds: Int
}

/// Keep a single pair of models and scratch buffers off the main thread.
/// The app never passes images or recognized text to an external process.
actor CaptureOCR {
    static let shared = CaptureOCR()
    private var models: AnyObject?
    private var unavailable = false

    func prepare() {
        guard #available(macOS 15, *), models == nil, !unavailable else { return }
        guard let folder = Bundle.main.resourceURL?.appendingPathComponent("PaddleOCR") else { return }
        do {
            models = try PaddleText(folder: folder)
        } catch {
            unavailable = true
        }
    }

    func recognize(_ image: CGImage, using engine: TextEngine) async throws -> Transcript {
        try Task.checkCancellation()
        let start = ProcessInfo.processInfo.systemUptime
        func result(_ text: String, _ actual: TextEngine) -> Transcript {
            Transcript(text: text, engine: actual,
                       milliseconds: Int((ProcessInfo.processInfo.systemUptime - start) * 1000))
        }

        if engine == .quick, #available(macOS 15, *) {
            prepare()
            if let model = models as? PaddleText {
                do {
                    let text = try autoreleasepool { try model.recognize(image) }
                    try Task.checkCancellation()
                    return result(text, .quick)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    // Rotated, crowded, empty or uncertain results go to Vision.
                }
            }
        }
        try Task.checkCancellation()
        let job = VisionJob()
        return try await withTaskCancellationHandler {
            let text = try job.recognize(image)
            try Task.checkCancellation()
            return result(text, .system)
        } onCancel: {
            job.cancel()
        }
    }
}

// Only cancel() crosses isolation. Configuration, perform and results stay
// with the recognizing task, and a request is never reused across images.
private final class VisionJob: @unchecked Sendable {
    private let request = VNRecognizeTextRequest()
    func cancel() { request.cancel() }

    func recognize(_ image: CGImage) throws -> String {
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true
        let supported = try request.supportedRecognitionLanguages()
        let preferred = ["zh-Hans", "zh-Hant", "en-US"].filter(supported.contains)
        if !preferred.isEmpty { request.recognitionLanguages = preferred }
        try Task.checkCancellation()
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
