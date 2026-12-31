//
//  TimerOnArtView.swift
//  PixooTimer
//

import SwiftUI

/// The timer on top of the TV's art, to the same measurements and with the same pixel
/// digits as on the Pixoo.
struct TimerOnArtView: View {
    let face: TimerFace
    let side: CGFloat
    let cornerRadius: CGFloat
    let showsLine: Bool
    /// The controls are along the bottom, so the number moves up out of their way.
    let isHovering: Bool

    /// One of the art's pixels.
    private var pixel: CGFloat { side / CGFloat(PixelArtDecoder.side) }

    var body: some View {
        ZStack {
            if showsLine { line }
            number
                .padding(CGFloat(TimerStamp.margin(withLine: showsLine)) * pixel)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isHovering ? .topTrailing : .bottomTrailing)
        }
        .allowsHitTesting(false)
    }

    private var line: some View {
        let width = CGFloat(TimerStamp.lineWidth) * pixel
        let edge = EdgeLine(cornerRadius: cornerRadius, width: width)
        let color = TimerStamp.lineColor
        return ZStack {
            edge.stroke(.black.opacity(1 - TimerStamp.lineBackdrop), lineWidth: width)
            edge.trim(from: 0, to: max(0, 1 - face.progress))
                .stroke(
                    Color(red: Double(color.red) / 255, green: Double(color.green) / 255, blue: Double(color.blue) / 255),
                    lineWidth: width
                )
                // The time left comes in once a second.
                .animation(.linear(duration: 1), value: face.progress)
        }
        .accessibilityHidden(true)
    }

    private var number: some View {
        let digits = TimerStamp.pixels(of: face.minutes)
        let padding = TimerStamp.padding
        return Canvas { context, _ in
            var lit = Path()
            for spot in digits.lit {
                lit.addRect(CGRect(
                    x: CGFloat(spot.x + padding) * pixel, y: CGFloat(spot.y + padding) * pixel,
                    width: pixel, height: pixel
                ))
            }
            context.fill(lit, with: .color(.white), style: FillStyle(antialiased: false))
        }
        .frame(
            width: CGFloat(digits.width + padding * 2) * pixel,
            height: CGFloat(digits.height + padding * 2) * pixel
        )
        .background(.black.opacity(1 - TimerStamp.numberBackdrop))
        .accessibilityElement()
        .accessibilityLabel("\(face.minutes) minutes remaining")
    }
}

/// Once around the inside of the TV's edge, clockwise from the middle of the top.
private struct EdgeLine: Shape {
    let cornerRadius: CGFloat
    let width: CGFloat

    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: width / 2, dy: width / 2)
        let radius = max(0, cornerRadius - width / 2)
        let corners = [
            CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY),
            CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.minX, y: box.minY)
        ]
        let top = CGPoint(x: box.midX, y: box.minY)
        var path = Path()
        path.move(to: top)
        for (index, corner) in corners.enumerated() {
            path.addArc(tangent1End: corner, tangent2End: index < 3 ? corners[index + 1] : top, radius: radius)
        }
        path.closeSubpath()
        return path
    }
}
