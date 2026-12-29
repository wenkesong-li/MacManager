import CoreML
import CoreGraphics
import Accelerate
import Foundation

/// PP-OCRv5 mobile. The caller serializes access to the models and scratch buffers.
/// Only horizontal screen text goes through this path. Other layouts use Vision.
@available(macOS 15, *)
final class PaddleText {
    enum Failure: Error { case invalidModel, unsupportedLayout }
    private let detector: MLModel
    private let reader: MLModel
    private let symbols: [String]
    private let map: MLMultiArray
    private let scores: MLMultiArray

    init(folder: URL) throws {
        let dictionary = try String(contentsOf: folder.appendingPathComponent("ppocrv5_dict.txt"), encoding: .utf8)
        symbols = [""] + dictionary.split(separator: "\n").map(String.init) + [" "]
        guard symbols.count == 18385 else { throw Failure.invalidModel }
        map = try MLMultiArray(shape: [1, 1, 960, 960], dataType: .float32)
        scores = try MLMultiArray(shape: [1, 40, 18385], dataType: .float32)
        let config = MLModelConfiguration()
        config.computeUnits = .cpuAndNeuralEngine
        detector = try MLModel(contentsOf: folder.appendingPathComponent("pp_ocrv5_det_960.mlmodelc"), configuration: config)
        reader = try MLModel(contentsOf: folder.appendingPathComponent("pp_ocrv5_rec_48x320.mlmodelc"), configuration: config)
    }

    private func predict(_ model: MLModel, input: MLMultiArray, into buffer: MLMultiArray, named key: String) throws {
        let features = try MLDictionaryFeatureProvider(dictionary: ["image": input])
        let prediction = try model.prediction(from: features)
        guard let output = prediction.featureValue(for: key)?.multiArrayValue,
              output.shape == buffer.shape else { throw Failure.invalidModel }
        // ANE outputs may have FP16 storage and padded strides.
        output.transfer(to: buffer)
    }

    private func input(_ image: CGImage, width: Int, height: Int, detection: Bool) throws -> MLMultiArray {
        let w = detection ? 960 : 320, h = detection ? 960 : 48
        let plane = w * h
        let array = try MLMultiArray(shape: [1, 3, NSNumber(value: h), NSNumber(value: w)], dataType: .float32)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: width * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let bytes = ctx.data?.assumingMemoryBound(to: UInt8.self) else { throw Failure.invalidModel }
        defer { withExtendedLifetime(ctx) {} }
        let area = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(area)
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: area)
        let red: (Float, Float) = detection ? (0.485, 0.229) : (0.5, 0.5)
        let green: (Float, Float) = detection ? (0.456, 0.224) : (0.5, 0.5)
        let blue: (Float, Float) = detection ? (0.406, 0.225) : (0.5, 0.5)
        array.withUnsafeMutableBytes { raw, _ in
            let p = raw.bindMemory(to: Float.self)
            memset(raw.baseAddress!, 0, raw.count)
            for y in 0..<height {
                for x in 0..<width {
                    let i = y * w + x, k = (y * width + x) * 4
                    p[i] = (Float(bytes[k]) / 255 - red.0) / red.1
                    p[i+plane] = (Float(bytes[k+1]) / 255 - green.0) / green.1
                    p[i+2*plane] = (Float(bytes[k+2]) / 255 - blue.0) / blue.1
                }
            }
        }
        return array
    }

    /// Connected components on DB's shrunken text masks. Expand in detector
    /// coordinates before mapping to the original, full-resolution pixels.
    private func boxes(_ image: CGImage) throws -> [CGRect] {
        let scale = 960.0 / Double(max(image.width, image.height))
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        let tensor = try input(image, width: width, height: height, detection: true)
        try predict(detector, input: tensor, into: map, named: "probmap")
        let frame = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        var regions: [CGRect] = []
        try map.withUnsafeMutableBytes { raw, _ in
            let p = raw.bindMemory(to: Float.self)
            var queue: [Int] = []
            for y in 0..<height {
                if y.isMultiple(of: 64) { try Task.checkCancellation() }
                for x in 0..<width {
                    let first = y * 960 + x
                    guard p[first] >= 0.30 else { continue }
                    queue.removeAll(keepingCapacity: true)
                    queue.append(first)
                    var score = p[first]
                    p[first] = 0
                    var left = x, right = x, top = y, bottom = y
                    var cursor = 0
                    while cursor < queue.count {
                        let index = queue[cursor]
                        cursor += 1
                        let row = index / 960, col = index % 960
                        left = min(left, col); right = max(right, col)
                        top = min(top, row); bottom = max(bottom, row)
                        for yy in max(0, row-1)...min(height-1, row+1) {
                            for xx in max(0, col-1)...min(width-1, col+1) {
                                let j = yy * 960 + xx
                                if p[j] >= 0.30 {
                                    queue.append(j)
                                    score += p[j]
                                    p[j] = 0
                                }
                            }
                        }
                    }
                    let w = Double(right-left+1), h = Double(bottom-top+1)
                    guard queue.count >= 8, min(w,h) >= 2, score >= 0.55 * Float(queue.count) else { continue }
                    let pad = 0.75 * w * h / (w + h)
                    let rect = CGRect(x: (Double(left)-pad)/scale, y: (Double(top)-pad)/scale,
                                      width: (w+2*pad)/scale, height: (h+2*pad)/scale).integral.intersection(frame)
                    if rect.width >= 3 && rect.height >= 3 { regions.append(rect) }
                    if regions.count > 140 { throw Failure.unsupportedLayout }
                }
            }
        }
        return regions.sorted { $0.midY < $1.midY }
    }

    private func readLine(_ image: CGImage) throws -> (String, Float) {
        let width = min(320, max(1, Int(ceil(48.0 * Double(image.width) / Double(image.height)))))
        let tensor = try input(image, width: width, height: 48, detection: false)
        try predict(reader, input: tensor, into: scores, named: "logits")
        var previous = -1, count = 0
        var text = "", confidence: Float = 0
        scores.withUnsafeBytes { raw in
            let p = raw.bindMemory(to: Float.self).baseAddress!
            for t in 0..<40 {
                let start = p + t * symbols.count
                var score: Float = 0, best: vDSP_Length = 0
                vDSP_maxvi(start, 1, &score, &best, vDSP_Length(symbols.count))
                let index = Int(best)
                if index != 0 && previous != index && index < symbols.count {
                    text += symbols[index]
                    confidence += score
                    count += 1
                }
                previous = index
            }
        }
        return (text.trimmingCharacters(in: .whitespacesAndNewlines), confidence / Float(max(count, 1)))
    }

    // A fixed 320-pixel CTC input cannot represent arbitrarily long lines.
    // Find low-contrast column runs between glyphs instead of clipping text.
    private func segments(_ line: CGImage) throws -> [(CGImage, Bool)] {
        let ratio = Double(line.width) / Double(line.height)
        guard ratio > 8.5 else { return [(line, false)] }
        guard ratio <= 128 else { throw Failure.unsupportedLayout }
        let w = min(line.width, Int(ceil(48 * ratio))), h = min(line.height, 48)
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let p = context.data?.assumingMemoryBound(to: UInt8.self) else { throw Failure.invalidModel }
        defer { withExtendedLifetime(context) {} }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        context.draw(line, in: CGRect(x: 0, y: 0, width: w, height: h))
        let unit = Double(w) / ratio
        var gaps: [(Int, Int)] = []
        var gap = 0
        for x in 0..<w {
            var lo = 255, hi = 0
            for y in 0..<h {
                let v = Int(p[y*w+x])
                hi = max(hi, v); lo = min(lo, v)
                if hi-lo > 50 { break }
            }
            if hi-lo <= 50 { gap += 1 }
            else if gap > 0 {
                gaps.append((x - (gap+1)/2, gap))
                gap = 0
            }
        }
        var result: [(CGImage, Bool)] = []
        var start = 0
        while start < w {
            let remaining = Double(w - start) / unit
            var end = w, space = false
            if remaining > 8.5 {
                let target = remaining / ceil(remaining / 6.6)
                var best = -Double.infinity
                for (x, length) in gaps {
                    let width = Double(x-start) / unit
                    guard width >= 3.2, width <= 7.5, remaining-width >= 2.8 else { continue }
                    let score = min(Double(length)/unit, 0.45) * 9 - abs(width-target)
                    if score > best {
                        best = score
                        end = x
                        space = Double(length)/unit > 0.20
                    }
                }
                guard end < w else { throw Failure.unsupportedLayout }
            }
            let a = start * line.width / w, b = end * line.width / w
            guard let part = line.cropping(to: CGRect(x: a, y: 0, width: b-a, height: line.height)) else {
                throw Failure.unsupportedLayout
            }
            result.append((part, space))
            start = end
        }
        return result
    }

    func recognize(_ image: CGImage) throws -> (text: String, partial: Bool) {
        let rects = try boxes(image)
        guard !rects.isEmpty else { throw Failure.unsupportedLayout }
        var lines: [String] = []
        var row: [(CGFloat, String)] = []
        func flushRow() {
            guard !row.isEmpty else { return }
            lines.append(row.sorted { $0.0 < $1.0 }.map(\.1).joined(separator: "  "))
            row.removeAll(keepingCapacity: true)
        }
        var reference = rects[0]
        // Do not make the user wait for a full second pass just because a
        // decorative icon or one short vertical label cannot be read.
        var partial = false
        var passes = 0
        boxes: for box in rects {
            try Task.checkCancellation()
            guard box.width * 1.4 >= box.height, let part = image.cropping(to: box) else {
                partial = true
                continue
            }
            if box.midY - reference.midY > min(reference.height, box.height) * 0.48 {
                flushRow()
                reference = box
            }
            var text = ""
            let pieces: [(CGImage, Bool)]
            do { pieces = try segments(part) }
            catch Failure.unsupportedLayout { partial = true; continue }
            for (segment, space) in pieces {
                try Task.checkCancellation()
                let (piece, score) = try autoreleasepool { try readLine(segment) }
                passes += 1
                guard passes <= 220 else { throw Failure.unsupportedLayout }
                guard !piece.isEmpty, score > 0.76 else {
                    partial = true
                    continue boxes
                }
                text += piece
                if space, let last = text.last, !"，。！？、：；".contains(last) { text += " " }
            }
            row.append((box.minX, text))
        }
        flushRow()
        let text = lines.joined(separator: "\n")
        guard !text.isEmpty else { throw Failure.unsupportedLayout }
        return (text, partial)
    }
}
