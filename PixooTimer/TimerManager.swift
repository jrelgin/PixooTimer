//
//  TimerManager.swift
//  PixooTimer
//
//  Created by Jason Elgin on 1/8/26.
//

import Foundation
import AppKit
import Combine
import UserNotifications

/// Where a running timer is being drawn.
///
/// The Pixoo and the TV window aren't either/or: the TV can be open while the
/// Pixoo drives the LED panel, so the two are tracked independently.
struct TimerDisplay {
    /// Channel to restore on the Pixoo when the timer ends.
    /// Nil when the Pixoo isn't driving this timer.
    var pixooOriginalChannel: Int?
    /// Set when the timer started without the Pixoo, so the TV pops up for it. It
    /// stays up for the whole timer, even if the Pixoo comes back.
    var needsTV = false
    var hasReachedPixoo = false

    var usesPixoo: Bool { pixooOriginalChannel != nil }
}

@MainActor
class TimerManager: ObservableObject {
    enum State {
        case idle
        case running(clock: TimerClock, label: String?, display: TimerDisplay)
    }

    private(set) var state: State = .idle {
        didSet { objectWillChange.send() }
    }
    private var displayTimer: Timer?
    private var lastDisplayedMinute: Int = -1
    private var lastPixooUpdate: Date = .distantPast
    /// Goes up whenever a timer is started or canceled. Starting and finishing both
    /// wait on the Pixoo or a sound, and this is how they notice that something
    /// newer has taken over in the meantime.
    private var turn = 0

    private let pixooClient: PixooClient
    private let artPlayer: ArtPlayer
    private let tv: TV
    private let frameRenderer = FrameRenderer()
    private var labelPromptWindow: TimerLabelPromptWindow?
    private var completionWindow: TimerCompletionWindow?

    var onStateChange: (() -> Void)?

    var isRunning: Bool {
        if case .running = state { return true }
        return false
    }

    /// What the running timer is for, if it was given a label.
    var label: String? {
        guard case .running(_, let label, _) = state else { return nil }
        return label
    }

    var minutesRemaining: Int {
        guard case .running(let clock, _, _) = state else { return 0 }
        return clock.minutesLeft()
    }

    var progress: Double {
        guard case .running(let clock, _, _) = state else { return 0 }
        return clock.progress()
    }

    init(pixooClient: PixooClient, artPlayer: ArtPlayer, tv: TV) {
        self.pixooClient = pixooClient
        self.artPlayer = artPlayer
        self.tv = tv
        setupNotificationObserver()
    }

    private func setupNotificationObserver() {
        NotificationCenter.default.addObserver(
            forName: .startTimerFromNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let minutes = notification.userInfo?["minutes"] as? Int else { return }
            let label = notification.userInfo?["label"] as? String
            Task { @MainActor in
                await self?.startTimer(minutes: minutes, label: label)
            }
        }
    }

    // MARK: - Public Methods

    /// Starts a timer, asking what it's for first when that preference is on.
    ///
    /// This is what the menu's duration items call, so the "ask me" setting is
    /// honoured from every entry point without each of them knowing about it.
    func start(minutes: Int, askForLabel: Bool) {
        if askForLabel {
            promptForLabel(minutes: minutes)
        } else {
            Task { await startTimer(minutes: minutes) }
        }
    }

    /// Opens the label prompt for a duration. Starts the timer once the prompt
    /// is accepted; starts nothing if it's cancelled.
    func promptForLabel(minutes: Int) {
        if labelPromptWindow == nil {
            labelPromptWindow = TimerLabelPromptWindow()
        }

        labelPromptWindow?.present(
            minutes: minutes,
            onStart: { [weak self] label in
                Task { @MainActor in
                    await self?.startTimer(minutes: minutes, label: label)
                }
            },
            onCancel: {}
        )
    }

    func startTimer(minutes: Int, label: String? = nil) async {
        let label = TimerSettings.normalizedLabel(label)
        if let label {
            TimerSettings.rememberLabel(label)
        }

        turn += 1
        let turn = turn

        // A new timer supersedes the previous one's alert.
        completionWindow?.dismiss()

        // If already running with Pixoo, preserve original channel
        var display = TimerDisplay()
        if case .running(_, _, let current) = state {
            display.pixooOriginalChannel = current.pixooOriginalChannel
        }

        // The clock starts now, whatever the Pixoo has to say, and so does the timer
        // on any art that's playing.
        let clock = TimerClock(minutes: minutes)
        stopDisplayTimer()
        state = .running(clock: clock, label: label, display: display)
        lastDisplayedMinute = -1
        lastPixooUpdate = .distantPast
        startDisplayTimer()
        artPlayer.setTimer(clock)
        tv.timerStarted()
        syncTV()
        onStateChange?()

        // With art on the Pixoo there's no need to ask whether it's there.
        if !display.usesPixoo, !artPlayer.pixooHasArt {
            // The check is quick (1.5s) so a missing Pixoo doesn't hold up the TV.
            let channel = await pixooClient.quickCheck()
            guard turn == self.turn, case .running(_, _, var display) = state else { return }
            display.pixooOriginalChannel = channel
            display.needsTV = channel == nil
            state = .running(clock: clock, label: label, display: display)
            if channel != nil { artPlayer.pixooAnswered() }
            syncTV()
        }
        await updatePixooIfNeeded()
    }

    func cancelTimer() async {
        guard case .running(_, _, let display) = state else { return }
        turn += 1
        let turn = turn

        stopDisplayTimer()
        labelPromptWindow?.dismiss()
        completionWindow?.dismiss()

        // Art that's on the Pixoo just carries on there, without the timer.
        if !artPlayer.isOn, let originalChannel = display.pixooOriginalChannel {
            try? await pixooClient.setChannel(originalChannel)
            guard turn == self.turn else { return }
        }

        returnToIdle()
    }

    // MARK: - Private Methods

    private func returnToIdle() {
        state = .idle
        tv.timerEnded()
        lastDisplayedMinute = -1
        artPlayer.setTimer(nil)

        onStateChange?()
    }

    private func startDisplayTimer() {
        displayTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.onDisplayTimerFire()
            }
        }
    }

    private func stopDisplayTimer() {
        displayTimer?.invalidate()
        displayTimer = nil
    }

    private func onDisplayTimerFire() async {
        guard case .running(let clock, let label, var display) = state else { return }

        // Check if timer is up
        if Date() >= clock.end {
            await timerCompleted()
            return
        }

        // Art can reach the Pixoo after the timer has started, and then the alarm
        // can go there too.
        if let channel = artPlayer.channel, channel != display.pixooOriginalChannel {
            display.pixooOriginalChannel = channel
            state = .running(clock: clock, label: label, display: display)
        }

        // Art was on the Pixoo when the timer started, but the Pixoo has gone.
        if !display.hasReachedPixoo, !display.needsTV {
            display.hasReachedPixoo = artPlayer.pixooHasTimer
            display.needsTV = artPlayer.pixooIsMissing
            state = .running(clock: clock, label: label, display: display)
        }

        // The TV window is local and cheap to redraw, and syncing it every
        // second is also what makes the "always show" toggle take effect while a
        // timer is running. The Pixoo is a network round trip, so it stays on a
        // 5 second cadence.
        syncTV()
        await updatePixooIfNeeded()

        // Update menu bar text when minute changes
        let currentMinute = minutesRemaining
        if currentMinute != lastDisplayedMinute {
            lastDisplayedMinute = currentMinute
            onStateChange?()
        }
    }

    /// The TV shows the timer whenever it's open. It also pops up for one when the
    /// Pixoo isn't driving the timer or when the user has asked to always see it.
    private func syncTV() {
        guard case .running(_, let label, let display) = state else { return }
        tv.showTimer(
            TimerFace(
                minutes: minutesRemaining,
                progress: progress,
                label: TimerSettings.showLabelOnHover ? label : nil
            ),
            popUp: display.needsTV || TimerSettings.alwaysShowDesktopTimer
        )
    }

    /// Draws the full-screen timer on the Pixoo, unless art is on there. Art comes with
    /// the timer already on it.
    private func updatePixooIfNeeded() async {
        guard case .running(_, _, let display) = state, display.usesPixoo else { return }
        guard !artPlayer.isOn else {
            // If art is turned off on the Pixoo, this takes over right away.
            lastPixooUpdate = .distantPast
            return
        }
        guard Date().timeIntervalSince(lastPixooUpdate) >= 5.0 else { return }
        lastPixooUpdate = Date()

        let frameData = frameRenderer.renderTimerFrame(
            minutesRemaining: minutesRemaining,
            progress: progress
        )
        try? await pixooClient.resetAnimationId()
        try? await pixooClient.sendFrame(frameData)
    }

    private func timerCompleted() async {
        guard case .running(let clock, let label, let display) = state else { return }

        let totalMinutes = clock.minutes
        let turn = turn

        stopDisplayTimer()

        // Send notification
        sendCompletionNotification(minutes: totalMinutes, label: label)

        // Put the card up before the alarm sequence, so what the timer was for is
        // already on screen while the buzzer or sound plays.
        if let label, TimerSettings.showLabelOnCompletion {
            showCompletionCard(label: label, minutes: totalMinutes)
        }

        tv.flash()

        // The alarm takes a few seconds, and a new timer can start in that time.
        // From then on the display belongs to the new one.
        let hasPixoo = artPlayer.isOn ? artPlayer.pixooHasArt : display.usesPixoo
        if hasPixoo {
            if artPlayer.isOn {
                await artPlayer.holdPixoo()
                guard turn == self.turn else { return }
            }
            guard await soundPixooAlarm(turn: turn) else { return }
            if !artPlayer.isOn, let originalChannel = display.pixooOriginalChannel {
                try? await pixooClient.setChannel(originalChannel)
            }
        } else {
            await playCompletionSound(turn: turn)
        }
        guard turn == self.turn else { return }

        returnToIdle()
    }

    /// Shows "0" and buzzes. Returns false if another timer took over meanwhile.
    private func soundPixooAlarm(turn: Int) async -> Bool {
        let completionFrame = frameRenderer.renderCompletionFrame()
        try? await pixooClient.resetAnimationId()
        guard turn == self.turn else { return false }
        try? await pixooClient.sendFrame(completionFrame)
        guard turn == self.turn else { return false }
        try? await pixooClient.playBuzzer(activeMs: 500, offMs: 500, totalMs: 3000)

        // Wait for buzzer to finish
        try? await Task.sleep(for: .seconds(3.5))
        return turn == self.turn
    }

    /// Plays the selected sound for about 3 seconds.
    private func playCompletionSound(turn: Int) async {
        let soundName = UserDefaults.standard.string(forKey: "completionSound") ?? "Glass"
        guard let sound = NSSound(named: NSSound.Name(soundName)) else { return }
        for _ in 0..<3 {
            guard turn == self.turn else { return }
            sound.play()
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// The completion card stays up until dismissed, and offers the same timer
    /// again — restarting is the most common thing to want at that moment.
    private func showCompletionCard(label: String, minutes: Int) {
        if completionWindow == nil {
            completionWindow = TimerCompletionWindow()
        }

        completionWindow?.present(label: label, minutes: minutes) { [weak self] in
            Task { @MainActor in
                await self?.startTimer(minutes: minutes, label: label)
            }
        }
    }

    private func sendCompletionNotification(minutes: Int, label: String?) {
        let content = UNMutableNotificationContent()
        content.title = label ?? "Timer Complete"
        content.body = "\(minutes)-minute timer complete"
        content.categoryIdentifier = "TIMER_COMPLETE"
        content.sound = nil  // Use existing buzzer/sound

        // For the "Repeat" action: same duration, and the same label with it.
        var userInfo: [String: Any] = ["duration": minutes]
        if let label {
            userInfo["label"] = label
        }
        content.userInfo = userInfo

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil  // Deliver immediately
        )

        UNUserNotificationCenter.current().add(request)
    }
}
