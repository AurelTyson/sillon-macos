import Foundation
import TagKit

/// Un morceau reconnu en ligne, avec l'album d'où il vient le plus vraisemblablement. Un texte vide ou un 0 : on ne sait pas.
nonisolated struct OnlineSong: Equatable, Sendable {
    var title: String
    var artist: String
    var isrc = ""
    var album = ""
    var albumArtist = ""
    var composer = ""
    var genre = ""
    var date = ""
    var number = 0
    var total = 0
    /// 0 aussi pour un album d'un seul disque.
    var disc = 0
    /// Le morceau sur Apple Music.
    var link: URL?
    var coverURL: URL?
    var cover: Artwork?

    /// Ajoute l'album trouvé ailleurs, sans toucher à ce qu'on sait déjà.
    mutating func addAlbum(from other: OnlineSong) {
        (album, albumArtist) = (other.album, other.albumArtist)
        (number, total, disc) = (other.number, other.total, other.disc)
        if date.isEmpty { date = other.date }
        if isrc.isEmpty { isrc = other.isrc }
    }
}

nonisolated extension MusicBrainz {
    struct RecordingSearch: Decodable { let recordings: [Recording] }

    struct Recording: Decodable {
        let title: String?
        let length: Double?
        let credit: [Credit]?
        let firstReleaseDate: String?
        let isrcs: [String]?
        let releases: [Appearance]?

        private enum CodingKeys: String, CodingKey {
            case title, length, isrcs, releases, credit = "artist-credit", firstReleaseDate = "first-release-date"
        }
    }

    /// Un album où figure l'enregistrement. `media` ne contient que le disque où il se trouve.
    struct Appearance: Decodable {
        struct Kind: Decodable {
            let primary: String?
            let secondary: [String]?

            private enum CodingKeys: String, CodingKey { case primary = "primary-type", secondary = "secondary-types" }
        }

        struct Medium: Decodable {
            let position: Int?
            let trackCount: Int?
            let offset: Int?

            private enum CodingKeys: String, CodingKey { case position, trackCount = "track-count", offset = "track-offset" }
        }

        let title: String?
        let status: String?
        let date: String?
        let trackCount: Int?
        let credit: [Credit]?
        let group: Kind?
        let media: [Medium]?

        private enum CodingKeys: String, CodingKey {
            case title, status, date, media, credit = "artist-credit", group = "release-group", trackCount = "track-count"
        }

        /// Compilation, concert, mix : l'enregistrement vient d'ailleurs.
        var isSecondary: Bool { group?.secondary?.isEmpty == false }

        /// L'album d'origine passe avant le single, et le single avant une compilation.
        var rank: Int {
            guard !isSecondary, status == nil || status == "Official" else { return 4 }
            return switch group?.primary {
            case "Album": 0
            case "EP": 1
            case "Single": 2
            default: 3
            }
        }
    }
}

nonisolated extension OnlineSong {
    /// `knownAlbum` : l'album déjà écrit dans les tags l'emporte, s'il contient cet enregistrement.
    init(_ recording: MusicBrainz.Recording, isrc: String, knownAlbum: String) {
        title = recording.title ?? ""
        artist = MusicBrainz.name(recording.credit)
        if recording.isrcs?.contains(isrc) == true { self.isrc = isrc }
        date = recording.firstReleaseDate ?? ""

        let known = TrackMatcher.Fingerprint(knownAlbum)
        func order(_ release: MusicBrainz.Appearance) -> (Int, Int, String) {
            let isKnown = !knownAlbum.isEmpty && known.similarity(to: .init(release.title ?? "")) > 0.8
            return (isKnown ? 0 : 1, release.rank, release.date.flatMap { $0.isEmpty ? nil : $0 } ?? "9")
        }
        guard let release = recording.releases?.min(by: { order($0) < order($1) }) else { return }
        album = release.title ?? ""
        // Le service tait l'artiste de l'album quand c'est celui du morceau.
        albumArtist = release.credit.map(MusicBrainz.name) ?? artist
        if !release.isSecondary, let first = release.date, !first.isEmpty { date = first }
        guard let medium = release.media?.first else { return }
        number = medium.offset.map { $0 + 1 } ?? 0
        total = medium.trackCount ?? 0
        if let all = release.trackCount, all > total { disc = medium.position ?? 0 }
    }

    /// L'enregistrement qui ressemble le plus au morceau reconnu, ou `nil` si aucun n'est convaincant.
    static func best(of recordings: [MusicBrainz.Recording], for heard: OnlineSong, duration: Double) -> MusicBrainz.Recording? {
        let title = TrackMatcher.Fingerprint(heard.title), artist = TrackMatcher.Fingerprint(heard.artist)
        let alike = recordings.filter { recording in
            title.similarity(to: .init(recording.title ?? "")) > 0.75 && artist.similarity(to: .init(MusicBrainz.name(recording.credit))) > 0.6
        }
        // Les reprises en concert et les remix portent le même nom : la durée les départage.
        func gap(_ recording: MusicBrainz.Recording) -> Double { recording.length.map { abs($0 / 1000 - duration) } ?? 60 }
        return alike.min { gap($0) < gap($1) }
    }
}
