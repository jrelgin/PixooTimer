//
//  PixooTimerApp.swift
//  PixooTimer
//
//  Created by Jason Elgin on 1/8/26.
//

import SwiftUI
import UserNotifications

@main
struct PixooTimerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var timerManager: TimerManager
    @StateObject private var artPlayer: ArtPlayer
    @StateObject private var tv: TV

    init() {
        // Before any view reads a preference, so "on unless turned off" toggles
        // start out on.
        TimerSettings.registerDefaults()

        let artPlayer = ArtPlayer(client: PixooClient.shared)
        let tv = TV(artPlayer: artPlayer)
        _artPlayer = StateObject(wrappedValue: artPlayer)
        _tv = StateObject(wrappedValue: tv)
        _timerManager = StateObject(
            wrappedValue: TimerManager(pixooClient: PixooClient.shared, artPlayer: artPlayer, tv: tv)
        )
    }

    var body: some Scene {
        MenuBarExtra(
            timerManager.isRunning ? "\(timerManager.minutesRemaining)" : "Timer",
            systemImage: timerManager.isRunning ? "timer.circle.fill" : "timer"
        ) {
            TimerMenuView(timerManager: timerManager, artPlayer: artPlayer, tv: tv)
        }

        Window("Settings", id: "settings") {
            SettingsView(pixooClient: PixooClient.shared)
        }
        .windowResizability(.contentSize)
    }
}

// MARK: - App Delegate for Notifications

class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        setupNotifications()
    }

    private func setupNotifications() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        // Request permission
        center.requestAuthorization(options: [.alert, .badge]) { granted, error in
            if granted {
                self.registerNotificationCategory()
            }
        }
    }

    private func registerNotificationCategory() {
        let fiveMin = UNNotificationAction(
            identifier: "START_5",
            title: "5 min",
            options: .foreground
        )
        let tenMin = UNNotificationAction(
            identifier: "START_10",
            title: "10 min",
            options: .foreground
        )
        let repeatTimer = UNNotificationAction(
            identifier: "REPEAT",
            title: "Repeat",
            options: .foreground
        )
        let dismiss = UNNotificationAction(
            identifier: "DISMISS",
            title: "Dismiss",
            options: .destructive
        )

        let category = UNNotificationCategory(
            identifier: "TIMER_COMPLETE",
            actions: [fiveMin, tenMin, repeatTimer, dismiss],
            intentIdentifiers: []
        )

        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    // Handle notification actions
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let userInfo = response.notification.request.content.userInfo
        var minutes: Int? = nil
        var label: String? = nil

        switch response.actionIdentifier {
        case "START_5":
            minutes = 5
        case "START_10":
            minutes = 10
        case "REPEAT":
            // Repeating a timer repeats what it was for, too.
            minutes = userInfo["duration"] as? Int
            label = userInfo["label"] as? String
        default:
            break
        }

        if let minutes = minutes {
            var payload: [String: Any] = ["minutes": minutes]
            if let label {
                payload["label"] = label
            }
            NotificationCenter.default.post(
                name: .startTimerFromNotification,
                object: nil,
                userInfo: payload
            )
        }
        completionHandler()
    }

    // Show notification even when app is in foreground
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner])
    }
}

// MARK: - Notification Names

extension Notification.Name {
    static let startTimerFromNotification = Notification.Name("startTimerFromNotification")
}
