//
//  TimerCompletionWindow.swift
//  PixooTimer
//

import AppKit
import SwiftUI

/// Hosts `TimerCompletionView` in a borderless floating panel.
///
/// Shown with `orderFrontRegardless()` and never activated: an alarm that stole
/// focus mid-sentence would do real damage, so the card appears above everything
/// but leaves the keyboard where it was. Clicking it makes it key, which is when
/// Return-to-dismiss starts working.
@MainActor
final class TimerCompletionWindow {
    /// Borderless windows refuse key status unless they opt in, and without it
    /// Return would never reach the Dismiss button.
    private final class KeyablePanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private var panel: NSPanel?
    private var onRestart: (() -> Void)?

    var isVisible: Bool { panel?.isVisible ?? false }

    func present(label: String, minutes: Int, onRestart: @escaping () -> Void) {
        dismiss()
        self.onRestart = onRestart

        let view = TimerCompletionView(
            label: label,
            minutes: minutes,
            onRestart: { [weak self] in
                let restart = self?.onRestart
                self?.dismiss()
                restart?()
            },
            onDismiss: { [weak self] in self?.dismiss() }
        )

        let hostingView = NSHostingView(rootView: view)
        let panel = KeyablePanel(
            contentRect: NSRect(origin: .zero, size: hostingView.fittingSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = hostingView
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary]
        panel.animationBehavior = .utilityWindow
        panel.setContentSize(hostingView.fittingSize)

        self.panel = panel
        position(panel)
        panel.orderFrontRegardless()
    }

    func dismiss() {
        onRestart = nil
        guard let panel else { return }
        self.panel = nil
        panel.close()
    }

    /// Top center of the screen that currently has the mouse — out of the way of
    /// most work, and the place people look for notifications.
    private func position(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else {
            panel.center()
            return
        }

        let size = panel.frame.size
        let x = visible.midX - size.width / 2
        let y = visible.maxY - size.height - 24
        panel.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
    }
}
