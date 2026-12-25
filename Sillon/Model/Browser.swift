import Foundation
import Observation
import TagKit

/// Ce que montre la fenêtre : la rubrique choisie, le filtre, le tri et la sélection.
@Observable
final class Browser {
    enum Section: Hashable {
        case tracks, recent, unsaved, incomplete, duplicates
        case albums, artists, genres
        case album(AlbumKey), artist(String), genre(String)
        case folder(URL), playlist(UUID), smartPlaylist(UUID)

        /// Rubriques présentées en vignettes.
        var grouping: Grouping? {
            switch self {
            case .albums: .album
            case .artists: .artist
            case .genres: .genre
            default: nil
            }
        }
    }

    enum Grouping { case album, artist, genre }

    /// Une vignette : un album, un artiste ou un genre.
    struct Group: Identifiable, Equatable {
        var id: Section
        var title: String
        var subtitle: String
        var trackIDs: [UUID]
        var covers: [TrackRow]
    }

    var section = Section.tracks { didSet { if section != oldValue { sectionChanged(from: oldValue) } } }
    var search = "" { didSet { if search != oldValue { update() } } }
    var sortOrder = [KeyPathComparator(\TrackRow.albumOrder)] { didSet { if sortOrder != oldValue { update() } } }
    var selection: Set<UUID> = [] { didSet { if selection != oldValue { library.endTyping() } } }
    /// Informations manquantes cherchées dans « À compléter ». Vide : n'importe laquelle.
    var missingFilter: Set<MissingInfo> = [] { didSet { if missingFilter != oldValue { update() } } }

    private(set) var rowIDs: [UUID] = []
    private(set) var groups: [Group] = []
    private(set) var incompleteCount = 0
    private(set) var duplicateCount = 0
    /// Rubrique d'où l'on a ouvert un album ou un artiste.
    private(set) var parent: Section?

    @ObservationIgnored let library: Library

    init(library: Library) { self.library = library }

    var rows: [TrackRow] { library.tracks(rowIDs).map(\.row) }

    /// Morceaux sélectionnés, dans l'ordre affiché.
    var selectedIDs: [UUID] {
        guard !selection.isEmpty else { return [] }
        let visible = section.grouping == nil ? rowIDs : groups.flatMap(\.trackIDs)
        var seen: Set<UUID> = []
        return visible.filter { selection.contains($0) && seen.insert($0).inserted }
    }

    var selectedTracks: [Track] { library.tracks(selectedIDs) }

    /// Cible d'une action : la sélection, ou tout ce qui est affiché.
    var targetIDs: [UUID] { selection.isEmpty ? rowIDs : selectedIDs }

    var isPlaylistOrder: Bool {
        guard case .playlist = section else { return false }
        return sortOrder.isEmpty && search.isEmpty
    }

    // MARK: - Navigation

    func open(_ section: Section) {
        let origin = self.section
        self.section = section
        parent = origin.grouping == nil ? parent : origin
    }

    func goBack() {
        if let parent { section = parent }
    }

    private func sectionChanged(from old: Section) {
        library.endTyping()
        selection = []
        switch section {
        case .album, .artist, .genre: break
        default: parent = nil
        }
        switch section {
        case .playlist: sortOrder = []
        case .recent: sortOrder = [KeyPathComparator(\.added, order: .reverse)]
        default: if sortOrder.isEmpty || old == .recent { sortOrder = [KeyPathComparator(\.albumOrder)] }
        }
        update()
    }

    // MARK: - Calcul

    func update() {
        let all = library.tracks
        incompleteCount = all.count { !$0.row.missing.isEmpty }
        let duplicates = Self.duplicates(in: all)
        duplicateCount = duplicates.count

        if let grouping = section.grouping {
            groups = Self.groups(all.map(\.row).filter { matchesSearch($0) }, by: grouping)
            rowIDs = []
            selection.formIntersection(groups.flatMap(\.trackIDs))
            return
        }
        groups = []
        var rows = content(all, duplicates: duplicates).filter { matchesSearch($0) }
        if section == .duplicates {
            rowIDs = rows.map(\.id)
        } else {
            if !sortOrder.isEmpty { rows.sort(using: sortOrder) }
            rowIDs = rows.map(\.id)
        }
        selection.formIntersection(rowIDs)
    }

    private func content(_ all: [Track], duplicates: [TrackRow]) -> [TrackRow] {
        switch section {
        case .tracks, .albums, .artists, .genres: return all.map(\.row)
        case .recent:
            let limit = Date().addingTimeInterval(-30 * 86400)
            return all.map(\.row).filter { $0.added > limit }
        case .unsaved: return all.map(\.row).filter(\.isDirty)
        case .incomplete:
            return all.map(\.row).filter { row in
                missingFilter.isEmpty ? !row.missing.isEmpty : !row.missing.isDisjoint(with: missingFilter)
            }
        case .duplicates: return duplicates
        case .album(let key): return all.map(\.row).filter { $0.albumKey == key }
        case .artist(let name): return all.map(\.row).filter { $0.albumKey.artist == name || $0.artist == name }
        case .genre(let name): return all.filter { $0.tags.list(.genre).contains(name) }.map(\.row)
        case .folder(let url):
            let prefix = url.path(percentEncoded: false)
            return all.map(\.row).filter { $0.url.path(percentEncoded: false).hasPrefix(prefix) }
        case .playlist(let id): return library.tracks(library.playlist(id)?.trackIDs ?? []).map(\.row)
        case .smartPlaylist(let id):
            guard let list = library.smartPlaylist(id) else { return [] }
            return all.filter { list.matches($0) }.map(\.row)
        }
    }

    private func matchesSearch(_ row: TrackRow) -> Bool {
        let words = search.split(separator: " ")
        guard !words.isEmpty else { return true }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return words.allSatisfy { word in
            [row.title, row.artist, row.album, row.albumArtist, row.genre, row.composer, row.fileName, row.comment]
                .contains { $0.range(of: word, options: options) != nil }
        }
    }

    /// Même artiste, même titre, à trois secondes près : sans doute le même morceau.
    nonisolated static func duplicates(in tracks: [Track]) -> [TrackRow] {
        func normalized(_ text: String) -> String {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
        }
        let named = tracks.map(\.row).filter { !$0.title.isEmpty }
        let groups = Dictionary(grouping: named) { normalized($0.artist) + "\u{1F}" + normalized($0.title) }
        return groups.sorted { $0.key < $1.key }.flatMap { _, rows -> [TrackRow] in
            let sorted = rows.sorted { $0.duration < $1.duration }
            return sorted.enumerated().filter { index, row in
                let previous = index > 0 ? row.duration - sorted[index - 1].duration : .infinity
                let next = index + 1 < sorted.count ? sorted[index + 1].duration - row.duration : .infinity
                return min(previous, next) <= 3
            }.map(\.element)
        }
    }

    nonisolated static func groups(_ rows: [TrackRow], by grouping: Grouping) -> [Group] {
        switch grouping {
        case .album:
            return Dictionary(grouping: rows.filter { !$0.album.isEmpty }, by: \.albumKey).map { key, rows in
                let rows = rows.sorted { $0.albumOrder < $1.albumOrder }
                let year = rows.map(\.year).max() ?? 0
                let artist = key.artist.isEmpty ? "Artiste inconnu" : key.artist
                return Group(
                    id: .album(key), title: key.title, subtitle: year > 0 ? "\(artist) · \(String(year))" : artist,
                    trackIDs: rows.map(\.id), covers: Array(rows.filter { $0.cover != nil }.prefix(1))
                )
            }.sorted { ($0.title, $0.subtitle).0.localizedStandardCompare($1.title) == .orderedAscending }
        case .artist:
            return named(rows, by: { [$0.albumKey.artist] }, section: Section.artist)
        case .genre:
            return named(rows, by: { $0.genre.components(separatedBy: AudioTags.separator) }, section: Section.genre)
        }
    }

    private nonisolated static func named(
        _ rows: [TrackRow], by names: (TrackRow) -> [String], section: (String) -> Section
    ) -> [Group] {
        var groups: [String: [TrackRow]] = [:]
        for row in rows { for name in names(row) where !name.isEmpty { groups[name, default: []].append(row) } }
        return groups.map { name, rows in
            let rows = rows.sorted { $0.albumOrder < $1.albumOrder }
            var seen: Set<String> = []
            let covers = rows.filter { row in row.cover.map { seen.insert($0.hash).inserted } ?? false }
            let albums = Set(rows.filter { !$0.album.isEmpty }.map(\.albumKey)).count
            let count = Formats.tracks(rows.count)
            return Group(
                id: section(name), title: name,
                subtitle: albums > 0 ? "\(albums) \(albums > 1 ? "albums" : "album") · \(count)" : count,
                trackIDs: rows.map(\.id), covers: Array(covers.prefix(4))
            )
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}
