import Foundation

/// Une édition d'un album, telle que la recherche la rend.
nonisolated struct OnlineAlbum: Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    var artist: String
    var date: String
    var country: String
    /// Supports de l'édition, comme « 2 × CD ».
    var format: String
    var trackCount: Int
    var label: String
    /// Ce qui distingue cette édition des autres : « mono », « réédition 2015 »…
    var details: String

    /// Date, pays, support et particularités, pour reconnaître l'édition dans une liste.
    var summary: String { [date, country, format, label, details].filter { !$0.isEmpty }.joined(separator: " · ") }
}

/// Une édition avec ses pistes et tout ce qui peut remplir des tags.
nonisolated struct OnlineRelease: Equatable, Sendable {
    struct Track: Identifiable, Equatable, Sendable {
        let id: String
        var disc: Int
        var number: Int
        /// Nombre de pistes du disque.
        var total: Int
        var title: String
        var artist: String
        var duration: Double
        var isrc: String
    }

    var album: OnlineAlbum
    /// L'album dont ceci est une édition : sa pochette sert quand l'édition n'en a pas.
    var groupID: String
    /// Première sortie de l'album, avant toute réédition.
    var originalDate: String
    var genre: String
    var catalogNumber: String
    var barcode: String
    var discCount: Int
    var tracks: [Track]
}

// MARK: - Lecture des réponses de MusicBrainz

/// Les réponses de MusicBrainz : tout peut y manquer ou valoir `null`, sauf les identifiants.
nonisolated enum MusicBrainz {
    struct Search: Decodable { let releases: [Release] }

    struct Release: Decodable {
        let id: String
        let title: String?
        let date: String?
        let country: String?
        let barcode: String?
        let disambiguation: String?
        let credit: [Credit]?
        let labels: [LabelInfo]?
        let group: Group?
        let media: [Medium]?
        let trackCount: Int?

        private enum CodingKeys: String, CodingKey {
            case id, title, date, country, barcode, disambiguation, media
            case credit = "artist-credit", labels = "label-info", group = "release-group", trackCount = "track-count"
        }
    }

    struct Credit: Decodable { let name: String?; let joinphrase: String? }
    struct Genre: Decodable { let name: String; let count: Int? }

    struct LabelInfo: Decodable {
        struct Label: Decodable { let name: String? }
        let label: Label?
        let catalogNumber: String?

        private enum CodingKeys: String, CodingKey { case label, catalogNumber = "catalog-number" }
    }

    struct Group: Decodable {
        let id: String
        let firstReleaseDate: String?
        let genres: [Genre]?

        private enum CodingKeys: String, CodingKey { case id, genres, firstReleaseDate = "first-release-date" }
    }

    struct Medium: Decodable {
        let position: Int?
        let format: String?
        let trackCount: Int?
        let tracks: [Track]?

        private enum CodingKeys: String, CodingKey { case position, format, tracks, trackCount = "track-count" }
    }

    struct Track: Decodable {
        struct Recording: Decodable { let isrcs: [String]?; let length: Double? }
        let id: String
        let position: Int?
        let title: String?
        let length: Double?
        let credit: [Credit]?
        let recording: Recording?

        private enum CodingKeys: String, CodingKey { case id, position, title, length, recording, credit = "artist-credit" }
    }

    /// « Jay-Z & Kanye West » : chaque nom apporte ce qui le relie au suivant.
    static func name(_ credit: [Credit]?) -> String {
        (credit ?? []).map { ($0.name ?? "") + ($0.joinphrase ?? "") }.joined()
    }

    /// « 2 × CD », ou « CD + DVD-Video ».
    static func format(_ media: [Medium]?) -> String {
        let names = (media ?? []).compactMap(\.format)
        var kinds: [String] = []
        for name in names where !kinds.contains(name) { kinds.append(name) }
        return kinds.map { kind in
            let count = names.count { $0 == kind }
            return count > 1 ? "\(count) × \(kind)" : kind
        }.joined(separator: " + ")
    }
}

nonisolated extension OnlineAlbum {
    init(_ release: MusicBrainz.Release) {
        id = release.id
        title = release.title ?? ""
        artist = MusicBrainz.name(release.credit)
        date = release.date ?? ""
        country = release.country ?? ""
        format = MusicBrainz.format(release.media)
        trackCount = release.trackCount ?? (release.media ?? []).reduce(0) { $0 + ($1.trackCount ?? 0) }
        label = release.labels?.lazy.compactMap { $0.label?.name }.first ?? ""
        details = release.disambiguation ?? ""
    }
}

nonisolated extension OnlineRelease {
    init(_ release: MusicBrainz.Release) {
        album = OnlineAlbum(release)
        groupID = release.group?.id ?? ""
        originalDate = [release.group?.firstReleaseDate, release.date].compactMap(\.self).first { !$0.isEmpty } ?? ""
        // Le genre que le plus de monde a donné à l'album.
        genre = release.group?.genres?.max { ($0.count ?? 0) < ($1.count ?? 0) }?.name.capitalized ?? ""
        catalogNumber = release.labels?.lazy.compactMap(\.catalogNumber).first ?? ""
        barcode = release.barcode ?? ""
        let media = (release.media ?? []).filter { $0.tracks?.isEmpty == false }
        discCount = media.count
        tracks = media.enumerated().flatMap { index, medium in
            (medium.tracks ?? []).enumerated().map { place, track in
                Track(
                    id: track.id, disc: medium.position ?? index + 1, number: track.position ?? place + 1,
                    total: medium.trackCount ?? medium.tracks?.count ?? 0, title: track.title ?? "", artist: MusicBrainz.name(track.credit),
                    duration: (track.length ?? track.recording?.length ?? 0) / 1000, isrc: track.recording?.isrcs?.first ?? ""
                )
            }
        }
    }
}
