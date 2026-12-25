import Foundation
import TagKit

nonisolated extension MissingInfo: Decodable {}

/// Une recherche dans la bibliothèque. Les critères s'ajoutent les uns aux autres.
nonisolated struct SearchRequest: Decodable, Sendable {
    static let defaultLimit = 50

    var query: String?
    var artist: String?
    var album: String?
    var genre: String?
    var playlist: String?
    var missing: [MissingInfo]?
    var limit: Int?
    var offset: Int?

    func run(in contents: AssistantCatalog.Contents) throws -> SearchResult {
        func contains(_ text: String, _ wanted: String?) -> Bool {
            guard let wanted, !wanted.isEmpty else { return true }
            return text.range(of: wanted, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        let found = try (playlist.map(contents.playlist) ?? contents.tracks).map(\.row).filter { row in
            row.matches(query ?? "")
                && (contains(row.artist, artist) || contains(row.albumArtist, artist))
                && contains(row.album, album)
                && contains(row.genre, genre)
                && (missing ?? []).allSatisfy(row.missing.contains)
        }
        let start = min(max(0, offset ?? 0), found.count)
        let end = min(start + min(AssistantCatalog.limit, max(1, limit ?? Self.defaultLimit)), found.count)
        return SearchResult(total: found.count, tracks: found[start..<end].map(FoundTrack.init), nextOffset: end < found.count ? end : nil)
    }
}

nonisolated struct SearchResult: Encodable, Sendable {
    let total: Int
    let tracks: [FoundTrack]
    /// À redemander pour la suite, s'il y en a une.
    let nextOffset: Int?
}

/// L'essentiel d'un morceau. Ce qui est vide n'est pas envoyé.
nonisolated struct FoundTrack: Encodable, Sendable {
    let path: String
    let title, artist, album, genre: String?
    let trackNumber, year, rating: Int?
    let duration: String
    let missing: [String]?

    init(_ row: TrackRow) {
        func text(_ value: String) -> String? { value.isEmpty ? nil : value }
        func number(_ value: Int) -> Int? { value == 0 ? nil : value }
        path = row.fileURL.path
        title = text(row.title)
        artist = text(row.artist)
        album = text(row.album)
        genre = text(row.genre)
        trackNumber = number(row.trackNumber)
        year = number(row.year)
        rating = number(row.stars)
        duration = Formats.time(row.duration)
        missing = row.missing.isEmpty ? nil : row.missing.map(\.rawValue).sorted()
    }
}

/// Tout ce qu'un fichier contient, sauf les images elles-mêmes.
nonisolated struct TrackDetails: Encodable, Sendable {
    struct Extra: Encodable, Sendable { let key, value: String }

    let path: String
    let fields: [String: String]
    let extras: [Extra]
    let images: [String]
    let format: String
    let duration: String
    let bitrate: Int

    init(_ track: Track) {
        let tags = track.saved.tags
        path = track.saved.url.path
        fields = Dictionary(uniqueKeysWithValues: TagField.allCases.filter { !tags[$0].isEmpty }.map { ($0.rawValue, tags[$0]) })
        extras = tags.extras.map { Extra(key: $0.key, value: $0.value) }
        images = tags.artworks.map { "\($0.width) × \($0.height)" }
        format = track.info.format.rawValue
        duration = Formats.time(track.info.duration)
        bitrate = track.info.bitrate
    }
}

nonisolated struct PlaylistSummary: Encodable, Sendable {
    let name: String
    let isSmart: Bool
    let trackCount: Int
}
