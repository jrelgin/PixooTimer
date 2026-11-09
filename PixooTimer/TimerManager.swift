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
/// The Pixoo and the desktop window are no longer either/or: the desktop timer
/// can be pinned on (Settings → "Always show desktop timer") while the Pixoo
/// drives the LED panel, so the two are tracked independently.
struct TimerDisplay {
    /// Channel to restore on the Pixoo when the timer ends.
    /// Nil when the Pixoo isn't driving this timer.
    let pixooOriginalChannel: Int?

    var usesPixoo: Bool { pixooOriginalChannel != nil }
}

@MainActor
class TimerManager: ObservableObject {
    enum State {
        case idle
        case running(endTime: Date, totalMinutes: Int, label: String?, display: TimerDisplay)
    }

    private(set) var state: State = .idle {
        didSet { objectWillChange.send() }
    }
    private var displayTimer: Timer?
    private var lastDisplayedMinute: Int = -1
    private var lastPixooUpdate: Date = .distantPast

    private let pixooClient: PixooClient
    private let frameRenderer = FrameRenderer()
    private var fallbackWindow: FallbackTimerWindow?
    private var labelPromptWindow: TimerLabelPromptWindow?
    private var completionWindow: TimerCompletionWindow?

    var onStateChange: (() -> Void)?

    var isRunning: Bool {
        if case .running = state { return true }
        return false
    }

    /// What the running timer is for, if it was given a label.
    var label: String? {
        guard case .running(_, _, let label, _) = state else { return nil }
        return label
    }

    var minutesRemaining: Int {
        guard case .running(let endTime, _, _, _) = state else { return 0 }
        let remaining = endTime.timeIntervalSinceNow
        return max(0, Int(ceil(remaining / 60)))
    }

    var progress: Double {
        guard case .running(let endTime, let totalMinutes, _, _) = state else { return 0 }
        let totalSeconds = Double(totalMinutes * 60)
        let remainingSeconds = endTime.timeIntervalSinceNow
        return max(0, min(1, 1 - (remainingSeconds / totalSeconds)))
    }

    init(pixooClient: PixooClient) {
        self.pixooClient = pixooClient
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

        // A new timer supersedes the previous one's alert.
        completionWindow?.dismiss()

        // If already running with Pixoo, preserve original channel
        var originalChannel: Int? = nil
        if case .running(_, _, _, let display) = state {
            originalChannel = display.pixooOriginalChannel
        }

        // Stop existing timer
        stopDisplayTimer()

        // Try to connect to Pixoo (quick check with 1.5s timeout)
        let display: TimerDisplay
        if let existing = originalChannel {
            // Already connected, reuse channel
            try? await pixooClient.resetAnimationId()
            display = TimerDisplay(pixooOriginalChannel: existing)
        } else if let channel = await pixooClient.quickCheck() {
            // Pixoo responded quickly
            try? await pixooClient.resetAnimationId()
            display = TimerDisplay(pixooOriginalChannel: channel)
        } else {
            // Pixoo unavailable or too slow, use the desktop window alone
            display = TimerDisplay(pixooOriginalChannel: nil)
        }

        // Set state
        let endTime = Date().addingTimeInterval(TimeInterval(minutes * 60))
        state = .running(endTime: endTime, totalMinutes: minutes, label: label, display: display)
        lastDisplayedMinute = -1
        lastPixooUpdate = .distantPast

        // Start display updates
        startDisplayTimer()

        // Initial display update
        syncDesktopWindow()
        await updatePixooIfNeeded()

        onStateChange?()
    }

    func cancelTimer() async {
        guard case .running(_, _, _, let display) = state else { return }

        stopDisplayTimer()
        labelPromptWindow?.dismiss()
        completionWindow?.dismiss()

        if let originalChannel = display.pixooOriginalChannel {
            try? await pixooClient.setChannel(originalChannel)
        }

        state = .idle
        fallbackWindow?.hide()
        lastDisplayedMinute = -1

        onStateChange?()
    }

    // MARK: - Private Methods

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
        guard case .running(let endTime, _, _, _) = state else { return }

        // Check if timer is up
        if Date() >= endTime {
            await timerCompleted()
            return
        }

        // The desktop window is local and cheap to redraw, and syncing it every
        // second is also what makes the "always show" toggle take effect while a
        // timer is running. The Pixoo is a network round trip, so it stays on a
        // 5 second cadence.
        syncDesktopWindow()
        await updatePixooIfNeeded()

        // Update menu bar text when minute changes
        let currentMinute = minutesRemaining
        if currentMinute != lastDisplayedMinute {
            lastDisplayedMinute = currentMinute
            onStateChange?()
        }
    }

    /// The desktop timer is shown when the Pixoo isn't driving the timer (the
    /// original fallback behaviour) or when the user has asked to always see it.
    private var shouldShowDesktopWindow: Bool {
        guard case .running(_, _, _, let display) = state else { return false }
        return !display.usesPixoo || TimerSettings.alwaysShowDesktopTimer
    }

    private func syncDesktopWindow() {
        guard case .running(_, _, let label, _) = state, shouldShowDesktopWindow else {
            fallbackWindow?.hide()
            return
        }

        if fallbackWindow == nil {
            fallbackWindow = FallbackTimerWindow()
        }
        fallbackWindow?.update(
            minutes: minutesRemaining,
            progress: progress,
            label: TimerSettings.showLabelOnHover ? label : nil
        )
        fallbackWindow?.show()
    }

    private func updatePixooIfNeeded() async {
        guard case .running(_, _, _, let display) = state, display.usesPixoo else { return }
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
        guard case .running(_, let totalMinutes, let label, let display) = state else { return }

        stopDisplayTimer()

        let desktopWindowVisible = shouldShowDesktopWindow

        // Send notification
        sendCompletionNotification(minutes: totalMinutes, label: label)

        // Put the card up before the alarm sequence, so what the timer was for is
        // already on screen while the buzzer or sound plays.
        if let label, TimerSettings.showLabelOnCompletion {
            showCompletionCard(label: label, minutes: totalMinutes)
        }

        if desktopWindowVisible {
            fallbackWindow?.flash()
        }

        if let originalChannel = display.pixooOriginalChannel {
            // Show "0" frame during buzzer
            let completionFrame = frameRenderer.renderCompletionFrame()
            try? await pixooClient.resetAnimationId()
            try? await pixooClient.sendFrame(completionFrame)

            // Play buzzer
            try? await pixooClient.playBuzzer(activeMs: 500, offMs: 500, totalMs: 3000)

            // Wait for buzzer to finish
            try? await Task.sleep(for: .seconds(3.5))

            // Restore channel
            try? await pixooClient.setChannel(originalChannel)
        } else {
            // Play selected sound for ~3 seconds
            let soundName = UserDefaults.standard.string(forKey: "completionSound") ?? "Glass"
            if let sound = NSSound(named: NSSound.Name(soundName)) {
                sound.play()
                try? await Task.sleep(for: .seconds(1))
                sound.play()
                try? await Task.sleep(for: .seconds(1))
                sound.play()
                try? await Task.sleep(for: .seconds(1))
            }
        }

        state = .idle
        fallbackWindow?.hide()
        lastDisplayedMinute = -1

        onStateChange?()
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
