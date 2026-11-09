//
//  FallbackTimerView.swift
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

struct FallbackTimerView: View {
    let minutes: Int
    let progress: Double
    let isFlashing: Bool
    /// What the timer is for. Nil when unlabelled or when the hover reveal is off.
    var label: String? = nil
    var isHovering: Bool = false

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
                    .frame(width: 90, height: 90)
            }

            // Minutes display
            Text("\(minutes)")
                .font(.system(size: 48, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .shadow(color: .black.opacity(0.3), radius: 2, x: 1, y: 1)
        }
        .frame(width: 120, height: 120)
        .overlay(alignment: .bottom) { labelBand }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .animation(.easeOut(duration: 0.15), value: showsLabel)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityDescription)
    }

    /// The label only appears on hover: at rest the tile is a glanceable count,
    /// and the "what for" is there the moment you point at it.
    @ViewBuilder
    private var labelBand: some View {
        if showsLabel, let label {
            Text(label)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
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
        VStack(spacing: 20) {
            FallbackTimerView(minutes: 25, progress: 0.0, isFlashing: false)
            FallbackTimerView(minutes: 10, progress: 0.5, isFlashing: false)
            FallbackTimerView(minutes: 1, progress: 0.95, isFlashing: false)
            FallbackTimerView(minutes: 0, progress: 1.0, isFlashing: true)
        }

        VStack(spacing: 20) {
            FallbackTimerView(minutes: 25, progress: 0.0, isFlashing: false,
                              label: "Deep work", isHovering: true)
            FallbackTimerView(minutes: 10, progress: 0.5, isFlashing: false,
                              label: "Bread out of the oven", isHovering: true)
            FallbackTimerView(minutes: 1, progress: 0.95, isFlashing: false,
                              label: "Deep work", isHovering: false)
            FallbackTimerView(minutes: 0, progress: 1.0, isFlashing: true,
                              label: "Deep work", isHovering: true)
        }
    }
    .padding()
    .background(Color.gray)
}
