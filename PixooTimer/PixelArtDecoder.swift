//
//  PixelArtDecoder.swift
//  PixooTimer
//

import Foundation
import CoreGraphics
import ImageIO

/// An animation (or a still, as one frame) ready to send to the Pixoo.
nonisolated struct PixelArt: Sendable {
    /// 64x64 RGB, three bytes a pixel.
    let frames: [Data]
    let frameMilliseconds: Int
}

nonisolated enum PixelArtDecoder {
    enum DecodeError: Error {
        case unreadable
    }

    static let side = 64
    /// The panel takes about a quarter second per frame to upload, so this is
    /// also what keeps a change of artwork to around ten seconds.
    static let maxFrames = 40

    @concurrent
    static func decode(_ data: Data) async throws -> PixelArt {
        if DivoomDecoder.canDecode(data) {
            let animation = try DivoomDecoder.decode(data)
            let timeline = timeline(
                durations: animation.frames.map { _ in animation.frameMilliseconds }
            )
            return PixelArt(
                frames: timeline.frameIndexes.map { animation.frames[$0] },
                frameMilliseconds: timeline.step
            )
        }

        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw DecodeError.unreadable
        }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else { throw DecodeError.unreadable }

        let timeline = timeline(durations: (0..<count).map { duration(of: $0, in: source) })

        var rendered: [Int: Data] = [:]
        let frames = try timeline.frameIndexes.map { index in
            if let frame = rendered[index] { return frame }
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil),
                  let frame = render(image)
            else { throw DecodeError.unreadable }
            rendered[index] = frame
            return frame
        }
        return PixelArt(frames: frames, frameMilliseconds: timeline.step)
    }

    // MARK: - Timing

    /// The Pixoo plays every frame for the same time, but artists often hold one
    /// frame longer than the rest. This lays the animation out in equal steps,
    /// repeating held frames, and thins it out when that takes too many.
    static func timeline(durations: [Int]) -> (frameIndexes: [Int], step: Int) {
        let total = durations.reduce(0, +)
        let shortest = durations.min() ?? 0
        let longest = durations.max() ?? 0

        if durations.count <= maxFrames, longest - shortest <= 10 {
            return (Array(durations.indices), max(total / max(durations.count, 1), 10))
        }

        let evenStep = durations.reduce(0, greatestCommonDivisor)
        let count = min(total / evenStep, maxFrames)
        let step = Double(total) / Double(count)

        var indexes: [Int] = []
        var frame = 0
        var frameEnd = durations[0]
        for slot in 0..<count {
            let time = (Double(slot) + 0.5) * step
            while time >= Double(frameEnd), frame < durations.count - 1 {
                frame += 1
                frameEnd += durations[frame]
            }
            indexes.append(frame)
        }
        return (indexes, Int(step.rounded()))
    }

    private static func greatestCommonDivisor(_ a: Int, _ b: Int) -> Int {
        b == 0 ? a : greatestCommonDivisor(b, a % b)
    }

    private static func duration(of index: Int, in source: CGImageSource) -> Int {
        let fallback = 100
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        else { return fallback }

        let formats: [(dictionary: CFString, delay: CFString)] = [
            (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime),
            (kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime),
            (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime)
        ]
        for format in formats {
            if let details = properties[format.dictionary] as? [CFString: Any],
               let seconds = details[format.delay] as? Double, seconds > 0 {
                return max(Int((seconds * 1000).rounded()), 10)
            }
        }
        return fallback
    }

    // MARK: - Drawing

    /// Fits the image on a black 64x64 square. Small art grows by whole numbers
    /// to keep its pixels crisp; large art is smoothed down.
    private static func render(_ image: CGImage) -> Data? {
        let longest = max(image.width, image.height)
        let scale = longest <= side ? Double(side / longest) : Double(side) / Double(longest)
        let width = (Double(image.width) * scale).rounded()
        let height = (Double(image.height) * scale).rounded()

        guard let context = CGContext(
            data: nil, width: side, height: side,
            bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }

        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        context.interpolationQuality = longest <= side ? .none : .high
        context.draw(image, in: CGRect(
            x: ((Double(side) - width) / 2).rounded(.down),
            y: ((Double(side) - height) / 2).rounded(.down),
            width: width,
            height: height
        ))

        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        var rgb = Data(capacity: side * side * 3)
        for pixel in 0..<(side * side) {
            rgb.append(pixels + pixel * 4, count: 3)
        }
        return rgb
    }
}
