//
//  TimerSettings.swift
//  PixooTimer
//

import Foundation

/// One home for the preferences that the menu, the timer and Settings all read.
/// Keeping the keys here (instead of string literals at each call site) is what
/// stops `@AppStorage` in a view and `UserDefaults` in the timer from drifting apart.
enum TimerSettings {
    enum Key {
        static let alwaysShowDesktopTimer = "alwaysShowDesktopTimer"
        static let showTimeLeftLine = "showTimeLeftLine"
        static let askForTimerLabel = "askForTimerLabel"
        static let showLabelOnHover = "showLabelOnHover"
        static let showLabelOnCompletion = "showLabelOnCompletion"
        static let recentLabels = "recentTimerLabels"
    }

    /// Defaults are registered rather than hardcoded at each read so that the
    /// "on unless turned off" toggles behave correctly on first launch.
    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            Key.alwaysShowDesktopTimer: false,
            Key.showTimeLeftLine: true,
            Key.askForTimerLabel: false,
            Key.showLabelOnHover: true,
            Key.showLabelOnCompletion: true
        ])
    }

    static var alwaysShowDesktopTimer: Bool {
        UserDefaults.standard.bool(forKey: Key.alwaysShowDesktopTimer)
    }

    static var showTimeLeftLine: Bool {
        UserDefaults.standard.bool(forKey: Key.showTimeLeftLine)
    }

    static var askForTimerLabel: Bool {
        UserDefaults.standard.bool(forKey: Key.askForTimerLabel)
    }

    static var showLabelOnHover: Bool {
        UserDefaults.standard.bool(forKey: Key.showLabelOnHover)
    }

    static var showLabelOnCompletion: Bool {
        UserDefaults.standard.bool(forKey: Key.showLabelOnCompletion)
    }

    // MARK: - Labels

    /// Longest label worth keeping: the hover band and the completion card both
    /// stop being readable well before this, and the extra text helps nobody.
    static let maxLabelLength = 60

    /// Trims, collapses whitespace and caps the length. Returns nil for a label
    /// that carries no information, so "no label" is one value everywhere.
    static func normalizedLabel(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let collapsed = raw
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        return String(collapsed.prefix(maxLabelLength))
    }

    // MARK: - Recent labels

    static let maxRecentLabels = 3

    /// Most recent first. Offered as one-tap suggestions in the label prompt —
    /// timers tend to repeat, so retyping "Deep work" every time is wasted effort.
    static var recentLabels: [String] {
        UserDefaults.standard.stringArray(forKey: Key.recentLabels) ?? []
    }

    static func rememberLabel(_ label: String) {
        guard let normalized = normalizedLabel(label) else { return }
        var labels = recentLabels.filter { $0.caseInsensitiveCompare(normalized) != .orderedSame }
        labels.insert(normalized, at: 0)
        UserDefaults.standard.set(Array(labels.prefix(maxRecentLabels)), forKey: Key.recentLabels)
    }
}
