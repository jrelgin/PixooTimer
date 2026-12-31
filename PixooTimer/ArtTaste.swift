//
//  ArtTaste.swift
//  PixooTimer
//

import Foundation

/// The artworks you've saved and passed on, and which ones have been shown.
///
/// Answers are stored rather than a finished score, so taking one back is exact
/// and the way of learning from them can change later without losing anything.
nonisolated struct ArtTaste {
    struct Answer: Codable {
        let piece: ArtPiece
        let look: ArtLook
        let saved: Bool
    }

    private var answers: [String: Answer]
    /// Oldest first.
    private var shown: [String]

    init(answers: [Answer] = [], shown: [String] = []) {
        self.answers = Dictionary(answers.map { ($0.piece.id, $0) }) { _, last in last }
        self.shown = shown
    }

    // MARK: - Answering

    func isSaved(_ piece: ArtPiece) -> Bool {
        answers[piece.id]?.saved == true
    }

    mutating func toggleSaved(_ piece: ArtPiece, look: ArtLook) {
        answers[piece.id] = isSaved(piece) ? nil : Answer(piece: piece, look: look, saved: true)
    }

    /// Skipping something you saved just means "next", so it doesn't count against it.
    mutating func skip(_ piece: ArtPiece, look: ArtLook) {
        guard !isSaved(piece) else { return }
        answers[piece.id] = Answer(piece: piece, look: look, saved: false)
    }

    mutating func markShown(_ piece: ArtPiece) {
        shown.removeAll { $0 == piece.id }
        shown.append(piece.id)
        shown = shown.suffix(5000)
    }

    // MARK: - Choosing

    var savedPieces: [ArtPiece] {
        answers.values.filter(\.saved).map(\.piece)
    }

    /// Everything that a new find must not be.
    var knownIDs: Set<String> {
        Set(shown).union(answers.keys)
    }

    func look(of piece: ArtPiece) -> ArtLook? {
        answers[piece.id]?.look
    }

    func makeModel() -> TasteModel? {
        TasteModel(examples: answers.values.map { ($0.look, $0.piece.likes, $0.saved) })
    }

    /// A random saved piece from the half that was shown longest ago, so they all
    /// come around before one repeats too soon.
    func pickSaved(using rng: inout some RandomNumberGenerator) -> ArtPiece? {
        let place = Dictionary(shown.enumerated().map { ($1, $0) }) { _, last in last }
        let waiting = savedPieces.sorted {
            (place[$0.id] ?? -1, $0.id) < (place[$1.id] ?? -1, $1.id)
        }
        let unseen = waiting.prefix { place[$0.id] == nil }
        let choices = unseen.isEmpty ? waiting.prefix((waiting.count + 1) / 2) : unseen
        return choices.randomElement(using: &rng)
    }

    // MARK: - Storage

    private static let shownKey = "artShown"
    private static let fileName = "ArtTaste.plist"

    static func load() -> ArtTaste {
        // A build can come with answers collected outside the app, to start from.
        let sources = [fileURL, Bundle.main.url(forResource: "StarterTaste", withExtension: "plist")]
        let answers = sources.lazy.compactMap { url in
            url.flatMap { try? Data(contentsOf: $0) }
                .flatMap { try? PropertyListDecoder().decode([Answer].self, from: $0) }
        }.first
        return ArtTaste(
            answers: answers ?? [],
            shown: UserDefaults.standard.stringArray(forKey: shownKey) ?? []
        )
    }

    func saveShown() {
        UserDefaults.standard.set(shown, forKey: Self.shownKey)
    }

    func saveAnswers() {
        guard let url = Self.fileURL, let data = try? encodedAnswers() else { return }
        try? data.write(to: url, options: .atomic)
    }

    func encodedAnswers() throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(answers.values.sorted { $0.piece.id < $1.piece.id })
    }

    private static var fileURL: URL? {
        try? FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: fileName)
    }
}
