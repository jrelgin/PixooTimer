//
//  ArtPiece.swift
//  PixooTimer
//

import Foundation

/// One artwork that art mode can show, with what's needed to credit its maker.
nonisolated struct ArtPiece: Identifiable, Codable, Equatable, Sendable {
    /// Starts with where it came from, because two galleries can use the same number.
    let id: String
    let title: String
    let artistID: Int
    let artistName: String
    let imageURL: URL
    /// The artwork's web page, if it has one. Divoom's gallery is only in its app.
    var pageURL: URL?
    /// How many people liked it, if the gallery says.
    var likes: Int?
}
