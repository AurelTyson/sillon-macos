import Foundation
import MCP

/// La recherche d'albums en ligne, pour qu'un assistant remplisse des tags d'après une source plutôt que de mémoire.
nonisolated struct OnlineRequest: Decodable, Sendable {
    let artist: String?
    let album: String?
    let trackCount: Int?
    let releaseID: String?

    func run(in catalog: AlbumCatalog) async throws -> OnlineResult {
        if let releaseID {
            // L'identifiant devient un bout d'adresse : rien d'autre qu'un UUID n'y a sa place.
            guard UUID(uuidString: releaseID) != nil else { throw AssistantError(String(localized: "« \(releaseID) » n'est pas un identifiant rendu par find_album_online.")) }
            return OnlineResult(albums: [], release: .init(try await catalog.release(releaseID.lowercased())))
        }
        let albums = try await catalog.search(artist: artist ?? "", album: album ?? "", trackCount: trackCount ?? 0)
        return OnlineResult(albums: albums.prefix(12).map(OnlineResult.Edition.init), release: nil)
    }
}

nonisolated struct OnlineResult: Encodable, Sendable {
    struct Edition: Encodable, Sendable {
        let releaseID, title, artist, date, country, format, label, details: String
        let trackCount: Int

        init(_ album: OnlineAlbum) {
            releaseID = album.id
            title = album.title
            artist = album.artist
            date = album.date
            country = album.country
            format = album.format
            label = album.label
            details = album.details
            trackCount = album.trackCount
        }
    }

    /// Mêmes noms que les champs d'edit_tags, pour s'y reporter tels quels.
    struct Release: Encodable, Sendable {
        struct Track: Encodable, Sendable {
            let discNumber, trackNumber, trackTotal: Int
            let title, artist, isrc: String
            let duration: Double
        }

        let album, albumArtist, date, genre, publisher, catalogNumber, barcode: String
        let discTotal: Int
        let tracks: [Track]

        init(_ release: OnlineRelease) {
            album = release.album.title
            albumArtist = release.album.artist
            date = release.originalDate
            genre = release.genre
            publisher = release.album.label
            catalogNumber = release.catalogNumber
            barcode = release.barcode
            discTotal = release.discCount
            tracks = release.tracks.map {
                Track(
                    discNumber: $0.disc, trackNumber: $0.number, trackTotal: $0.total,
                    title: $0.title, artist: $0.artist, isrc: $0.isrc, duration: $0.duration
                )
            }
        }
    }

    let albums: [Edition]
    let release: Release?
}
