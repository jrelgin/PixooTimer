//
//  ArtPlayer.swift
//  PixooTimer
//

import Foundation
import Combine

/// Art mode: plays pixel art, one piece a minute, on the Pixoo, on the Mac's TV
/// window or on both. Mostly pieces you've saved, with something new every third one.
///
/// The timer always wins the display. It calls `suspend()` before it draws and
/// `resume()` when it's done.
@MainActor
final class ArtPlayer: ObservableObject {
    /// Whether art is turned on for the Pixoo. The TV is turned on separately.
    @Published private(set) var isOn = false
    @Published private(set) var tvIsOn = false
    @Published private(set) var isSuspended = false
    /// What's on the screens now.
    @Published private(set) var showing: LoadedArt?
    /// Why something isn't playing, in words for the menu.
    @Published private(set) var problem: String?
    @Published private var taste = ArtTaste.load()

    private static let isOnKey = "artModeOn"
    private static let secondsPerPiece = 60.0
    private static let secondsBeforeRetry = 30.0
    private static let savedBetweenFinds = 2

    private let client: PixooClient
    private let gallery: DivoomGallery
    private let scout: ArtScout
    private var savedSinceFind = 0

    private var loop: Task<Void, Never>?
    private var isLooping = false
    private var interrupt: (() -> Void)?
    private var nextUp: Task<LoadedArt?, Never>?
    private var skipRequested = false
    private var isShuttingDown = false

    /// The piece whose turn it is. It's kept until it has had its minute, so a
    /// timer, a closed TV or a missing Pixoo can't lose a piece you haven't seen.
    private var playing: LoadedArt?

    private var pixooHasArt = false
    /// When to try the Pixoo again after it didn't answer.
    private var pixooRetry = Date.distantPast

    /// The channel under the art, to go back to when art mode ends. The Pixoo
    /// keeps reporting it while art is showing, so a different answer means
    /// someone changed the channel by hand.
    private var channel: Int?

    init(client: PixooClient) {
        self.client = client
        gallery = DivoomGallery()
        scout = ArtScout(gallery: gallery)
        if UserDefaults.standard.bool(forKey: Self.isOnKey) {
            start()
        }
    }

    // MARK: - Controls

    var current: ArtPiece? {
        showing?.piece
    }

    var isCurrentLoved: Bool {
        current.map(taste.isSaved) ?? false
    }

    /// Whether there's anything to play art on.
    var hasScreen: Bool {
        isOn || tvIsOn
    }

    /// Turns art on for the Pixoo.
    func start() {
        setOn(true)
        pixooRetry = .distantPast
        screensChanged()
    }

    /// Turns art off on the Pixoo. The TV carries on if it's on.
    func stop() async {
        setOn(false)
        await haltLoop()
        await releasePixoo()
        screensChanged()
    }

    func setTV(on: Bool) {
        guard tvIsOn != on else { return }
        tvIsOn = on
        screensChanged()
    }

    func toggleLove() {
        guard let showing else { return }
        taste.toggleSaved(showing.piece, look: showing.look)
        taste.saveAnswers()
    }

    func skip() {
        guard let showing, !skipRequested else { return }
        taste.skip(showing.piece, look: showing.look)
        taste.saveAnswers()
        skipRequested = true
        interrupt?()
    }

    // MARK: - Sharing the display

    /// Stops drawing so the timer can take over, and returns once nothing more
    /// will be sent. The result is whether the Pixoo was showing art until now.
    func suspend() async -> Bool {
        let pixooHadArt = pixooHasArt
        pixooHasArt = false
        isSuspended = true
        await haltLoop()
        return pixooHadArt
    }

    func resume() {
        isSuspended = false
        startLoop()
    }

    /// For quitting: puts the Pixoo back but remembers that art was on.
    func shutDown() async {
        isShuttingDown = true
        await haltLoop()
        await releasePixoo()
    }

    // MARK: - Loop

    private func setOn(_ on: Bool) {
        isOn = on
        UserDefaults.standard.set(on, forKey: Self.isOnKey)
    }

    private func startLoop() {
        guard hasScreen, !isSuspended, !isShuttingDown else { return }
        let previous = loop
        previous?.cancel()
        isLooping = true
        loop = Task {
            // Two loops must never draw at once.
            await previous?.value
            await run()
        }
    }

    private func haltLoop() async {
        isLooping = false
        loop?.cancel()
        await loop?.value
    }

    /// Picks up a screen turning on or off without starting the piece over.
    private func screensChanged() {
        if isLooping {
            interrupt?()
        } else {
            startLoop()
        }
    }

    private func releasePixoo() async {
        // While a timer is up, going back to the channel is the timer's job.
        if let channel, !isSuspended {
            try? await client.setChannel(channel)
        }
        forgetPixoo()
        if !hasScreen { showing = nil }
    }

    private func forgetPixoo() {
        channel = nil
        pixooHasArt = false
        problem = nil
    }

    private func run() async {
        while !Task.isCancelled, hasScreen {
            skipRequested = false

            // Nothing is fetched until there's somewhere to show it.
            if !tvIsOn {
                guard await pixooIsReady() else {
                    await pause(until: pixooRetry)
                    continue
                }
            }

            if playing == nil { playing = await takeNextUp() }
            guard !Task.isCancelled else { return }
            guard let next = playing else {
                problem = "Can't load art right now"
                await pause(until: .now + Self.secondsBeforeRetry)
                continue
            }
            if await play(next) { playing = nil }
        }

        guard !Task.isCancelled else { return }
        isLooping = false
        showing = nil
        problem = nil
    }

    /// Puts a piece on every screen that's on, including one that turns on along
    /// the way. Returns true once the piece has had its minute or was skipped, and
    /// false if it still has to be shown.
    private func play(_ next: LoadedArt) async -> Bool {
        var isUp = false
        var isOnPixoo = false
        var end = Date.distantPast

        while !Task.isCancelled {
            if skipRequested, isUp { return true }

            if tvIsOn, !isUp {
                show(next)
                isUp = true
                end = .now + Self.secondsPerPiece
                if !isOn { problem = nil }
            }

            if isOn, !isOnPixoo, .now >= pixooRetry {
                guard await pixooIsReady() else { continue }
                if !isUp {
                    show(next)
                    isUp = true
                }
                do {
                    guard try await draw(next.art) else { continue }
                    isOnPixoo = true
                    problem = nil
                    end = .now + Self.secondsPerPiece
                } catch {
                    pixooFailed(error)
                }
                continue
            }

            guard tvIsOn || isOnPixoo else { return false }
            guard end > .now else { return true }
            await pause(until: isOn && !isOnPixoo ? min(end, pixooRetry) : end)
        }
        return false
    }

    private func show(_ next: LoadedArt) {
        showing = next
        // A skip from before this moment was about the last piece.
        skipRequested = false
        taste.markShown(next.piece)
        taste.saveShown()
        prepareNextUp()
    }

    /// Waits, unless it's interrupted.
    private func pause(until date: Date) async {
        let seconds = date.timeIntervalSinceNow
        guard seconds > 0 else { return }
        try? await interruptible { try await Task.sleep(for: .seconds(seconds)) }
    }

    /// Does something that a skip, a screen turning on or off, or the loop being
    /// stopped can cut short.
    private func interruptible<Value: Sendable>(
        _ work: @escaping @MainActor () async throws -> Value
    ) async throws -> Value {
        let task = Task { try await work() }
        interrupt = { task.cancel() }
        defer { interrupt = nil }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    // MARK: - Drawing on the Pixoo

    /// Whether the Pixoo answers and is still ours to draw on.
    private func pixooIsReady() async -> Bool {
        guard isOn, .now >= pixooRetry else { return false }
        do {
            let client = client
            let reported = try await interruptible { try await client.getCurrentChannel() }
            if let channel, channel != reported {
                // Someone picked another channel, so leave it to them.
                setOn(false)
                forgetPixoo()
                return false
            }
            channel = reported
            return true
        } catch {
            pixooFailed(error)
            return false
        }
    }

    private func pixooFailed(_ error: Error) {
        let wasInterrupted = error is CancellationError || (error as? URLError)?.code == .cancelled
        guard !wasInterrupted, !Task.isCancelled else { return }
        pixooHasArt = false
        problem = Self.explain(error)
        pixooRetry = .now + Self.secondsBeforeRetry
    }

    /// Uploads a piece. Returns false if it was cut short.
    private func draw(_ art: PixelArt) async throws -> Bool {
        let client = client
        pixooHasArt = true
        try await client.resetAnimationId()
        for (index, frame) in art.frames.enumerated() {
            guard !Task.isCancelled, !skipRequested else { return false }
            // In its own task so that stopping waits for this frame to land. If
            // the request were cancelled instead, the Pixoo could still draw it
            // over whatever comes next.
            try await Task {
                try await client.sendFrame(
                    frame,
                    index: index,
                    of: art.frames.count,
                    milliseconds: art.frameMilliseconds
                )
            }.value
        }
        return true
    }

    // MARK: - Choosing and loading

    /// Fetches the next piece while the current one is showing.
    private func prepareNextUp() {
        guard nextUp == nil else { return }
        nextUp = Task { await pickAndLoad() }
    }

    private func takeNextUp() async -> LoadedArt? {
        if let prepared = nextUp {
            nextUp = nil
            // Passing on the cancellation keeps a slow download from holding up
            // a timer that's waiting for the display.
            let next = await withTaskCancellationHandler {
                await prepared.value
            } onCancel: {
                prepared.cancel()
            }
            if let next { return next }
        }
        return await pickAndLoad()
    }

    private func pickAndLoad() async -> LoadedArt? {
        let hasSaved = !taste.savedPieces.isEmpty
        await scout.prepare(for: taste)
        if savedSinceFind >= Self.savedBetweenFinds || !hasSaved,
           let find = await scout.next(waiting: !hasSaved) {
            savedSinceFind = 0
            return find
        }

        // A few tries, so one broken file doesn't stop the show.
        for _ in 0..<5 {
            var rng = SystemRandomNumberGenerator()
            guard !Task.isCancelled,
                  let piece = taste.pickSaved(using: &rng),
                  let look = taste.look(of: piece)
            else { return nil }
            if let data = try? await gallery.loadSavedImage(for: piece),
               let art = try? await PixelArtDecoder.decode(data) {
                savedSinceFind += 1
                return LoadedArt(piece: piece, art: art, look: look)
            }
        }
        return nil
    }

    private static func explain(_ error: Error) -> String {
        if case PixooError.noIPConfigured = error {
            "Add your Pixoo's IP address in Settings"
        } else {
            "The Pixoo didn't respond"
        }
    }
}
