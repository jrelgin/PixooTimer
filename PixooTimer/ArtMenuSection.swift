//
//  ArtMenuSection.swift
//  PixooTimer
//

import SwiftUI

/// The art part of the menu: what's showing, who made it, how it lands, and which
/// screens it's on.
struct ArtMenuSection: View {
    @ObservedObject var artPlayer: ArtPlayer
    @ObservedObject var tv: TV
    @Environment(\.openURL) private var openURL

    var body: some View {
        if artPlayer.hasScreen {
            if let status {
                Button(status) {}
                    .disabled(true)
            }

            if let piece = artPlayer.current {
                // Opens the artwork's page, for art that has one.
                Button("\(shortened(piece.title)) by \(shortened(piece.artistName))") {
                    if let page = piece.pageURL { openURL(page) }
                }
                .disabled(piece.pageURL == nil)

                Button(artPlayer.isCurrentLoved ? "♥ Loved" : "♡ Love") {
                    artPlayer.toggleLove()
                }

                if !artPlayer.isSuspended {
                    Button("Skip") {
                        artPlayer.skip()
                    }
                }
            }

            Divider()
        }

        if tv.isOpen {
            Button("Close TV") { tv.close() }
        } else {
            // A timer may have popped it up already.
            Button(tv.isVisible ? "Keep TV Open" : "Open TV") { tv.open() }
        }

        if artPlayer.isOn {
            Button("Stop Art on Pixoo") {
                Task { await artPlayer.stop() }
            }
        } else {
            Button("Play Art on Pixoo") {
                artPlayer.start()
            }
        }
    }

    private var status: String? {
        if artPlayer.isSuspended { return "Art resumes after the timer" }
        if let problem = artPlayer.problem { return problem }
        return artPlayer.current == nil ? "Loading art…" : nil
    }

    private func shortened(_ text: String) -> String {
        text.count > 28 ? text.prefix(27) + "…" : text
    }
}
