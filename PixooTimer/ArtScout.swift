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
/// The gallery is searched for scenes and for more from artists you've saved. The
/// most liked results are downloaded and scored against your past answers.
actor ArtScout {
    private static let scenes = [
        "sunset", "night", "city", "camping", "lake", "rain", "mountain", "forest", "ocean",
        "island", "cabin", "planet", "ufo", "train", "clouds", "desert", "snow", "beach",
        "moon", "stars", "boat", "lighthouse", "campfire", "landscape", "river", "street",
        "village", "autumn", "aurora", "bridge", "waterfall", "spaceship"
    ]
    /// The most liked of each page of results get a closer look.
    private static let looksPerPage = 20
    private static let keptPerSearch = 4
    private static let keptPerArtist = 2
    /// Zero is a coin toss. At this score, two in three past picks were saved.
    private static let minimumScore: Float = 0.5
    private static let pagesKey = "artSearchPages"

    private let gallery: DivoomGallery
    private var queue: [LoadedArt] = []
    private var search: Task<Void, Never>?
    /// The next page to read from each source, so every search goes deeper.
    private var pages = UserDefaults.standard.dictionary(forKey: pagesKey) as? [String: Int] ?? [:]

    init(gallery: DivoomGallery) {
        self.gallery = gallery
    }

    /// Starts a search if finds are running low.
    func prepare(for taste: ArtTaste) {
        let known = taste.knownIDs
        queue.removeAll { known.contains($0.piece.id) }
        guard queue.count < 3, search == nil else { return }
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
            artists.randomElement().map(DivoomGallery.Source.artist)
        ].compactMap { $0 }

        var known = taste.knownIDs.union(queue.map(\.piece.id))
        for source in Set(sources) {
            guard let results = await nextPage(of: source) else { continue }
            let promising = results
                .filter { !known.contains($0.id) }
                .sorted { ($0.likes ?? 0) > ($1.likes ?? 0) }
                .prefix(Self.looksPerPage)
            known.formUnion(promising.map(\.id))

            let finds = await load(Array(promising))
                .map { (find: $0, score: model?.score($0.look, likes: $0.piece.likes) ?? 0) }
                .filter { model == nil || $0.score > Self.minimumScore }
                .sorted { $0.score > $1.score }
            var kept: [LoadedArt] = []
            for (find, _) in finds where kept.count < Self.keptPerSearch {
                let fromArtist = kept.count { $0.piece.artistID == find.piece.artistID }
                if fromArtist < Self.keptPerArtist { kept.append(find) }
            }
            queue += kept
        }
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
