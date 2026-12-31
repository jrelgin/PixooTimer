//
//  TimerFaceView.swift
//  PixooTimer
//
//  Created by Jason Elgin on 1/8/26.
//

import SwiftUI

struct PieSlice: Shape {
    var endAngle: Angle

    var animatableData: Double {
        get { endAngle.degrees }
        set { endAngle = .degrees(newValue) }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2

        path.move(to: center)
        path.addArc(
            center: center,
            radius: radius,
            startAngle: .degrees(-90),
            endAngle: .degrees(-90) + endAngle,
            clockwise: false
        )
        path.closeSubpath()

        return path
    }
}

/// What the timer says at one moment.
struct TimerFace: Equatable {
    var minutes: Int
    var progress: Double
    /// What the timer is for. Nil when unlabelled or when the hover reveal is off.
    var label: String?
    var isFlashing = false
}

struct TimerFaceView: View {
    let face: TimerFace
    let side: CGFloat
    var isHovering: Bool = false

    private var minutes: Int { face.minutes }
    private var progress: Double { face.progress }
    private var label: String? { face.label }
    private var isFlashing: Bool { face.isFlashing }

    // Same gradient colors as Pixoo display (vivid)
    private let cyan = Color(red: 0/255, green: 220/255, blue: 255/255)      // Bright Cyan
    private let blue = Color(red: 30/255, green: 100/255, blue: 255/255)     // Electric Blue
    private let purple = Color(red: 160/255, green: 50/255, blue: 255/255)   // Vivid Purple
    private let flashColor = Color(red: 255/255, green: 180/255, blue: 100/255)

    var body: some View {
        ZStack {
            // Gradient background
            LinearGradient(
                colors: gradientColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .opacity(isFlashing ? 0 : 1)

            // Flash overlay
            if isFlashing {
                flashColor
            }

            // Pie chart (remaining time) - darker than background
            if !isFlashing {
                PieSlice(endAngle: .degrees((1.0 - progress) * 360))
                    .fill(pieColor)
                    .frame(width: side * 0.75, height: side * 0.75)
            }

            // Minutes display
            Text("\(minutes)")
                .font(.system(size: side * 0.4, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .shadow(color: .black.opacity(0.3), radius: 2, x: 1, y: 1)
        }
        .frame(width: side, height: side)
        .overlay(alignment: .bottom) { labelBand }
        .animation(.easeOut(duration: 0.15), value: showsLabel)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityDescription)
    }

    /// The label only appears on hover: at rest the timer is a glanceable count,
    /// and the "what for" is there the moment you point at it.
    @ViewBuilder
    private var labelBand: some View {
        if showsLabel, let label {
            Text(label)
                .font(.system(size: max(11, side * 0.055), weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .shadow(color: .black.opacity(0.5), radius: 2, x: 0, y: 1)
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
                .padding(.top, 16)
                .frame(maxWidth: .infinity)
                .background(
                    LinearGradient(
                        colors: [.black.opacity(0), .black.opacity(0.65)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .transition(.opacity)
        }
    }

    private var showsLabel: Bool {
        guard let label, !label.isEmpty else { return false }
        return isHovering && !isFlashing
    }

    private var accessibilityDescription: String {
        let time = "\(minutes) minutes remaining"
        guard let label, !label.isEmpty else { return time }
        return "\(label), \(time)"
    }

    private var gradientColors: [Color] {
        // Return colors based on progress for a smooth gradient effect
        if progress < 0.5 {
            return [cyan, blue]
        } else {
            return [blue, purple]
        }
    }

    private var pieColor: Color {
        // 40% darker version of current gradient color (approximated with opacity)
        let baseColor = progress < 0.5 ? cyan : blue
        return baseColor.opacity(0.6)
    }
}

#Preview {
    HStack(spacing: 20) {
        TimerFaceView(face: TimerFace(minutes: 25, progress: 0), side: 128)
        TimerFaceView(face: TimerFace(minutes: 10, progress: 0.5, label: "Deep work"), side: 256, isHovering: true)
        TimerFaceView(face: TimerFace(minutes: 0, progress: 1, isFlashing: true), side: 128)
    }
    .padding()
    .background(Color.gray)
}
