import Foundation
import Observation
import TagKit

/// Reconnaît des morceaux au son : Shazam les identifie, MusicBrainz donne de quoi remplir leurs tags.
/// Rien ne change dans la bibliothèque avant `result`.
@Observable
final class TrackRecognition {
    enum Status: Equatable {
        case waiting, listening
        case found(OnlineSong)
        /// Shazam connaît ce morceau, MusicBrainz non.
        case unlisted
        case unknown
        case failed(String)

        var isPending: Bool { self == .waiting || self == .listening }
    }

    typealias Listen = @Sendable (URL) async throws -> HeardSong?

    /// Ce qu'un morceau seul permet de remplir. Le reste demande l'album entier.
    static let choices: [AlbumCompletion.Part] = [.titles, .artists, .album, .numbers, .date]
    /// Écoutes menées ensemble : lire et réduire le son prend l'essentiel du temps.
    private static let depth = 3

    let tracks: [Track]
    private(set) var statuses: [UUID: Status]
    /// Ce que Shazam a reconnu. Reste acquis quand la suite échoue : reprendre ne réécoute pas.
    private(set) var heard: [UUID: HeardSong] = [:]
    private(set) var isRunning = false
    /// Morceaux que l'utilisateur ne veut pas changer.
    var excluded: Set<UUID> = []
    var parts = Set(choices)
    /// Remplace aussi ce qui est déjà rempli.
    var replaces = false

    @ObservationIgnored private let catalog: AlbumCatalog
    @ObservationIgnored private let listen: Listen
    @ObservationIgnored private(set) var work: Task<Void, Never>?

    init(tracks: [Track], catalog: AlbumCatalog = .shared, listen: @escaping Listen = SongListener.listen) {
        self.tracks = tracks
        self.catalog = catalog
        self.listen = listen
        statuses = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, .waiting) })
    }

    // MARK: - Écouter

    /// Écoute ce qui ne l'a pas encore été, et ce qui a échoué.
    func start() {
        guard !isRunning else { return }
        let queue = tracks.filter { track in
            if case .failed = statuses[track.id] { true } else { statuses[track.id]?.isPending == true }
        }
        isRunning = true
        work = Task {
            await withTaskGroup(of: Void.self) { group in
                var rest = queue.makeIterator()
                func next() {
                    guard !Task.isCancelled, let track = rest.next() else { return }
                    group.addTask { await self.recognize(track) }
                }
                for _ in 0..<Self.depth { next() }
                while await group.next() != nil { next() }
            }
            isRunning = false
        }
    }

    func stop() { work?.cancel() }

    private func recognize(_ track: Track) async {
        statuses[track.id] = .listening
        do {
            if heard[track.id] == nil { heard[track.id] = try await listen(track.saved.url) }
            guard let known = heard[track.id] else { return statuses[track.id] = .unknown }
            let song = try await catalog.song(known, duration: track.info.duration, knownAlbum: track.tags[.album])
            statuses[track.id] = song.map { .found($0) } ?? .unlisted
        } catch {
            // Arrêté en route : ce morceau reste à écouter.
            statuses[track.id] = Task.isCancelled ? .waiting : .failed(error.localizedDescription)
        }
    }

    // MARK: - Résultat

    var listenedCount: Int { statuses.values.count { !$0.isPending } }
    var recognizedCount: Int { statuses.count { !$0.value.isPending && heard[$0.key] != nil } }
    var hasFailures: Bool { statuses.values.contains { if case .failed = $0 { true } else { false } } }

    /// Les morceaux à changer, prêts pour `Library.apply`.
    var result: [UUID: Snapshot] {
        Dictionary(uniqueKeysWithValues: tracks.compactMap { track in
            excluded.contains(track.id) ? nil : completed(track).map { (track.id, $0) }
        })
    }

    /// Le morceau une fois rempli, ou `nil` s'il ne change pas.
    func completed(_ track: Track) -> Snapshot? {
        guard case .found(let song) = statuses[track.id] else { return nil }
        var snapshot = track.edited
        fill(&snapshot.tags, with: song)
        return snapshot == track.edited ? nil : snapshot
    }

    private func fill(_ tags: inout AudioTags, with song: OnlineSong) {
        func set(_ field: TagField, _ value: String) { tags.fill(field, value, replacing: replaces) }
        if parts.contains(.titles) {
            set(.title, song.title)
            set(.isrc, song.isrc)
        }
        if parts.contains(.artists) { set(.artist, song.artist) }
        // Un numéro ou un artiste d'album n'a de sens qu'avec l'album dont il vient.
        let isSameAlbum = replaces && parts.contains(.album) || tags[.album].isEmpty || Placeholder.matches(tags[.album])
            || TrackMatcher.Fingerprint(tags[.album]).similarity(to: .init(song.album)) > 0.8
        if isSameAlbum {
            if parts.contains(.album) { set(.album, song.album) }
            if parts.contains(.artists) {
                set(.albumArtist, song.albumArtist)
                if song.albumArtist == "Various Artists" { tags.isCompilation = true }
            }
            if parts.contains(.numbers) {
                set(.trackNumber, song.number > 0 ? String(song.number) : "")
                set(.trackTotal, song.total > 0 ? String(song.total) : "")
                set(.discNumber, song.disc > 0 ? String(song.disc) : "")
            }
        }
        if parts.contains(.date) { set(.date, song.date) }
    }
}

extension AudioTags {
    /// Remplit un champ vide, ou qui porte un nom par défaut. Avec `replacing`, remplace aussi le reste.
    mutating func fill(_ field: TagField, _ value: String, replacing: Bool) {
        if !value.isEmpty, replacing || self[field].isEmpty || Placeholder.matches(self[field]) { self[field] = value }
    }
}
