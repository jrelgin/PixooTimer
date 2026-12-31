//
//  TimerStamp.swift
//  PixooTimer
//

import Foundation

/// The timer as it's drawn on top of art: the minutes left in the bottom right
/// corner and, if wanted, a line around the edge that shrinks as time runs out.
///
/// Measured in the art's own pixels. The TV follows the same measurements.
nonisolated enum TimerStamp {
    static let lineWidth = 2
    static let lineColor: (red: UInt8, green: UInt8, blue: UInt8) = (0, 220, 255)
    /// How much of the art shows through behind the number and where the line was.
    static let numberBackdrop = 0.3
    static let lineBackdrop = 0.35

    static let digitScale = 2
    static let digitGap = 2
    static let padding = 2

    /// The number keeps clear of the line, or of the TV's rounded corner.
    static func margin(withLine: Bool) -> Int {
        withLine ? lineWidth + 1 : 2
    }

    /// The lit pixels of a number, from its own top left corner.
    static func pixels(of number: Int) -> (lit: [(x: Int, y: Int)], width: Int, height: Int) {
        var lit: [(x: Int, y: Int)] = []
        let digits = String(number).compactMap(\.wholeNumberValue)
        let step = PixelFont.digitWidth * digitScale + digitGap
        for (place, digit) in digits.enumerated() {
            for y in 0..<PixelFont.digitHeight * digitScale {
                for x in 0..<PixelFont.digitWidth * digitScale
                where PixelFont.getPixel(digit: digit, x: x / digitScale, y: y / digitScale) {
                    lit.append((place * step + x, y))
                }
            }
        }
        return (lit, digits.count * step - digitGap, PixelFont.digitHeight * digitScale)
    }

    /// Draws the timer on a 64x64 RGB frame. `left` goes from 1 down to 0, and
    /// without it there's no line.
    static func draw(minutes: Int, left: Double?, on frame: Data) -> Data {
        let side = PixelArtDecoder.side
        var pixels = [UInt8](frame)

        func dim(_ x: Int, _ y: Int, to share: Double) {
            guard (0..<side).contains(x), (0..<side).contains(y) else { return }
            for channel in 0..<3 {
                let place = (y * side + x) * 3 + channel
                pixels[place] = UInt8(Double(pixels[place]) * share)
            }
        }
        func set(_ x: Int, _ y: Int, to color: (red: UInt8, green: UInt8, blue: UInt8)) {
            guard (0..<side).contains(x), (0..<side).contains(y) else { return }
            let place = (y * side + x) * 3
            (pixels[place], pixels[place + 1], pixels[place + 2]) = color
        }

        if let left {
            for y in 0..<side {
                for x in 0..<side where min(x, y, side - 1 - x, side - 1 - y) < lineWidth {
                    if distanceAround(x, y) < left {
                        set(x, y, to: lineColor)
                    } else {
                        dim(x, y, to: lineBackdrop)
                    }
                }
            }
        }

        let number = Self.pixels(of: minutes)
        let edge = side - margin(withLine: left != nil)
        let corner = (x: edge - number.width - padding * 2, y: edge - number.height - padding * 2)
        for y in corner.y..<edge {
            for x in corner.x..<edge { dim(x, y, to: numberBackdrop) }
        }
        for pixel in number.lit {
            set(corner.x + padding + pixel.x, corner.y + padding + pixel.y, to: (255, 255, 255))
        }
        return Data(pixels)
    }

    /// How far along the edge a pixel is, going clockwise from the middle of the top:
    /// 0 at the start, 1 back where it began.
    private static func distanceAround(_ x: Int, _ y: Int) -> Double {
        let side = Double(PixelArtDecoder.side)
        let half = side / 2
        let across = Double(x) + 0.5, down = Double(y) + 0.5
        let toEdge = [down, side - across, side - down, across]
        let nearest = toEdge.indices.min { toEdge[$0] < toEdge[$1] }!
        let along = switch nearest {
        case 0: across >= half ? across - half : side * 3.5 + across
        case 1: half + down
        case 2: half + side + (side - across)
        default: half + side * 2 + (side - down)
        }
        return along / (side * 4)
    }
}
