//
//  ArtLook.swift
//  PixooTimer
//

import Foundation
import CoreGraphics
import Vision

/// What an artwork looks like, in numbers that can be compared.
nonisolated struct ArtLook: Codable, Equatable, Sendable {
    /// What the Mac's image recognition sees in the middle frame, scaled to length 1.
    let content: [Float]
    /// How much the picture changes from frame to frame.
    let motion: Float

    init(content: [Float], motion: Float) {
        self.content = content
        self.motion = motion
    }

    @concurrent
    static func measure(_ art: PixelArt) async throws -> ArtLook {
        guard let image = enlarged(art.frames[art.frames.count / 2]) else {
            throw PixelArtDecoder.DecodeError.unreadable
        }
        let request = VNGenerateImageFeaturePrintRequest()
        // Fixed, because numbers from different versions can't be compared.
        request.revision = VNGenerateImageFeaturePrintRequestRevision2
        try VNImageRequestHandler(cgImage: image).perform([request])
        guard let print = request.results?.first, print.elementType == .float else {
            throw PixelArtDecoder.DecodeError.unreadable
        }
        let content = print.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        let length = content.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return ArtLook(content: content.map { $0 / max(length, .ulpOfOne) }, motion: motion(in: art))
    }

    /// Average change in a color value between frames, over up to eight of them.
    private static func motion(in art: PixelArt) -> Float {
        let step = max(1, (art.frames.count + 7) / 8)
        let frames = stride(from: 0, to: art.frames.count, by: step).map { [UInt8](art.frames[$0]) }
        guard frames.count > 1 else { return 0 }

        let total = zip(frames, frames.dropFirst()).reduce(0) { total, pair in
            total + zip(pair.0, pair.1).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        }
        return Float(total) / Float(frames[0].count * (frames.count - 1))
    }

    /// Image recognition expects something bigger than 64 pixels.
    private static func enlarged(_ frame: Data) -> CGImage? {
        let side = PixelArtDecoder.side, space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let provider = CGDataProvider(data: frame as CFData),
              let small = CGImage(
                  width: side, height: side,
                  bitsPerComponent: 8, bitsPerPixel: 24, bytesPerRow: side * 3,
                  space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ),
              let context = CGContext(
                  data: nil, width: side * 4, height: side * 4,
                  bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              )
        else { return nil }
        context.interpolationQuality = .none
        context.draw(small, in: CGRect(x: 0, y: 0, width: side * 4, height: side * 4))
        return context.makeImage()
    }

    // MARK: - Storage

    private enum CodingKeys: CodingKey {
        case content, motion
    }

    /// Hundreds of these get saved, and as raw bytes they take a third of the space.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let bytes = try container.decode(Data.self, forKey: .content)
        content = bytes.withUnsafeBytes { raw in
            (0..<(raw.count / 4)).map { raw.loadUnaligned(fromByteOffset: $0 * 4, as: Float.self) }
        }
        motion = try container.decode(Float.self, forKey: .motion)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(content.withUnsafeBytes { Data($0) }, forKey: .content)
        try container.encode(motion, forKey: .motion)
    }
}
