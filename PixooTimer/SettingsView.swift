//
//  SettingsView.swift
//  PixooTimer
//
//  Created by Jason Elgin on 1/8/26.
//

import SwiftUI
import AppKit

struct SettingsView: View {
    @AppStorage("pixooIP") private var ipAddress: String = ""
    @AppStorage("completionSound") private var selectedSound: String = "Glass"
    @AppStorage(TimerSettings.Key.alwaysShowDesktopTimer) private var alwaysShowDesktopTimer: Bool = false
    @AppStorage(TimerSettings.Key.showTimeLeftLine) private var showTimeLeftLine: Bool = true
    @AppStorage(TimerSettings.Key.askForTimerLabel) private var askForTimerLabel: Bool = false
    @AppStorage(TimerSettings.Key.showLabelOnHover) private var showLabelOnHover: Bool = true
    @AppStorage(TimerSettings.Key.showLabelOnCompletion) private var showLabelOnCompletion: Bool = true
    @State private var testStatus: TestStatus = .idle
    @State private var isTesting: Bool = false

    let pixooClient: PixooClient

    private let systemSounds = ["Glass", "Ping", "Hero", "Submarine", "Funk",
                                "Sosumi", "Basso", "Blow", "Bottle", "Frog",
                                "Morse", "Pop", "Purr", "Tink"]

    enum TestStatus {
        case idle
        case testing
        case success
        case failure
    }

    var body: some View {
        Form {
            Section {
                TextField("Pixoo IP Address", text: $ipAddress)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: ipAddress) { _, newValue in
                        pixooClient.ipAddress = newValue
                        testStatus = .idle
                    }

                HStack {
                    Button("Test Connection") {
                        testConnection()
                    }
                    .disabled(ipAddress.isEmpty || isTesting)

                    Spacer()

                    statusIndicator
                }
            } header: {
                Text("Pixoo Device")
            } footer: {
                Text("Enter the IP address of your Pixoo 64. You can find this in the Divoom app settings.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section {
                Toggle("Show time left as a line around the edge", isOn: $showTimeLeftLine)

                Toggle("Always show desktop timer", isOn: $alwaysShowDesktopTimer)

                Picker("Completion Sound", selection: $selectedSound) {
                    ForEach(systemSounds, id: \.self) { sound in
                        Text(sound).tag(sound)
                    }
                }

                Button("Preview") {
                    playSound(selectedSound)
                }
            } header: {
                Text("Timer")
            } footer: {
                Text("The line goes around the art, on the TV and the Pixoo. The minutes always show.\n\nThe TV window pops up for a timer when the Pixoo is unavailable. “Always show desktop timer” has it pop up even while the Pixoo is showing the timer.\n\nThe sound plays when a timer completes without the Pixoo.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section {
                Toggle("Ask what the timer is for", isOn: $askForTimerLabel)
                Toggle("Show label when hovering the timer", isOn: $showLabelOnHover)
                Toggle("Show label when the timer ends", isOn: $showLabelOnCompletion)
            } header: {
                Text("Timer Labels")
            } footer: {
                Text("With the first option off, label a single timer from the menu's “Start with Label…”.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 340, height: 755)
        .padding()
    }

    @ViewBuilder
    private var statusIndicator: some View {
        switch testStatus {
        case .idle:
            EmptyView()
        case .testing:
            ProgressView()
                .scaleEffect(0.7)
        case .success:
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
                Text("Connected")
                    .font(.caption)
                    .foregroundColor(.green)
            }
        case .failure:
            HStack(spacing: 4) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(.red)
                Text("Failed")
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }
    }

    private func testConnection() {
        isTesting = true
        testStatus = .testing

        Task {
            let success = await pixooClient.testConnection()
            await MainActor.run {
                testStatus = success ? .success : .failure
                isTesting = false
            }
        }
    }

    private func playSound(_ name: String) {
        if let sound = NSSound(named: NSSound.Name(name)) {
            sound.play()
        }
    }
}

#Preview {
    SettingsView(pixooClient: PixooClient())
}
