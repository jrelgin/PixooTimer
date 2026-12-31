//
//  DivoomGallery.swift
//  PixooTimer
//

import Foundation

/// Reads Divoom's public gallery, the one in its phone app. No account is needed.
///
/// Divoom doesn't document this and allows about 30 requests a minute.
nonisolated struct DivoomGallery: Sendable {
    enum GalleryError: Error {
        case badResponse
    }

    enum Source: Hashable, Sendable {
        case search(String)
        case artist(Int)
    }

    static let pageSize = 100

    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.httpAdditionalHeaders = ["User-Agent": "PixelArtPlayer/1.0"]
        session = URLSession(configuration: config)
    }

    /// One page of 64x64 art, counting pages from zero. Empty means there's no more.
    func pieces(from source: Source, page: Int) async throws -> [ArtPiece] {
        var body: [String: Any] = [
            "StartNum": page * Self.pageSize + 1,
            "EndNum": (page + 1) * Self.pageSize,
            // Every kind of 64x64 picture.
            "FileSize": 4, "FileType": 5, "FileSort": 1, "Version": 19, "RefreshIndex": 0
        ]
        let command: String
        switch source {
        case .search(let words):
            command = "SearchGalleryV3"
            body["Keywords"] = words
            body["KeywordsEn"] = words
        case .artist(let id):
            command = "GetSomeoneListV3"
            body["SomeOneUserId"] = id
            body["ShowAllFlag"] = 0
        }

        var request = URLRequest(url: URL(string: "https://appin.divoom-gz.com/\(command)")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try Self.decodePage(await data(for: request))
    }

    func loadImage(for piece: ArtPiece) async throws -> Data {
        try await data(for: URLRequest(url: piece.imageURL))
    }

    /// Keeps a copy, so a saved piece still plays if its artist takes it down.
    func loadSavedImage(for piece: ArtPiece) async throws -> Data {
        let file = try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "SavedArt/\(piece.id)")
        if let data = try? Data(contentsOf: file) { return data }

        let data = try await loadImage(for: piece)
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? data.write(to: file, options: .atomic)
        return data
    }

    // MARK: - Private

    private func data(for request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw GalleryError.badResponse
        }
        return data
    }

    static func decodePage(_ data: Data) throws -> [ArtPiece] {
        try JSONDecoder().decode(Page.self, from: data).FileList?.compactMap(piece) ?? []
    }

    private static func piece(from file: File) -> ArtPiece? {
        // Hidden art, AI art and ads are left out.
        guard file.FileSize == 4, file.HideFlag != 1, file.AIFlag != 1, file.Classify != 12,
              let url = URL(string: "https://f.divoom-gz.com/\(file.FileId)")
        else { return nil }

        let title = file.FileName.trimmingCharacters(in: .whitespacesAndNewlines)
        return ArtPiece(
            id: "divoom-\(file.GalleryId)",
            title: title.isEmpty ? "Untitled" : title,
            artistID: file.UserId,
            artistName: file.UserName.trimmingCharacters(in: .whitespacesAndNewlines),
            imageURL: url,
            likes: file.LikeCnt
        )
    }

    // Named the way Divoom names them.
    private struct Page: Decodable {
        let FileList: [File]?
    }

    private struct File: Decodable {
        let GalleryId: Int
        let FileId: String
        let FileName: String
        let FileSize: Int
        let UserId: Int
        let UserName: String
        let LikeCnt: Int
        let HideFlag: Int?
        let AIFlag: Int?
        let Classify: Int?
    }
}
