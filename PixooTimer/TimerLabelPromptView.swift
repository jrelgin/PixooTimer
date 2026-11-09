//
//  TimerLabelPromptView.swift
//  PixooTimer
//

import SwiftUI

/// Asks what a timer is for, just before it starts.
///
/// Deliberately skippable: the field is optional, Return starts the timer with
/// whatever is typed (or nothing), and Escape backs out without starting. A
/// prompt that blocked the timer would be worse than no prompt at all.
struct TimerLabelPromptView: View {
    let minutes: Int
    let recentLabels: [String]
    let onStart: (String?) -> Void
    let onCancel: () -> Void

    @State private var text: String = ""
    @FocusState private var fieldIsFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("What's this timer for?")
                    .font(.headline)
                Text("\(minutes)-minute timer")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            TextField("Timer label", text: $text, prompt: Text("Optional — e.g. Deep work"))
                .textFieldStyle(.roundedBorder)
                .focused($fieldIsFocused)
                .onSubmit(start)

            if !recentLabels.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Recent")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(recentLabels, id: \.self) { label in
                                Button {
                                    // Fills the field instead of starting straight
                                    // away, so a suggestion can still be edited.
                                    text = label
                                    fieldIsFocused = true
                                } label: {
                                    Text(label)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .frame(maxWidth: 110)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .help(label)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .frame(height: 24)
                }
            }

            HStack {
                Button("Cancel") { onCancel() }
                    .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Start Timer") { start() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 20)
        .frame(width: 320)
        .onAppear { fieldIsFocused = true }
    }

    private func start() {
        onStart(TimerSettings.normalizedLabel(text))
    }
}

#Preview("With recents") {
    TimerLabelPromptView(
        minutes: 25,
        recentLabels: ["Deep work", "Laundry", "Standup prep"],
        onStart: { _ in },
        onCancel: {}
    )
}

#Preview("First run") {
    TimerLabelPromptView(minutes: 5, recentLabels: [], onStart: { _ in }, onCancel: {})
}
