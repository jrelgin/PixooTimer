//
//  TVView.swift
//  PixooTimer
//

import SwiftUI

/// What's on the TV: the art with any timer on top, and controls while you point at it.
struct TVView: View {
    @ObservedObject var tv: TV
    @ObservedObject var artPlayer: ArtPlayer
    @AppStorage(TimerSettings.Key.showTimeLeftLine) private var showsLine = true

    private static let roundness = 0.08

    var body: some View {
        GeometryReader { space in
            let side = min(space.size.width, space.size.height)
            ZStack {
                Color.black
                if tv.isVisible { picture(side: side) }
            }
            .overlay(alignment: .topLeading) {
                if tv.isHovering { closeButton.padding(lineSpace(side: side)) }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: side * Self.roundness))
            .animation(.easeOut(duration: 0.15), value: tv.isHovering)
        }
    }

    @ViewBuilder
    private func picture(side: CGFloat) -> some View {
        if let showing = artPlayer.showing {
            PixelArtView(art: showing.art)
                .id(showing.piece.id)
                .accessibilityLabel("\(showing.piece.title) by \(showing.piece.artistName)")
                .overlay {
                    if let timer = tv.timer {
                        TimerOnArtView(
                            face: timer,
                            side: side,
                            cornerRadius: side * Self.roundness,
                            showsLine: showsLine,
                            isHovering: tv.isHovering
                        )
                    }
                }
                .overlay(alignment: .bottom) {
                    if tv.isHovering {
                        controls(for: showing.piece, lineSpace: lineSpace(side: side))
                    }
                }
                .overlay {
                    // The alarm flashes over everything, with the art still going.
                    if let timer = tv.timer, timer.isFlashing {
                        TimerFaceView(face: timer, side: side)
                    }
                }
        } else if let timer = tv.timer {
            TimerFaceView(face: timer, side: side, isHovering: tv.isHovering)
        } else {
            Text(artPlayer.problem ?? "Loading art…")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding()
        }
    }

    /// Room for the timer's line, so the controls don't sit on it.
    private func lineSpace(side: CGFloat) -> CGFloat {
        guard tv.timer != nil, showsLine, artPlayer.showing != nil else { return 0 }
        return side * CGFloat(TimerStamp.lineWidth) / CGFloat(PixelArtDecoder.side)
    }

    private func controls(for piece: ArtPiece, lineSpace: CGFloat) -> some View {
        HStack(spacing: 2) {
            VStack(alignment: .leading, spacing: 1) {
                if let label = tv.timer?.label {
                    Text(label)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .padding(.bottom, 2)
                }
                Text(piece.title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                Text("by \(piece.artistName)")
                    .font(.system(size: 11, design: .rounded))
                    .opacity(0.8)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)

            TVButton(
                title: artPlayer.isCurrentLoved ? "Loved" : "Love",
                symbol: artPlayer.isCurrentLoved ? "heart.fill" : "heart",
                color: artPlayer.isCurrentLoved ? .pink : .white,
                action: artPlayer.toggleLove
            )
            TVButton(title: "Skip", symbol: "forward.end.fill", action: artPlayer.skip)
        }
        .foregroundStyle(.white)
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.bottom, 6)
        .padding(.top, 22)
        .padding([.horizontal, .bottom], lineSpace)
        .background(
            LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
        )
        .transition(.opacity)
    }

    private var closeButton: some View {
        TVButton(title: "Close", symbol: "xmark", action: tv.close)
            .background(.black.opacity(0.5), in: .circle)
            .padding(6)
            .transition(.opacity)
    }
}

private struct TVButton: View {
    let title: String
    let symbol: String
    var color: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 28, height: 28)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}

/// Plays pixel art with hard-edged pixels, at the same speed as the Pixoo.
struct PixelArtView: View {
    let art: PixelArt
    @State private var start = Date.now

    var body: some View {
        if art.frames.count > 1 {
            let step = Double(art.frameMilliseconds) / 1000
            TimelineView(.periodic(from: start, by: step)) { context in
                let elapsed = (context.date.timeIntervalSince(start) / step).rounded()
                picture(of: max(0, Int(elapsed)) % art.frames.count)
            }
        } else {
            picture(of: 0)
        }
    }

    @ViewBuilder
    private func picture(of index: Int) -> some View {
        if let image = art.image(of: index) {
            Image(decorative: image, scale: 1)
                .interpolation(.none)
                .antialiased(false)
                .resizable()
        }
    }
}

extension PixelArt {
    func image(of index: Int) -> CGImage? {
        let side = PixelArtDecoder.side
        guard let provider = CGDataProvider(data: frames[index] as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        return CGImage(
            width: side, height: side,
            bitsPerComponent: 8, bitsPerPixel: 24, bytesPerRow: side * 3,
            space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )
    }
}
