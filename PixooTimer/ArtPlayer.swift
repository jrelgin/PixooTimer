//
//  ArtPlayer.swift
//  PixooTimer
//

import Foundation
import Combine

/// Art mode: plays pixel art, one piece a minute, on the Pixoo, on the Mac's TV
/// window or on both. Mostly pieces you've saved, with something new every third one.
///
/// Art keeps playing while a timer runs. The TV puts the timer on top by itself, but
/// the Pixoo can't, so here it's drawn into every frame that's sent there. The alarm
/// at the end is the one time the Pixoo is handed over, with `holdPixoo()`.
@MainActor
final class ArtPlayer: ObservableObject {
    /// Whether art is turned on for the Pixoo. The TV is turned on separately.
    @Published private(set) var isOn = false
    @Published private(set) var tvIsOn = false
    /// What's on the screens now.
    @Published private(set) var showing: LoadedArt?
    /// Why something isn't playing, in words for the menu.
    @Published private(set) var problem: String?
    @Published private var taste = ArtTaste.load()

    private static let isOnKey = "artModeOn"
    private static let secondsPerPiece = 60.0
    private static let secondsBeforeRetry = 30.0
    private static let savedBetweenFinds = 2
    /// Longer animations than this take long enough to send that a still goes first.
    private static let framesWithoutStill = 3

    private let client: PixooClient
    private let gallery: DivoomGallery
    private let scout: ArtScout
    private var savedSinceFind = 0

    private var loop: Task<Void, Never>?
    private var isLooping = false
    private var interrupt: (() -> Void)?
    private var nextUp: Task<LoadedArt?, Never>?
    /// What `nextUp` came back with, for a timer that wants to send it early.
    private var readyNext: LoadedArt?
    private var skipRequested = false
    private var isShuttingDown = false

    /// The piece whose turn it is. It's kept until it has had its minute, so a
    /// timer, a closed TV or a missing Pixoo can't lose a piece you haven't seen.
    private var playing: LoadedArt?
    private var turnEnds = Date.distantPast

    private var timer: TimerClock?
    private var pixooIsHeld = false
    /// The alarm is still on the Pixoo and has to be replaced quickly.
    private var alarmIsUp = false

    private(set) var pixooHasArt = false
    private var onPixoo: PixooPicture?
    /// Measured as frames are sent, to know when to start sending the next piece.
    private var secondsPerFrame = 0.3
    /// When to try the Pixoo again after it didn't answer.
    private var pixooRetry = Date.distantPast

    /// The channel under the art, to go back to when art mode ends. The Pixoo
    /// keeps reporting it while art is showing, so a different answer means
    /// someone changed the channel by hand.
    private(set) var channel: Int?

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

    // MARK: - Timer

    /// Puts a timer on the art, or takes it off. It also ends `holdPixoo()`.
    func setTimer(_ clock: TimerClock?) {
        timer = clock
        if let clock { turnEnds = clock.nextChange() }
        if clock == nil, !isOn { channel = nil }
        if pixooIsHeld {
            pixooIsHeld = false
            alarmIsUp = true
        }
        screensChanged()
    }

    /// Stops drawing on the Pixoo so the alarm can go there, and returns once nothing
    /// more will be sent. The TV keeps playing.
    func holdPixoo() async {
        pixooIsHeld = true
        onPixoo = nil
        await haltLoop()
        onPixoo = nil
        startLoop()
    }

    var pixooHasTimer: Bool {
        onPixoo?.mark != nil
    }

    /// Whether the Pixoo failed to answer the last time it was tried.
    var pixooIsMissing: Bool {
        isOn && !pixooHasArt && pixooRetry > .now
    }

    /// Tries the Pixoo again now, because it just answered someone else.
    func pixooAnswered() {
        guard isOn, pixooRetry > .now else { return }
        pixooRetry = .distantPast
        screensChanged()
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

    private var canPlay: Bool {
        tvIsOn || (isOn && !pixooIsHeld)
    }

    private func startLoop() {
        guard canPlay, !isShuttingDown else { return }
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
        // While a timer is running it takes the Pixoo over, and goes back to the
        // channel when it ends.
        if timer == nil || isShuttingDown {
            if let channel { try? await client.setChannel(channel) }
            channel = nil
        }
        forgetPixoo()
        if !hasScreen { showing = nil }
    }

    private func forgetPixoo() {
        onPixoo = nil
        pixooHasArt = false
        problem = nil
    }

    private func run() async {
        while !Task.isCancelled, canPlay {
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
        guard !hasScreen else { return }
        showing = nil
        problem = nil
    }

    /// Puts a piece on every screen that's on, including one that turns on along
    /// the way. Returns true once the piece has had its minute or was skipped, and
    /// false if it still has to be shown.
    private func play(_ next: LoadedArt) async -> Bool {
        var isUp = false

        while !Task.isCancelled {
            if skipRequested, isUp { return true }

            // With a timer, the Pixoo may have been sent this piece already.
            if !isUp, tvIsOn || onPixoo?.art.piece.id == next.piece.id {
                putUp(next)
                isUp = true
                if !isOn { problem = nil }
            }

            if let timer, timer.end <= .now {
                // The alarm is next, and then the timer is taken off.
                await pause(until: .now + 1)
                continue
            }
            if isUp, turnEnds <= .now { return true }

            if isOn, !pixooIsHeld, pixooRetry <= .now, let picture = pictureToSend(during: next) {
                guard await pixooIsReady() else { continue }
                if !isUp {
                    putUp(next)
                    isUp = true
                }
                do {
                    guard try await draw(picture) else { continue }
                    problem = nil
                    if timer == nil {
                        turnEnds = .now + Self.secondsPerPiece
                    } else if let change = picture.showAt, picture.art.piece.id == next.piece.id {
                        // It's staying for the new minute too.
                        turnEnds = max(turnEnds, change + TimerClock.minute)
                    }
                } catch {
                    pixooFailed(error)
                }
                continue
            }

            let isOnPixoo = onPixoo?.art.piece.id == next.piece.id
            guard tvIsOn || isOnPixoo else { return false }
            await pause(until: nextMoment(during: next, isOnPixoo: isOnPixoo))
        }
        return false
    }

    private func putUp(_ next: LoadedArt) {
        // With a timer, the loop can start over in the middle of a piece's turn.
        let isSameTurn = showing?.piece.id == next.piece.id && (timer != nil || alarmIsUp)
        show(next)
        guard !isSameTurn else { return }
        if let timer {
            // Pieces change along with the number, so the Pixoo only has to load
            // once. One that comes up late in a minute stays for the next one too.
            let change = timer.nextChange()
            let isLate = change.timeIntervalSinceNow < TimerClock.minute / 2
            turnEnds = isLate ? change + TimerClock.minute : change
        } else {
            turnEnds = .now + Self.secondsPerPiece
        }
    }

    /// When there's next something to do.
    private func nextMoment(during current: LoadedArt, isOnPixoo: Bool) -> Date {
        var moments = [turnEnds]
        if isOn, !pixooIsHeld {
            if !isOnPixoo { moments.append(pixooRetry) }
            if let timer {
                let change = timer.nextChange()
                moments.append(change)
                moments.append(change - headStart(for: nextMinute(after: current, change: change).art))
            }
        }
        return moments.filter { $0 > .now }.min() ?? .now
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
                // Someone picked another channel, so leave it to them. A timer goes
                // back to that one when it ends.
                setOn(false)
                forgetPixoo()
                self.channel = timer == nil ? nil : reported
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
        onPixoo = nil
        problem = Self.explain(error)
        pixooRetry = .now + Self.secondsBeforeRetry
    }

    /// Something to put on the Pixoo: a piece, or just its first frame, with or
    /// without a timer on it.
    private struct PixooPicture {
        let art: LoadedArt
        let mark: TimerMark?
        let isWhole: Bool
        /// When it should appear, if that's later than as soon as possible.
        var showAt: Date?

        var frames: ArraySlice<Data> {
            art.art.frames.prefix(isWhole ? art.art.frames.count : 1)
        }
    }

    private struct TimerMark {
        let minutes: Int
        /// How much of the line is left, from 1 down to 0. Nil when it's turned off.
        let left: Double?

        init(minutes: Int, of clock: TimerClock) {
            self.minutes = minutes
            left = TimerSettings.showTimeLeftLine && clock.minutes > 0
                ? Double(minutes) / Double(clock.minutes)
                : nil
        }

        /// Turning the line on or off isn't worth sending a piece again for. It
        /// changes along with the number.
        func says(_ other: TimerMark) -> Bool {
            minutes == other.minutes && (left == nil || other.left == nil || left == other.left)
        }
    }

    /// What the Pixoo should be sent now, or nil if it has what it needs.
    private func pictureToSend(during current: LoadedArt) -> PixooPicture? {
        let isLong = current.art.frames.count > Self.framesWithoutStill
        let isThere = onPixoo?.art.piece.id == current.piece.id

        guard let timer else {
            if alarmIsUp, isLong { return PixooPicture(art: current, mark: nil, isWhole: false) }
            guard let onPixoo, isThere, onPixoo.isWhole, onPixoo.mark == nil else {
                return PixooPicture(art: current, mark: nil, isWhole: true)
            }
            return nil
        }

        let minutes = timer.minutesLeft()
        let mark = TimerMark(minutes: minutes, of: timer)
        guard let onPixoo, isThere, onPixoo.mark?.says(mark) == true else {
            // The number can't wait for a whole animation.
            return PixooPicture(art: current, mark: mark, isWhole: !isLong)
        }

        let change = timer.nextChange()
        if !onPixoo.isWhole, .now + sendingTime(for: current.art) < change {
            return PixooPicture(art: current, mark: mark, isWhole: true)
        }

        // The last change is the alarm, which isn't art. Before the others, the next
        // picture is sent early so that it's there on time.
        guard change < timer.end else { return nil }
        let next = nextMinute(after: current, change: change)
        guard change - headStart(for: next.art) <= .now,
              .now + sendingTime(for: next.art) < change + 1
        else { return nil }
        return PixooPicture(
            art: next,
            mark: TimerMark(minutes: minutes - 1, of: timer),
            isWhole: true,
            showAt: change
        )
    }

    /// The piece to show once the number changes.
    private func nextMinute(after current: LoadedArt, change: Date) -> LoadedArt {
        turnEnds > change ? current : readyNext ?? current
    }

    private func sendingTime(for art: PixelArt) -> TimeInterval {
        Double(art.frames.count + 1) * secondsPerFrame
    }

    private func headStart(for art: PixelArt) -> TimeInterval {
        sendingTime(for: art) * 1.2 + 0.5
    }

    /// Sends a picture. Returns false if it was cut short.
    private func draw(_ picture: PixooPicture) async throws -> Bool {
        let client = client
        let clock = timer
        let frames = picture.frames
        // Past this the number is wrong, and starting over with a still is quicker.
        let deadline = clock.map { (picture.showAt ?? $0.nextChange()) + 1 }

        func isWanted(framesLeft: Int) -> Bool {
            guard !Task.isCancelled, !skipRequested, timer == clock else { return false }
            guard let deadline else { return true }
            return .now + Double(framesLeft) * secondsPerFrame < deadline
        }

        pixooHasArt = true
        try await client.resetAnimationId()
        for (index, frame) in frames.enumerated() {
            let framesLeft = frames.count - index
            // The Pixoo starts an animation when its last frame arrives.
            if framesLeft == 1, let showAt = picture.showAt {
                while showAt > .now, isWanted(framesLeft: 1) { await pause(until: showAt) }
            }
            guard isWanted(framesLeft: framesLeft) else { return false }

            let stamped = picture.mark.map {
                TimerStamp.draw(minutes: $0.minutes, left: $0.left, on: frame)
            } ?? frame
            let sent = Date.now
            // In its own task so that stopping waits for this frame to land. If
            // the request were cancelled instead, the Pixoo could still draw it
            // over whatever comes next.
            try await Task {
                try await client.sendFrame(
                    stamped,
                    index: index,
                    of: frames.count,
                    milliseconds: picture.art.art.frameMilliseconds
                )
            }.value
            secondsPerFrame += (Date.now.timeIntervalSince(sent) - secondsPerFrame) * 0.2
        }
        onPixoo = picture
        alarmIsUp = false
        return true
    }

    // MARK: - Choosing and loading

    /// Fetches the next piece while the current one is showing.
    private func prepareNextUp() {
        guard nextUp == nil else { return }
        nextUp = Task {
            let next = await pickAndLoad()
            readyNext = next
            if timer != nil { interrupt?() }
            return next
        }
    }

    private func takeNextUp() async -> LoadedArt? {
        if let prepared = nextUp {
            // Passing on the cancellation keeps a slow download from holding up
            // an alarm that's waiting for the Pixoo.
            let next = await withTaskCancellationHandler {
                await prepared.value
            } onCancel: {
                prepared.cancel()
            }
            nextUp = nil
            readyNext = nil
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
