import Foundation
import TagKit

/// Une part de la bibliothèque qu'une barre des statistiques permet d'ouvrir.
nonisolated enum Facet: Hashable, Sendable {
    /// Première année de la décennie ; `nil` sans année.
    case decade(Int?)
    case format(String)
    case quality(Quality)
    /// De 1 à 5 étoiles ; 0 pour les morceaux jamais notés.
    case stars(Int)
    case withoutGenre

    var label: String {
        switch self {
        case .decade(let year?): String(localized: "Années \(String(year))")
        case .decade(nil): String(localized: "Sans année")
        case .format(let name): name
        case .quality(let quality): quality.label
        case .stars(0): String(localized: "Jamais notés")
        case .stars(let count): String(repeating: "★", count: count)
        case .withoutGenre: String(localized: "Sans genre")
        }
    }

    func matches(_ row: TrackRow) -> Bool {
        switch self {
        case .decade(let year): Self.decade(of: row) == year
        case .format(let name): row.format == name
        case .quality(let quality): Quality(row) == quality
        case .stars(let count): row.stars == count
        case .withoutGenre: row.genre.isEmpty
        }
    }

    static func decade(of row: TrackRow) -> Int? { row.year > 0 ? row.year / 10 * 10 : nil }
}

/// Ce qu'on peut attendre du son, d'après le format et le débit.
nonisolated enum Quality: CaseIterable, Hashable, Sendable {
    case lossless, high, good, fair, low

    init(_ row: TrackRow) {
        self = switch row.bitrate {
        case _ where AudioFormat(rawValue: row.format)?.isLossless == true: .lossless
        case 256...: .high
        case 192...: .good
        case 128...: .fair
        default: .low
        }
    }

    var label: String {
        switch self {
        case .lossless: String(localized: "Sans perte")
        case .high: String(localized: "256 kbit/s et plus")
        case .good: String(localized: "192 à 255 kbit/s")
        case .fair: String(localized: "128 à 191 kbit/s")
        case .low: String(localized: "Moins de 128 kbit/s")
        }
    }
}

/// La bibliothèque en chiffres.
nonisolated struct Statistics: Equatable, Sendable {
    struct Bar: Identifiable, Equatable, Sendable {
        /// Ce qu'un clic ouvre.
        enum Target: Hashable, Sendable { case genre(String), artist(String), facet(Facet), missing(MissingInfo), genres, artists }

        var id: Target { target }
        let target: Target
        let label: String
        let count: Int
        /// Une absence, comme « Sans genre » : elle se montre en gris.
        var isLack = false
    }

    /// Barres montrées avant de regrouper le reste.
    static let limit = 9

    var trackCount = 0
    var albumCount = 0
    var artistCount = 0
    var duration = 0.0
    var fileSize = 0
    var genres: [Bar] = []
    var artists: [Bar] = []
    /// De la plus ancienne à la plus récente, décennies vides comprises.
    var decades: [Bar] = []
    var qualities: [Bar] = []
    var formats: [Bar] = []
    var ratings: [Bar] = []
    var missing: [Bar] = []

    init() {}

    init(_ rows: [TrackRow]) {
        trackCount = rows.count
        albumCount = Set(rows.filter { !$0.album.isEmpty }.map(\.albumKey)).count
        duration = rows.reduce(0) { $0 + $1.duration }
        fileSize = rows.reduce(0) { $0 + $1.fileSize }

        let byGenre = Self.count(rows.flatMap { $0.genre.components(separatedBy: AudioTags.separator) })
        genres = Self.top(byGenre, target: Bar.Target.genre, rest: .genres) { String(localized: "\($0) autres genres") }
            + Self.facet(.withoutGenre, in: rows, isLack: true)
        let byArtist = Self.count(rows.map(\.albumKey.artist))
        artistCount = byArtist.count
        artists = Self.top(byArtist, target: Bar.Target.artist, rest: .artists) { String(localized: "\($0) autres artistes") }

        let years = rows.compactMap(Facet.decade)
        if let first = years.min(), let last = years.max() {
            decades = stride(from: first, through: last, by: 10).map { year in
                Bar(target: .facet(.decade(year)), label: String(year), count: years.count { $0 == year })
            }
        }
        decades += Self.facet(.decade(nil), in: rows, isLack: true)
        qualities = Quality.allCases.flatMap { Self.facet(.quality($0), in: rows) }
        formats = Self.sorted(Self.count(rows.map(\.format))).map { Bar(target: .facet(.format($0.key)), label: $0.key, count: $0.value) }
        ratings = (1...5).reversed().flatMap { Self.facet(.stars($0), in: rows) } + Self.facet(.stars(0), in: rows, isLack: true)
        missing = MissingInfo.allCases.compactMap { info in
            let count = rows.count { $0.missing.contains(info) }
            return count > 0 ? Bar(target: .missing(info), label: info.label, count: count, isLack: true) : nil
        }.sorted { $0.count > $1.count }
    }

    private static func count(_ values: [String]) -> [String: Int] {
        values.reduce(into: [:]) { if !$1.isEmpty { $0[$1, default: 0] += 1 } }
    }

    private static func sorted(_ counts: [String: Int]) -> [(key: String, value: Int)] {
        counts.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { ($0.key, $0.value) }
    }

    /// Les plus fournis, puis une barre pour tous les autres.
    private static func top(_ counts: [String: Int], target: (String) -> Bar.Target, rest: Bar.Target, label: (Int) -> String) -> [Bar] {
        let all = sorted(counts)
        // Regrouper un seul nom ne gagnerait pas de place.
        guard all.count > limit + 1 else { return all.map { Bar(target: target($0.key), label: $0.key, count: $0.value) } }
        let others = all.dropFirst(limit)
        return all.prefix(limit).map { Bar(target: target($0.key), label: $0.key, count: $0.value) }
            + [Bar(target: rest, label: label(others.count), count: others.reduce(0) { $0 + $1.value })]
    }

    private static func facet(_ facet: Facet, in rows: [TrackRow], isLack: Bool = false) -> [Bar] {
        let count = rows.count(where: facet.matches)
        return count > 0 ? [Bar(target: .facet(facet), label: facet.label, count: count, isLack: isLack)] : []
    }
}
