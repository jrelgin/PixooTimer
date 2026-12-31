//
//  TimerMenuView.swift
//  PixooTimer
//
//  Created by Jason Elgin on 1/8/26.
//

import SwiftUI

struct TimerMenuView: View {
    @ObservedObject var timerManager: TimerManager
    @ObservedObject var artPlayer: ArtPlayer
    @ObservedObject var tv: TV
    @Environment(\.openWindow) private var openWindow

    @AppStorage(TimerSettings.Key.askForTimerLabel) private var askForTimerLabel: Bool = false

    private let durations = [5, 10, 15, 25, 45]

    var body: some View {
        if timerManager.isRunning {
            // Status first: what's running, and what it's for.
            Button(runningStatus) {}
                .disabled(true)

            Divider()
        }

        ForEach(durations, id: \.self) { minutes in
            // The trailing ellipsis is the standard signal that a dialog follows.
            Button(askForTimerLabel ? "Start \(minutes) min…" : "Start \(minutes) min") {
                timerManager.start(minutes: minutes, askForLabel: askForTimerLabel)
            }
        }

        // Without the preference on, this is how a one-off label gets added —
        // no trip to Settings, no prompt on every other timer.
        if !askForTimerLabel {
            Menu("Start with Label…") {
                ForEach(durations, id: \.self) { minutes in
                    Button("\(minutes) min…") {
                        timerManager.promptForLabel(minutes: minutes)
                    }
                }
            }
        }

        Divider()

        if timerManager.isRunning {
            Button("Cancel Timer") {
                Task {
                    await timerManager.cancelTimer()
                }
            }

            Divider()
        }

        ArtMenuSection(artPlayer: artPlayer, tv: tv)

        Divider()

        Button("Settings...") {
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "settings")
        }

        Divider()

        Button("Quit") {
            Task {
                await artPlayer.shutDown()
                await timerManager.cancelTimer()
                NSApplication.shared.terminate(nil)
            }
        }
        .keyboardShortcut("q")
    }

    private var runningStatus: String {
        let remaining = "\(timerManager.minutesRemaining) min left"
        guard let label = timerManager.label else { return remaining }
        // A long label would stretch the whole menu; the full text is on the
        // timer itself and on the completion card.
        let shortened = label.count > 28 ? label.prefix(27) + "…" : label[...]
        return "\(shortened) · \(remaining)"
    }
}
