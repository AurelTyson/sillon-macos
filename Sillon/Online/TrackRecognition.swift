import Foundation
import Observation
import TagKit

/// Reconnaît des morceaux au son avec Shazam, et prépare leurs tags. MusicBrainz aide quand Shazam ignore l'album.
/// Rien ne change dans la bibliothèque avant `result`.
@Observable
final class TrackRecognition {
    enum Status: Equatable {
        case waiting, listening, unknown
        case found(OnlineSong)
        case failed(String)

        var isPending: Bool { self == .waiting || self == .listening }
    }

    typealias Listen = @Sendable (URL) async throws -> OnlineSong?
    typealias Download = @Sendable (URL) async throws -> Data

    static let choices: [AlbumCompletion.Part] = [.titles, .artists, .album, .numbers, .date, .genre, .cover]
    /// Écoutes menées ensemble : lire et réduire le son prend l'essentiel du temps.
    private static let depth = 3

    let tracks: [Track]
    private(set) var statuses: [UUID: Status]
    private(set) var isRunning = false
    /// Morceaux que l'utilisateur ne veut pas changer.
    var excluded: Set<UUID> = []
    var parts = Set(choices)
    /// Remplace aussi ce qui est déjà rempli : un fichier téléchargé a presque toujours un titre, souvent mauvais.
    var replaces = true

    @ObservationIgnored private let catalog: AlbumCatalog
    @ObservationIgnored private let listen: Listen
    @ObservationIgnored private let download: Download
    /// Une pochette sert à tous les morceaux de l'album.
    @ObservationIgnored private var covers: [URL: Task<Artwork?, Never>] = [:]
    @ObservationIgnored private(set) var work: Task<Void, Never>?

    init(
        tracks: [Track], catalog: AlbumCatalog = .shared, listen: @escaping Listen = SongListener.listen,
        download: @escaping Download = { try await URLSession.shared.data(from: $0).0 }
    ) {
        self.tracks = tracks
        self.catalog = catalog
        self.listen = listen
        self.download = download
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

    func stop() {
        work?.cancel()
        // Partagées entre plusieurs morceaux, les pochettes ne s'arrêtent pas avec eux.
        covers.values.forEach { $0.cancel() }
    }

    private func recognize(_ track: Track) async {
        statuses[track.id] = .listening
        do {
            guard var song = try await listen(track.saved.url) else { return statuses[track.id] = .unknown }
            // Sans réponse de MusicBrainz, ce que dit Shazam suffit.
            if song.album.isEmpty,
               let known = try? await catalog.song(song, duration: track.info.duration, knownAlbum: track.tags[.album]) {
                song.addAlbum(from: known)
            }
            if let url = song.coverURL { song.cover = await cover(at: url) }
            try Task.checkCancellation()
            statuses[track.id] = .found(song)
        } catch {
            // Arrêté en route : ce morceau reste à écouter.
            statuses[track.id] = Task.isCancelled ? .waiting : .failed(error.localizedDescription)
        }
    }

    private func cover(at url: URL) async -> Artwork? {
        let task = covers[url] ?? Task { [download] in
            guard let data = try? await download(url) else { return nil }
            return ArtworkLoader.importImage(data)
        }
        covers[url] = task
        let cover = await task.value
        // Un échec ne doit pas priver de pochette les morceaux suivants.
        if cover == nil { covers[url] = nil }
        return cover
    }

    // MARK: - Résultat

    var listenedCount: Int { statuses.values.count { !$0.isPending } }
    var recognizedCount: Int { statuses.values.count { if case .found = $0 { true } else { false } } }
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
        if parts.contains(.artists) {
            set(.artist, song.artist)
            set(.composer, song.composer)
        }
        if parts.contains(.genre) { set(.genre, song.genre) }
        // Un numéro, un artiste d'album ou une pochette n'a de sens qu'avec l'album dont il vient.
        let isOtherAlbum = !tags[.album].isEmpty && !Placeholder.matches(tags[.album])
            && TrackMatcher.Fingerprint(tags[.album]).similarity(to: .init(song.album)) <= 0.8
        if !isOtherAlbum || replaces && parts.contains(.album) {
            if isOtherAlbum, !song.album.isEmpty { clearAlbum(&tags) }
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
            if parts.contains(.cover), let cover = song.cover { tags.fill(cover, replacing: replaces) }
        }
        if parts.contains(.date) { set(.date, song.date) }
    }

    /// Le morceau change d'album : ce que Shazam ne dit pas du nouveau ne doit pas rester de l'ancien.
    private func clearAlbum(_ tags: inout AudioTags) {
        if parts.contains(.artists) {
            tags[.albumArtist] = ""
            tags.isCompilation = false
        }
        if parts.contains(.numbers) {
            for field in [TagField.trackNumber, .trackTotal, .discNumber, .discTotal] { tags[field] = "" }
        }
    }
}

extension AudioTags {
    /// Remplit un champ vide, ou qui porte un nom par défaut. Avec `replacing`, remplace aussi le reste.
    mutating func fill(_ field: TagField, _ value: String, replacing: Bool) {
        if !value.isEmpty, replacing || self[field].isEmpty || Placeholder.matches(self[field]) { self[field] = value }
    }

    /// Pose une pochette sur un morceau qui n'a pas d'image, ou remplace la sienne en gardant les autres images.
    mutating func fill(_ cover: Artwork, replacing: Bool) {
        if replacing || artworks.isEmpty { artworks = [cover] + artworks.filter { $0.kind != .frontCover } }
    }
}
