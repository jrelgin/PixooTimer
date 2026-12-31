//
//  TV.swift
//  PixooTimer
//

import AppKit
import Combine

/// The little TV on the Mac: one floating window that shows the timer while one is
/// running and art the rest of the time.
///
/// It opens in two ways. You can open it, and then it stays until you close it. A
/// timer can also pop it up, and then it goes away when the timer ends.
@MainActor
final class TV: ObservableObject {
    /// Whether you opened it, as opposed to a timer popping it up.
    @Published private(set) var isOpen: Bool
    @Published private(set) var isVisible = false
    @Published private(set) var timer: TimerFace?
    @Published var isHovering = false

    let artPlayer: ArtPlayer

    private static let isOpenKey = "tvIsOpen"

    private var timerPopsUp = false
    private var timerWasClosed = false
    private var screensAreAsleep = false
    private var flashing: Task<Void, Never>?
    private var window: TVWindow?

    init(artPlayer: ArtPlayer) {
        self.artPlayer = artPlayer
        isOpen = UserDefaults.standard.bool(forKey: Self.isOpenKey)

        observe(NSApplication.didFinishLaunchingNotification, from: .default) { $0.refresh() }

        // Art nobody can see would only use up new finds.
        let workspace = NSWorkspace.shared.notificationCenter
        observe(NSWorkspace.screensDidSleepNotification, from: workspace) {
            $0.screensAreAsleep = true
            $0.refresh()
        }
        observe(NSWorkspace.screensDidWakeNotification, from: workspace) {
            $0.screensAreAsleep = false
            $0.refresh()
        }
    }

    func open() {
        setOpen(true)
    }

    /// Closing it during a timer keeps it closed until the next one.
    func close() {
        timerWasClosed = true
        setOpen(false)
    }

    // MARK: - Timer

    func timerStarted() {
        flashing?.cancel()
        timerWasClosed = false
    }

    func showTimer(_ face: TimerFace, popUp: Bool) {
        if timer != face { timer = face }
        timerPopsUp = popUp
        refresh()
    }

    func timerEnded() {
        flashing?.cancel()
        timerPopsUp = false
        // Hidden before the timer is cleared, so art doesn't flash up on the way out.
        refresh()
        timer = nil
    }

    func flash() {
        guard var face = timer else { return }
        face.minutes = 0
        flashing?.cancel()
        flashing = Task {
            for isBright in [true, false, true, false] {
                guard !Task.isCancelled else { return }
                face.isFlashing = isBright
                timer = face
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    // MARK: - Showing and hiding

    private func setOpen(_ open: Bool) {
        isOpen = open
        UserDefaults.standard.set(open, forKey: Self.isOpenKey)
        refresh()
    }

    private func refresh() {
        let shouldShow = isOpen || (timer != nil && timerPopsUp && !timerWasClosed)
        if shouldShow != isVisible {
            isVisible = shouldShow
            if shouldShow {
                let window = window ?? TVWindow(tv: self)
                self.window = window
                window.show()
            } else {
                isHovering = false
                window?.hide()
            }
        }
        artPlayer.setTV(on: isOpen && !screensAreAsleep)
    }

    private func observe(
        _ name: Notification.Name,
        from center: NotificationCenter,
        _ action: @escaping @MainActor (TV) -> Void
    ) {
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self { action(self) }
            }
        }
    }
}
