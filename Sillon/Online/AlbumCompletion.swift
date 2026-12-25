import Foundation
import Observation
import TagKit

/// Complète un album à partir d'une édition trouvée en ligne. Rien ne change dans la bibliothèque avant `result`.
@Observable
final class AlbumCompletion {
    /// Ce qu'on peut reprendre de l'édition, par familles de champs.
    enum Part: CaseIterable, Identifiable {
        case titles, artists, numbers, album, date, genre, cover, references

        var id: Self { self }

        var label: String {
            switch self {
            case .titles: String(localized: "Titres")
            case .artists: String(localized: "Artistes")
            case .numbers: String(localized: "Numéros de piste et de disque")
            case .album: String(localized: "Album")
            case .date: String(localized: "Date de sortie")
            case .genre: String(localized: "Genre")
            case .cover: String(localized: "Pochette")
            case .references: String(localized: "Label, codes-barres et ISRC")
            }
        }
    }

    let tracks: [Track]
    var artist: String
    var album: String
    private(set) var results: [OnlineAlbum] = []
    private(set) var isSearching = false
    /// Une recherche a abouti, même sans résultat.
    private(set) var hasSearched = false
    private(set) var failure: String?
    private(set) var choice: OnlineAlbum.ID?
    private(set) var release: OnlineRelease?
    private(set) var cover: Artwork?
    private(set) var isLoadingCover = false
    private(set) var coverFailure: String?
    /// Piste de l'édition reconnue pour chaque morceau.
    var pairs: [UUID: OnlineRelease.Track.ID] = [:]
    var parts = Set(Part.allCases)
    /// Remplace aussi ce qui est déjà rempli.
    var replaces = false

    @ObservationIgnored private let catalog: AlbumCatalog
    /// Le travail en cours : une nouvelle recherche ou un autre choix l'arrête.
    @ObservationIgnored private(set) var work: Task<Void, Never>?

    init(tracks: [Track], catalog: AlbumCatalog = .shared) {
        self.tracks = tracks
        self.catalog = catalog
        let guess = Self.guess(for: tracks)
        artist = guess.artist
        album = guess.album
    }

    // MARK: - Chercher

    func search() {
        work?.cancel()
        failure = nil
        isSearching = true
        clearChoice()
        work = Task {
            do {
                let found = try await catalog.search(artist: artist, album: album, trackCount: tracks.count)
                guard !Task.isCancelled else { return }
                results = found
                hasSearched = true
                isSearching = false
                if let first = found.first { await load(first.id) }
            } catch {
                guard !Task.isCancelled else { return }
                results = []
                isSearching = false
                failure = error.localizedDescription
            }
        }
    }

    func choose(_ id: OnlineAlbum.ID) {
        guard id != choice else { return }
        work?.cancel()
        // La recherche arrêtée ne le dira pas elle-même.
        isSearching = false
        work = Task { await load(id) }
    }

    func stop() { work?.cancel() }

    private func clearChoice() {
        choice = nil
        release = nil
        cover = nil
        coverFailure = nil
        isLoadingCover = false
        pairs = [:]
    }

    private func load(_ id: OnlineAlbum.ID) async {
        clearChoice()
        choice = id
        failure = nil
        do {
            let found = try await catalog.release(id)
            guard !Task.isCancelled else { return }
            pairs = TrackMatcher.match(tracks.map(Self.candidate), with: found.tracks)
            release = found
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
            return
        }
        await loadCover()
    }

    /// La pochette arrive après le reste : l'aperçu ne l'attend pas.
    private func loadCover() async {
        guard let release else { return }
        isLoadingCover = true
        do {
            let data = try await catalog.cover(of: release)
            guard !Task.isCancelled else { return }
            cover = data.flatMap { ArtworkLoader.importImage($0) }
        } catch {
            guard !Task.isCancelled else { return }
            coverFailure = error.localizedDescription
        }
        isLoadingCover = false
    }

    // MARK: - Résultat

    /// Les morceaux que la complétion change, prêts pour `Library.apply`.
    var result: [UUID: Snapshot] {
        Dictionary(uniqueKeysWithValues: tracks.compactMap { track in completed(track).map { (track.id, $0) } })
    }

    /// Le morceau une fois complété, ou `nil` s'il ne change pas.
    func completed(_ track: Track) -> Snapshot? {
        guard let release, let online = release.tracks.first(where: { $0.id == pairs[track.id] }) else { return nil }
        var snapshot = track.edited
        fill(&snapshot.tags, with: online, of: release)
        return snapshot == track.edited ? nil : snapshot
    }

    /// Ce qui change : d'abord ce qui vaut pour tous les morceaux, puis le propre de chacun.
    var preview: (shared: [BatchChange.Line], own: [UUID: [BatchChange.Line]]) {
        let changes = tracks.compactMap { track in
            completed(track).map { (id: track.id, lines: BatchChange.lines(from: track.edited, to: $0)) }
        }
        guard changes.count > 1, let first = changes.first else { return ([], Dictionary(uniqueKeysWithValues: changes)) }
        let shared = first.lines.filter { line in changes.allSatisfy { $0.lines.contains(line) } }
        return (shared, Dictionary(uniqueKeysWithValues: changes.map { ($0.id, $0.lines.filter { !shared.contains($0) }) }))
    }

    private func fill(_ tags: inout AudioTags, with track: OnlineRelease.Track, of release: OnlineRelease) {
        func set(_ field: TagField, _ value: String) {
            if !value.isEmpty, replaces || tags[field].isEmpty || Placeholder.matches(tags[field]) { tags[field] = value }
        }
        if parts.contains(.titles) { set(.title, track.title) }
        if parts.contains(.artists) {
            set(.artist, track.artist)
            set(.albumArtist, release.album.artist)
            if release.album.artist == "Various Artists" { tags.isCompilation = true }
        }
        if parts.contains(.numbers) {
            set(.trackNumber, String(track.number))
            set(.trackTotal, String(track.total))
            // « Disque 1 sur 1 » n'apprend rien.
            if release.discCount > 1 {
                set(.discNumber, String(track.disc))
                set(.discTotal, String(release.discCount))
            }
        }
        if parts.contains(.album) { set(.album, release.album.title) }
        if parts.contains(.date) { set(.date, release.originalDate) }
        if parts.contains(.genre) { set(.genre, release.genre) }
        if parts.contains(.references) {
            set(.publisher, release.album.label)
            set(.catalogNumber, release.catalogNumber)
            set(.barcode, release.barcode)
            set(.isrc, track.isrc)
        }
        if parts.contains(.cover), let cover, replaces || tags.artworks.isEmpty {
            tags.artworks = [cover] + tags.artworks.filter { $0.kind != .frontCover }
        }
    }

    // MARK: - Ce qu'on sait déjà

    private static func candidate(_ track: Track) -> TrackMatcher.Candidate {
        let row = track.row
        let title = Placeholder.matches(row.title) ? "" : row.title
        return .init(
            id: track.id, title: title, fileName: track.saved.url.deletingPathExtension().lastPathComponent,
            disc: row.discNumber, number: row.trackNumber, duration: row.duration
        )
    }

    /// L'artiste et l'album à chercher : d'après les tags, ou à défaut le nom du dossier.
    static func guess(for tracks: [Track]) -> (artist: String, album: String) {
        let rows = tracks.map(\.row)
        func common(_ values: [String]) -> String {
            let counts = Dictionary(grouping: values.filter { !$0.isEmpty && !Placeholder.matches($0) }, by: \.self).mapValues(\.count)
            return counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? ""
        }
        var artist = common(rows.map(\.albumKey.artist))
        let album = common(rows.map(\.album))
        if artist.isEmpty {
            // « 01 - Paul Verneuil - La Gare.mp3 », si tous les fichiers donnent le même nom.
            let pattern = NamePattern(NamePattern.standard)
            let names = Set(tracks.map { pattern.match($0.saved.url.deletingPathExtension().lastPathComponent)?[.artist] ?? "" })
            if names.count == 1 { artist = names.first ?? "" }
        }
        guard album.isEmpty, let folder = tracks.first?.saved.url.deletingLastPathComponent().lastPathComponent else { return (artist, album) }
        // « 1959 - Kind of Blue (1959) », « Miles Davis - Kind of Blue ».
        let name = folder.replacing(/^\s*[\(\[]?\d{4}[\)\]]?\s*-?\s*|\s*[\(\[]\d{4}[\)\]]\s*$/, with: "")
        let pieces = name.split(separator: " - ", maxSplits: 1).map(String.init)
        return pieces.count == 2 ? (artist.isEmpty ? pieces[0] : artist, pieces[1]) : (artist, name)
    }

    /// Sépare une sélection en albums. Sans artiste d'album, le dossier départage deux albums du même nom.
    static func albums(in tracks: [Track]) -> [[Track]] {
        var order: [String] = [], groups: [String: [Track]] = [:]
        for track in tracks {
            let row = track.row
            let owner = row.album.isEmpty || row.albumArtist.isEmpty ? track.saved.url.deletingLastPathComponent().path : row.albumArtist
            let key = "\(row.album)\n\(owner)"
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(track)
        }
        return order.compactMap { groups[$0]?.sorted { $0.row.albumOrder < $1.row.albumOrder } }
    }
}

/// Les noms que les logiciels donnent quand ils ne savent rien : « Piste 01 », « Unknown Artist ».
nonisolated enum Placeholder {
    static func matches(_ text: String) -> Bool {
        let text = text.lowercased()
        return text.wholeMatch(of: /(piste|plage|track|audio ?track)[ _-]*\d+/) != nil
            || ["artiste inconnu", "album inconnu", "titre inconnu", "genre inconnu", "unknown", "unknown artist", "unknown album", "unknown title", "unknown genre"].contains(text)
    }
}
