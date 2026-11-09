//
//  TimerCompletionView.swift
//  PixooTimer
//

import SwiftUI

/// The "what was that timer for again?" card, shown when a labelled timer ends.
///
/// The label is the headline — by the time a timer goes off, the thing it was for
/// is the only part the user still needs. It stays on screen until dismissed.
struct TimerCompletionView: View {
    let label: String
    let minutes: Int
    let onRestart: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 6) {
                Label("Time's up", systemImage: "timer")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .labelStyle(.titleAndIcon)

                Text(label)
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)

                Text("\(minutes)-minute timer")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            HStack(spacing: 8) {
                Button("Restart") { onRestart() }

                Button("Dismiss") { onDismiss() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 18)
        .padding(.bottom, 20)
        .frame(width: 280)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(0.12))
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Timer complete: \(label)")
    }
}

#Preview {
    TimerCompletionView(label: "Deep work", minutes: 25, onRestart: {}, onDismiss: {})
        .padding(40)
}

#Preview("Long label") {
    TimerCompletionView(
        label: "Take the bread out of the oven before it burns",
        minutes: 45,
        onRestart: {},
        onDismiss: {}
    )
    .padding(40)
}
