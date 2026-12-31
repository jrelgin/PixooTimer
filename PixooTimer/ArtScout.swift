//
//  ArtScout.swift
//  PixooTimer
//

import Foundation

/// An artwork that's downloaded and ready to show.
nonisolated struct LoadedArt: Sendable {
    let piece: ArtPiece
    let art: PixelArt
    let look: ArtLook
}

/// Looks for new art in Divoom's gallery and keeps what you're likely to save.
///
/// The gallery is searched for scenes, for entries in Divoom's contests and for more
/// from artists you've saved. The results are downloaded and scored against your past answers.
actor ArtScout {
    private static let scenes = [
        "sunset", "night", "city", "camping", "lake", "rain", "mountain", "forest", "ocean",
        "island", "cabin", "planet", "ufo", "train", "clouds", "desert", "snow", "beach",
        "moon", "stars", "boat", "lighthouse", "campfire", "landscape", "river", "street",
        "village", "autumn", "aurora", "bridge", "waterfall", "spaceship", "starry", "sea",
        "sunrise", "midnight", "twilight", "rainy", "snowy", "winter", "summer", "galaxy",
        "space", "meteor", "mars", "saturn", "astronaut", "alien", "robot", "volcano", "cliff",
        "nature", "scenery", "view", "scene", "underwater", "jellyfish", "whale", "wave",
        "tropical", "ship", "house", "castle", "cozy", "window", "road", "tunnel", "firefly",
        "fox", "bird", "sakura", "fantasy", "haunted", "retro", "星空"
    ]
    /// Entries carry the contest's tag in their title.
    private static let contests = [
        "Fantasy2025", "Mars2024", "Outdoor2022", "Rainforest2025", "Quest2026", "Tree2024",
        "Dream2025", "Alien2023", "Haunted2026", "Paws2025", "SpringGo2026", "Vehicle2023",
        "Sea2026", "City2022", "Cartoon"
    ]
    private static let keptPerSearch = 4
    private static let keptPerArtist = 2
    /// Zero is a coin toss. At this score, six in ten past picks were saved.
    private static let minimumScore: Float = 0.25
    /// Divoom turns away anyone who searches too fast.
    private static let secondsBetweenSearches = 2.0
    /// How long to leave the gallery alone when it doesn't answer, and when it does
    /// but there was nothing for you.
    private static let secondsAfterNoAnswer = 60.0
    private static let secondsAfterNoFinds = 300.0
    private static let pagesKey = "artSearchPages"

    private let gallery: DivoomGallery
    private var queue: [LoadedArt] = []
    private var search: Task<Void, Never>?
    private var nextSearch = Date.distantPast
    /// The next page to read from each source, so every search goes deeper.
    private var pages = UserDefaults.standard.dictionary(forKey: pagesKey) as? [String: Int] ?? [:]

    init(gallery: DivoomGallery) {
        self.gallery = gallery
    }

    /// Starts a search if finds are running low.
    func prepare(for taste: ArtTaste) {
        let known = taste.knownIDs
        queue.removeAll { known.contains($0.piece.id) }
        guard queue.count < 3, search == nil, nextSearch <= .now else { return }
        search = Task {
            await refill(for: taste)
            search = nil
        }
    }

    /// A new find, or nil while there's nothing. Only waits for a search to finish
    /// when asked to.
    func next(waiting: Bool) async -> LoadedArt? {
        if queue.isEmpty, waiting, let search {
            // Passing on the cancellation keeps a slow search from holding up a
            // timer that's waiting for the display.
            await withTaskCancellationHandler {
                await search.value
            } onCancel: {
                search.cancel()
            }
        }
        return queue.isEmpty ? nil : queue.removeFirst()
    }

    // MARK: - Searching

    private func refill(for taste: ArtTaste) async {
        let model = taste.makeModel()
        let artists = Set(taste.savedPieces.filter { $0.id.hasPrefix("divoom-") }.map(\.artistID))
        let sources = [
            Self.scenes.randomElement().map(DivoomGallery.Source.search),
            Self.scenes.randomElement().map(DivoomGallery.Source.search),
            Self.contests.randomElement().map(DivoomGallery.Source.search),
            artists.randomElement().map(DivoomGallery.Source.artist)
        ].compactMap { $0 }

        var known = taste.knownIDs.union(queue.map(\.piece.id))
        var found = 0
        for (index, source) in Set(sources).enumerated() {
            if index > 0 { try? await Task.sleep(for: .seconds(Self.secondsBetweenSearches)) }
            guard !Task.isCancelled else { return }
            // Without an answer, more questions won't help.
            guard let results = await nextPage(of: source) else {
                nextSearch = .now + Self.secondsAfterNoAnswer
                break
            }
            let unseen = results.filter { !known.contains($0.id) }
            known.formUnion(unseen.map(\.id))

            let finds = await load(unseen)
                .map { (find: $0, score: model?.score($0.look, likes: $0.piece.likes) ?? 0) }
                .filter { model == nil || $0.score > Self.minimumScore }
                .sorted { $0.score > $1.score }
            var kept: [LoadedArt] = []
            for (find, _) in finds where kept.count < Self.keptPerSearch {
                let fromArtist = kept.count { $0.piece.artistID == find.piece.artistID }
                if fromArtist < Self.keptPerArtist { kept.append(find) }
            }
            queue += kept
            found += kept.count
        }
        if found == 0, nextSearch <= .now { nextSearch = .now + Self.secondsAfterNoFinds }
        queue.shuffle()
    }

    private func nextPage(of source: DivoomGallery.Source) async -> [ArtPiece]? {
        let key = switch source {
        case .search(let words): words
        case .artist(let id): "artist \(id)"
        }
        let page = pages[key] ?? 0
        guard let results = try? await gallery.pieces(from: source, page: page) else { return nil }
        // Past the end, start over.
        pages[key] = results.isEmpty ? 0 : page + 1
        UserDefaults.standard.set(pages, forKey: Self.pagesKey)
        return results
    }

    private func load(_ pieces: [ArtPiece]) async -> [LoadedArt] {
        let gallery = gallery
        return await withTaskGroup(of: LoadedArt?.self) { group in
            var waiting = pieces.makeIterator()
            var loaded: [LoadedArt] = []
            func startNext() {
                guard let piece = waiting.next() else { return }
                group.addTask {
                    guard let data = try? await gallery.loadImage(for: piece),
                          let art = try? await PixelArtDecoder.decode(data),
                          let look = try? await ArtLook.measure(art)
                    else { return nil }
                    return LoadedArt(piece: piece, art: art, look: look)
                }
            }
            for _ in 0..<4 { startNext() }
            for await result in group {
                if let result { loaded.append(result) }
                startNext()
            }
            return loaded
        }
    }
}
