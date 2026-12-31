//
//  TVWindow.swift
//  PixooTimer
//
//  Created by Jason Elgin on 1/8/26.
//

import AppKit
import SwiftUI

/// Reports hover in and out for the whole window.
///
/// SwiftUI's `.onHover` installs a tracking area that only fires while the app
/// is active; the TV is meant to be hovered *while you work in something else*,
/// so the tracking area is installed here with `.activeAlways`.
@MainActor
private final class HoverTrackingView: NSView {
    var onHoverChange: ((Bool) -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas {
            removeTrackingArea(area)
        }
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self
        ))
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChange?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChange?(false)
    }
}

/// Lets a button work on the first click, since the TV never becomes the active
/// window.
private final class FirstClickHostingView: NSHostingView<TVView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The TV's floating window: just the picture, which you can drag and resize.
///
/// It's a panel that never takes the keyboard, so saving a piece doesn't pull you
/// out of what you're typing in.
@MainActor
final class TVWindow: NSObject, NSWindowDelegate {
    private static let frameKey = "tvFrame"
    /// Where the timer window was before it became the TV.
    private static let oldFrameKey = "fallbackWindowPosition"

    private static let usualSide: CGFloat = 256
    private static let largestSide: CGFloat = 768
    /// Art is 64 pixels wide, so only multiples of that keep every pixel the same size.
    private static let step: CGFloat = 64
    private static let smallestSide = step * 2

    private let panel: NSPanel

    init(tv: TV) {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.usualSide, height: Self.usualSide),
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init()

        let container = HoverTrackingView(frame: NSRect(origin: .zero, size: panel.frame.size))
        container.onHoverChange = { [weak tv] in tv?.isHovering = $0 }
        let hostingView = FirstClickHostingView(rootView: TVView(tv: tv, artPlayer: tv.artPlayer))
        // The window decides the size, not the view.
        hostingView.sizingOptions = []
        hostingView.frame = container.bounds
        hostingView.autoresizingMask = [.width, .height]
        container.addSubview(hostingView)

        panel.contentView = container
        panel.title = "TV"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary]
        panel.contentAspectRatio = NSSize(width: 1, height: 1)

        restoreFrame()
        // From here on, moves and resizes are saved.
        panel.delegate = self

        // Displays can change while the app is running
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.ensureOnScreen()
            }
        }
    }

    func show() {
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }

    // MARK: - Size and position

    private func restoreFrame() {
        let defaults = UserDefaults.standard
        // Only if it still lands on a real screen. Display arrangements change
        // (monitor moved to the other side, laptop undocked), which can strand the
        // saved position in dead space where the window is invisible and unreachable.
        if let saved = defaults.string(forKey: Self.frameKey).map(NSRectFromString),
           isSufficientlyVisible(saved) {
            panel.setFrame(NSRect(origin: saved.origin, size: Self.snapped(saved.size)), display: false)
        } else if let old = defaults.string(forKey: Self.oldFrameKey).map(NSRectFromString),
                  let screen = NSScreen.screens.first(where: { $0.visibleFrame.intersects(old) }) {
            // The TV is bigger than the timer was, so keep all of it on the screen.
            let area = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(
                x: max(area.minX, min(old.minX, area.maxX - panel.frame.width)),
                y: max(area.minY, min(old.minY, area.maxY - panel.frame.height))
            ))
        } else {
            positionBottomRight()
        }
    }

    /// A restored frame is only usable if a meaningful part of it is on a screen.
    /// Requiring half the window keeps a slightly-clipped position (which the user
    /// chose) while rejecting one that is effectively invisible.
    private func isSufficientlyVisible(_ frame: NSRect) -> Bool {
        guard !frame.isEmpty else { return false }
        let required = frame.width * frame.height * 0.5
        return NSScreen.screens.contains { screen in
            let overlap = screen.visibleFrame.intersection(frame)
            return !overlap.isNull && overlap.width * overlap.height >= required
        }
    }

    /// Pull the window back to a visible spot if the screen layout stranded it.
    private func ensureOnScreen() {
        guard !isSufficientlyVisible(panel.frame) else { return }
        positionBottomRight()
    }

    private func positionBottomRight() {
        guard let area = NSScreen.main?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: area.maxX - panel.frame.width - 20, y: area.minY + 20))
    }

    private static func snapped(_ size: NSSize) -> NSSize {
        let steps = (max(size.width, size.height) / step).rounded()
        let side = max(smallestSide, min(steps * step, largestSide))
        return NSSize(width: side, height: side)
    }

    private func saveFrame() {
        UserDefaults.standard.set(NSStringFromRect(panel.frame), forKey: Self.frameKey)
    }

    // MARK: - NSWindowDelegate

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        Self.snapped(frameSize)
    }

    func windowDidResize(_ notification: Notification) {
        saveFrame()
    }

    func windowDidMove(_ notification: Notification) {
        saveFrame()
    }
}
