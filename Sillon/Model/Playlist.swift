import Foundation
import TagKit

nonisolated struct Playlist: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var trackIDs: [UUID] = []
    var created = Date()

    /// Ajoute des morceaux à une place donnée ; ceux déjà présents y sont déplacés.
    mutating func insert(_ ids: [UUID], at index: Int? = nil) {
        let position = min(index ?? trackIDs.count, trackIDs.count)
        let moved = Set(ids)
        let before = trackIDs[..<position].filter { !moved.contains($0) }
        let after = trackIDs[position...].filter { !moved.contains($0) }
        var seen: Set<UUID> = []
        trackIDs = before + ids.filter { seen.insert($0).inserted } + after
    }
}

/// Une liste qui se remplit seule d'après des règles.
nonisolated struct SmartPlaylist: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var matchesAll = true
    var rules: [Rule] = [Rule()]

    struct Rule: Identifiable, Codable, Equatable, Sendable {
        var id = UUID()
        var subject = Subject.artist
        var comparison = Comparison.contains
        var value = ""
    }

    enum Subject: String, Codable, CaseIterable, Identifiable, Sendable {
        case title, artist, albumArtist, album, genre, composer, comment, fileName, format
        case year, rating, bpm, duration, bitrate, addedDaysAgo
        case cover, lyrics

        enum Kind { case text, number, presence }

        var id: Self { self }

        var kind: Kind {
            switch self {
            case .title, .artist, .albumArtist, .album, .genre, .composer, .comment, .fileName, .format: .text
            case .year, .rating, .bpm, .duration, .bitrate, .addedDaysAgo: .number
            case .cover, .lyrics: .presence
            }
        }

        var label: String {
            switch self {
            case .title: String(localized: "Titre")
            case .artist: String(localized: "Artiste")
            case .albumArtist: String(localized: "Artiste de l’album")
            case .album: String(localized: "Album")
            case .genre: String(localized: "Genre")
            case .composer: String(localized: "Compositeur")
            case .comment: String(localized: "Commentaire")
            case .fileName: String(localized: "Nom du fichier")
            case .format: String(localized: "Format")
            case .year: String(localized: "Année")
            case .rating: String(localized: "Note (étoiles)")
            case .bpm: String(localized: "BPM")
            case .duration: String(localized: "Durée (minutes)")
            case .bitrate: String(localized: "Débit (kbit/s)")
            case .addedDaysAgo: String(localized: "Ajouté depuis (jours)")
            case .cover: String(localized: "Pochette")
            case .lyrics: String(localized: "Paroles")
            }
        }
    }

    enum Comparison: String, Codable, CaseIterable, Identifiable, Sendable {
        case contains, excludes, equals, differs, startsWith
        case atLeast, atMost
        case present, absent

        var id: Self { self }

        static func available(for kind: Subject.Kind) -> [Comparison] {
            switch kind {
            case .text: [.contains, .excludes, .equals, .differs, .startsWith]
            case .number: [.equals, .differs, .atLeast, .atMost]
            case .presence: [.present, .absent]
            }
        }

        var label: String {
            switch self {
            case .contains: String(localized: "contient")
            case .excludes: String(localized: "ne contient pas")
            case .equals: String(localized: "est")
            case .differs: String(localized: "n’est pas")
            case .startsWith: String(localized: "commence par")
            case .atLeast: String(localized: "au moins")
            case .atMost: String(localized: "au plus")
            case .present: String(localized: "présente")
            case .absent: String(localized: "absente")
            }
        }
    }

    func matches(_ track: Track, now: Date = Date()) -> Bool {
        let active = rules.filter { $0.subject.kind == .presence || !$0.value.isEmpty }
        guard !active.isEmpty else { return false }
        return matchesAll
            ? active.allSatisfy { $0.matches(track, now: now) }
            : active.contains { $0.matches(track, now: now) }
    }
}

nonisolated extension SmartPlaylist.Rule {
    func matches(_ track: Track, now: Date) -> Bool {
        switch subject.kind {
        case .text: matches(text: text(of: track))
        case .number: matches(number: number(of: track, now: now))
        case .presence:
            (subject == .cover ? !track.tags.artworks.isEmpty : !track.tags[.lyrics].isEmpty) == (comparison != .absent)
        }
    }

    private func matches(text: String) -> Bool {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return switch comparison {
        case .excludes: text.range(of: value, options: options) == nil
        case .equals: text.compare(value, options: options) == .orderedSame
        case .differs: text.compare(value, options: options) != .orderedSame
        case .startsWith: text.range(of: value, options: options.union(.anchored)) != nil
        default: text.range(of: value, options: options) != nil
        }
    }

    private func matches(number: Double?) -> Bool {
        guard let number, let wanted = Double(value.replacing(",", with: ".")) else { return false }
        return switch comparison {
        case .differs: number != wanted
        case .atLeast: number >= wanted
        case .atMost: number <= wanted
        default: number == wanted
        }
    }

    private func text(of track: Track) -> String {
        switch subject {
        case .title: track.tags[.title]
        case .artist: track.tags[.artist]
        case .albumArtist: track.tags[.albumArtist]
        case .album: track.tags[.album]
        case .genre: track.tags[.genre]
        case .composer: track.tags[.composer]
        case .comment: track.tags[.comment]
        case .fileName: track.row.fileName
        case .format: track.info.format.rawValue
        default: ""
        }
    }

    private func number(of track: Track, now: Date) -> Double? {
        switch subject {
        case .year: track.tags.year.map(Double.init)
        case .rating: Double(track.tags.stars)
        case .bpm: Double(track.tags[.bpm])
        case .duration: track.info.duration / 60
        case .bitrate: Double(track.info.bitrate)
        case .addedDaysAgo: now.timeIntervalSince(track.added) / 86400
        default: nil
        }
    }
}

/// Une suite d'étapes de traitement par lot, gardée sous un nom.
nonisolated struct Recipe: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var operations: [BatchOperation]
}
