//
//  TimerLabelPromptWindow.swift
//  PixooTimer
//

import AppKit
import SwiftUI

/// Hosts `TimerLabelPromptView` in a floating panel.
///
/// This is an agent (menu bar only) app, so the panel has to activate the app to
/// take keystrokes — otherwise the text field would never get the keyboard.
@MainActor
final class TimerLabelPromptWindow: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private var onStart: ((String?) -> Void)?
    private var onCancel: (() -> Void)?

    /// `onStart` receives the normalized label (nil when the field was left empty).
    /// `onCancel` fires for Escape and for the close button, so the caller never
    /// has to guess whether a timer is coming.
    func present(minutes: Int, onStart: @escaping (String?) -> Void, onCancel: @escaping () -> Void) {
        closePanel()
        self.onStart = onStart
        self.onCancel = onCancel

        let view = TimerLabelPromptView(
            minutes: minutes,
            recentLabels: TimerSettings.recentLabels,
            onStart: { [weak self] label in self?.finish(started: true, label: label) },
            onCancel: { [weak self] in self?.finish(started: false, label: nil) }
        )

        let hostingView = NSHostingView(rootView: view)
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: hostingView.fittingSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.contentView = hostingView
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.delegate = self
        panel.setContentSize(hostingView.fittingSize)

        self.panel = panel
        position(panel)

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    /// Closes the panel without reporting a result (used when the timer is being
    /// started or cancelled from somewhere else).
    func dismiss() {
        onStart = nil
        onCancel = nil
        closePanel()
    }

    // MARK: - NSWindowDelegate

    /// Clicking the close button is a cancel, not a silent dismissal.
    func windowWillClose(_ notification: Notification) {
        finish(started: false, label: nil)
    }

    // MARK: - Private

    private func finish(started: Bool, label: String?) {
        let start = onStart
        let cancel = onCancel
        onStart = nil
        onCancel = nil

        closePanel()

        if started {
            start?(label)
        } else {
            cancel?()
        }
    }

    private func closePanel() {
        guard let panel else { return }
        self.panel = nil
        panel.delegate = nil
        panel.close()
    }

    /// Alert-like placement: horizontally centered, high on the screen the mouse
    /// is on, which is the screen the menu bar was just clicked on.
    private func position(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else {
            panel.center()
            return
        }

        let size = panel.frame.size
        let x = visible.midX - size.width / 2
        let y = visible.maxY - size.height - min(120, visible.height * 0.15)
        panel.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
    }
}
