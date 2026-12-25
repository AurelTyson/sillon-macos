import Foundation
import TagKit

/// Où est un fichier et ce qu'il contient : ce qu'on peut modifier d'un morceau.
nonisolated struct Snapshot: Codable, Equatable, Sendable {
    var url: URL
    var tags: AudioTags
}

nonisolated struct Track: Identifiable, Sendable {
    let id: UUID
    /// Ce qui est sur le disque.
    private(set) var saved: Snapshot
    /// Ce que montre l'app, avec les modifications en attente.
    private(set) var edited: Snapshot
    private(set) var info: AudioInfo
    private(set) var fileSize: Int
    private(set) var modified: Date
    let added: Date
    /// Fichier absent ou illisible.
    var problem: String?
    /// Valeurs prêtes à afficher et à trier.
    private(set) var row: TrackRow

    init(id: UUID = UUID(), snapshot: Snapshot, info: AudioInfo, fileSize: Int, modified: Date, added: Date, problem: String? = nil) {
        self.id = id
        saved = snapshot
        edited = snapshot
        self.info = info
        self.fileSize = fileSize
        self.modified = modified
        self.added = added
        self.problem = problem
        row = TrackRow(id: id, snapshot: snapshot, fileURL: snapshot.url, info: info, fileSize: fileSize, added: added, isDirty: false, isMissing: problem != nil)
    }

    var isDirty: Bool { row.isDirty }
    var tags: AudioTags { edited.tags }
    var url: URL { edited.url }

    mutating func edit(_ snapshot: Snapshot) {
        edited = snapshot
        refreshRow()
    }

    /// Le fichier vient d'être écrit, ou relu après un changement extérieur.
    mutating func reload(_ snapshot: Snapshot, info: AudioInfo, fileSize: Int, modified: Date) {
        saved = snapshot
        edited = snapshot
        self.info = info
        self.fileSize = fileSize
        self.modified = modified
        problem = nil
        refreshRow()
    }

    mutating func markMissing(_ reason: String) {
        problem = reason
        refreshRow()
    }

    private mutating func refreshRow() {
        row = TrackRow(
            id: id, snapshot: edited, fileURL: saved.url, info: info, fileSize: fileSize, added: added,
            isDirty: saved != edited, isMissing: problem != nil
        )
    }
}

/// Une ligne du tableau. Tout y est calculé d'avance : trier dix mille morceaux ne relit aucun tag.
nonisolated struct TrackRow: Identifiable, Equatable, Sendable {
    let id: UUID
    let url: URL
    /// Le fichier sur le disque. Diffère de `url` tant qu'un nouveau nom n'est pas enregistré.
    let fileURL: URL
    let title: String
    let artist: String
    let album: String
    let albumArtist: String
    let genre: String
    let composer: String
    let comment: String
    let year: Int
    let trackNumber: Int
    let trackTotal: Int
    let discNumber: Int
    let bpm: Int
    let key: String
    let stars: Int
    let duration: Double
    let bitrate: Int
    let format: String
    let fileName: String
    let fileSize: Int
    let added: Date
    let cover: Artwork?
    let missing: Set<MissingInfo>
    let isDirty: Bool
    let isMissing: Bool

    init(
        id: UUID, snapshot: Snapshot, fileURL: URL, info: AudioInfo, fileSize: Int, added: Date, isDirty: Bool, isMissing: Bool
    ) {
        let tags = snapshot.tags
        self.id = id
        url = snapshot.url
        self.fileURL = fileURL
        title = tags[.title]
        artist = tags[.artist]
        album = tags[.album]
        albumArtist = tags[.albumArtist]
        genre = tags[.genre]
        composer = tags[.composer]
        comment = tags[.comment]
        year = tags.year ?? 0
        trackNumber = Int(tags[.trackNumber]) ?? 0
        trackTotal = Int(tags[.trackTotal]) ?? 0
        discNumber = Int(tags[.discNumber]) ?? 0
        bpm = Int(tags[.bpm]) ?? 0
        key = tags[.initialKey]
        stars = tags.stars
        duration = info.duration
        bitrate = info.bitrate
        format = info.format.rawValue
        fileName = snapshot.url.lastPathComponent
        self.fileSize = fileSize
        self.added = added
        cover = tags.cover
        missing = MissingInfo.all(in: tags)
        self.isDirty = isDirty
        self.isMissing = isMissing
    }

    /// Titre à afficher : à défaut de tag, le nom du fichier.
    var displayTitle: String { title.isEmpty ? url.deletingPathExtension().lastPathComponent : title }

    /// Tous les mots cherchés s'y trouvent, sans tenir compte des accents ni des majuscules.
    func matches(_ search: String) -> Bool {
        search.split(separator: " ").allSatisfy { word in
            [title, artist, album, albumArtist, genre, composer, fileName, comment]
                .contains { $0.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }

    var albumKey: AlbumKey { AlbumKey(title: album, artist: albumArtist.isEmpty ? artist : albumArtist) }

    /// Album, puis disque, puis piste : l'ordre d'écoute.
    var albumOrder: AlbumOrder { AlbumOrder(album: album, disc: discNumber, track: trackNumber, fileName: fileName) }
}

nonisolated struct AlbumOrder: Comparable, Sendable {
    let album: String
    let disc: Int
    let track: Int
    let fileName: String

    static func < (left: Self, right: Self) -> Bool {
        switch left.album.localizedStandardCompare(right.album) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame:
            if (left.disc, left.track) != (right.disc, right.track) { return (left.disc, left.track) < (right.disc, right.track) }
            return left.fileName.localizedStandardCompare(right.fileName) == .orderedAscending
        }
    }
}

nonisolated struct AlbumKey: Hashable, Codable, Sendable {
    var title: String
    var artist: String
}

/// Ce qui manque à un morceau pour être bien rangé.
nonisolated enum MissingInfo: String, CaseIterable, Identifiable, Sendable {
    case title, artist, album, trackNumber, genre, year, cover

    var id: Self { self }

    var label: String {
        switch self {
        case .title: String(localized: "Titre")
        case .artist: String(localized: "Artiste")
        case .album: String(localized: "Album")
        case .trackNumber: String(localized: "Piste")
        case .genre: String(localized: "Genre")
        case .year: String(localized: "Année")
        case .cover: String(localized: "Pochette")
        }
    }

    static func all(in tags: AudioTags) -> Set<MissingInfo> {
        var missing: Set<MissingInfo> = []
        if tags[.title].isEmpty { missing.insert(.title) }
        if tags[.artist].isEmpty { missing.insert(.artist) }
        if tags[.album].isEmpty { missing.insert(.album) }
        if tags[.trackNumber].isEmpty { missing.insert(.trackNumber) }
        if tags[.genre].isEmpty { missing.insert(.genre) }
        if tags.year == nil { missing.insert(.year) }
        if tags.artworks.isEmpty { missing.insert(.cover) }
        return missing
    }
}
