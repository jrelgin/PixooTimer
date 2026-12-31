//
//  TimerClock.swift
//  PixooTimer
//

import Foundation

/// When a running timer ends and how long it is, which is all that's needed to work
/// out what every screen should say.
nonisolated struct TimerClock: Equatable, Sendable {
    static let minute: TimeInterval = 60

    let minutes: Int
    let end: Date

    init(minutes: Int, startingAt start: Date = .now) {
        self.minutes = minutes
        end = start + Double(minutes) * Self.minute
    }

    /// Rounded up, so a timer starts on its full number and ends on zero.
    func minutesLeft(at date: Date = .now) -> Int {
        max(0, Int((end.timeIntervalSince(date) / Self.minute).rounded(.up)))
    }

    /// From 0 at the start to 1 at the end.
    func progress(at date: Date = .now) -> Double {
        guard minutes > 0 else { return 1 }
        return max(0, min(1, 1 - end.timeIntervalSince(date) / (Double(minutes) * Self.minute)))
    }

    /// When the number of minutes left next goes down.
    func nextChange(after date: Date = .now) -> Date {
        end - Double(minutesLeft(at: date) - 1) * Self.minute
    }
}
