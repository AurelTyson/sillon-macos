import Foundation
import TagKit

/// Ce que l'assistant demande n'est pas possible. Le message lui est rendu tel quel, pour qu'il se corrige.
nonisolated struct AssistantError: LocalizedError {
    let errorDescription: String?

    init(_ message: String) { errorDescription = message }
}

/// La bibliothèque vue par l'assistant. `library.json` n'est jamais écrit d'ici : l'app, peut-être ouverte, le tient à jour.
/// Tout y est synchrone, pour que deux demandes ne se croisent pas sur un même fichier.
actor AssistantCatalog {
    /// Au-delà, l'aperçu devient illisible et une erreur coûte cher.
    static let limit = 200

    private let folder: URL
    /// Morceaux relus depuis que l'app a écrit sa bibliothèque, par chemin.
    private var fresh: [String: Track] = [:]

    init(folder: URL) { self.folder = folder }

    struct Contents: Sendable {
        let archive: LibraryArchive
        /// Dans l'ordre d'écoute. Les fichiers disparus n'y sont pas.
        let tracks: [Track]
        private let byPath: [String: Int]

        init(archive: LibraryArchive, tracks: [Track]) {
            self.archive = archive
            self.tracks = tracks.sorted { $0.row.albumOrder < $1.row.albumOrder }
            byPath = Dictionary(self.tracks.enumerated().map { ($1.saved.url.path, $0) }, uniquingKeysWith: { first, _ in first })
        }

        /// Les morceaux demandés, dans l'ordre et sans doublon. Un chemin hors de la bibliothèque est refusé.
        func tracks(at paths: [String]) throws -> [Track] {
            guard !paths.isEmpty else { throw AssistantError(String(localized: "Aucun chemin donné.")) }
            var seen: Set<Int> = [], unknown: [String] = []
            for path in paths {
                guard let index = byPath[URL(filePath: path).standardizedFileURL.path] else { unknown.append(path); continue }
                seen.insert(index)
            }
            guard unknown.isEmpty else {
                let names = unknown.prefix(5).joined(separator: ", ")
                throw AssistantError(String(localized: "Pas dans la bibliothèque de Sillon : \(names). Reprends les chemins donnés par search_library."))
            }
            guard seen.count <= AssistantCatalog.limit else {
                throw AssistantError(String(localized: "\(seen.count) morceaux d'un coup, c'est trop : \(AssistantCatalog.limit) au plus par demande."))
            }
            var kept: Set<Int> = []
            return paths.compactMap { path in
                byPath[URL(filePath: path).standardizedFileURL.path].flatMap { kept.insert($0).inserted ? tracks[$0] : nil }
            }
        }

        func playlist(named name: String) throws -> [Track] {
            func isWanted(_ other: String) -> Bool { other.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
            if let list = archive.playlists.first(where: { isWanted($0.name) }) {
                let byID = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                return list.trackIDs.compactMap { byID[$0] }
            }
            if let list = archive.smartPlaylists.first(where: { isWanted($0.name) }) { return tracks.filter { list.matches($0) } }
            throw AssistantError(String(localized: "Aucune playlist « \(name) ». Demande list_playlists pour voir leurs noms."))
        }
    }

    /// La bibliothèque de l'app, complétée par ce qui a changé sur le disque depuis.
    func contents() throws -> Contents {
        guard let archive = try LibraryStorage.peek(in: folder) else {
            throw AssistantError(String(localized: "Sillon n'a pas encore de bibliothèque. Ouvre l'app et ajoute un dossier de musique."))
        }
        var tracks = archive.tracks.compactMap { stored in
            current(Track(
                id: stored.id, snapshot: stored.snapshot, info: stored.info, fileSize: stored.fileSize, modified: stored.modified, added: stored.added
            ))
        }
        let known = Set(tracks.map(\.saved.url.path))
        tracks += TrackFiles.scanNow(archive.folders).audio
            .filter { !known.contains($0.path) && !archive.ignoredPaths.contains($0.path) }
            .compactMap(newcomer)
        return Contents(archive: archive, tracks: tracks)
    }

    /// Le morceau tel qu'il est sur le disque, ou `nil` si son fichier a disparu.
    private func current(_ track: Track) -> Track? {
        let url = track.saved.url
        guard TrackFiles.exists(url) else { return nil }
        if let copy = fresh[url.path], copy.id == track.id, isUpToDate(copy) { return copy }
        return isUpToDate(track) ? track : read(url, id: track.id, added: track.added)
    }

    private func newcomer(_ url: URL) -> Track? {
        if let copy = fresh[url.path], isUpToDate(copy) { return copy }
        return read(url, id: UUID(), added: Date())
    }

    private func isUpToDate(_ track: Track) -> Bool {
        let (size, modified) = TrackFiles.attributes(of: track.saved.url)
        return size == track.fileSize && modified == track.modified
    }

    private func read(_ url: URL, id: UUID, added: Date) -> Track? {
        guard let loaded = try? TrackFiles.load(url) else { return nil }
        return remember(loaded, id: id, added: added)
    }

    @discardableResult
    private func remember(_ loaded: TrackFiles.Loaded, id: UUID, added: Date) -> Track {
        let track = Track(id: id, snapshot: loaded.snapshot, info: loaded.info, fileSize: loaded.fileSize, modified: loaded.modified, added: added)
        fresh[loaded.snapshot.url.path] = track
        return track
    }

    // MARK: - Modifier

    /// Calcule des modifications et, si `applies`, les écrit. `change` rend les tags voulus, dans le même ordre.
    func edit(
        _ paths: [String], applies: Bool, options: WriteOptions, _ change: @Sendable ([Track]) throws -> [AudioTags]
    ) throws -> AssistantEdit {
        // Relus à l'instant : écrire d'après un souvenir remettrait d'anciennes valeurs.
        let tracks = try contents().tracks(at: paths).map { track in
            remember(try TrackFiles.load(track.saved.url), id: track.id, added: track.added)
        }
        // L'app reconnaît un fichier modifié à sa date. Sans elle, elle garderait les anciens tags et les réécrirait plus tard.
        var options = options
        options.keepModificationDate = false
        let wanted = try change(tracks)
        // Tous vérifiés avant d'écrire le premier : une étape peut calculer une valeur impossible, comme une note de 9.
        for (track, tags) in zip(tracks, wanted) {
            for field in TagField.allCases where tags[field] != track.saved.tags[field] { _ = try field.checked(tags[field]) }
        }
        var edit = AssistantEdit(applied: applies)
        for (track, tags) in zip(tracks, wanted) where tags != track.saved.tags {
            let path = track.saved.url.path
            do {
                var after = tags
                if applies {
                    let loaded = try TrackFiles.save(Snapshot(url: track.saved.url, tags: tags), over: track.saved, options: options)
                    remember(loaded, id: track.id, added: track.added)
                    after = loaded.snapshot.tags
                }
                edit.changes.append(.init(path: path, before: track.saved.tags, after: after))
            } catch {
                edit.failures.append(.init(path: path, reason: error.localizedDescription))
            }
        }
        edit.unchanged = tracks.count - edit.changes.count - edit.failures.count
        return edit
    }

    /// Écrit une playlist M3U8 dans un dossier suivi, sans jamais remplacer un fichier.
    func createPlaylist(named name: String, paths: [String], in subfolder: String?) throws -> (file: URL, count: Int) {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AssistantError(String(localized: "La playlist a besoin d'un nom.")) }
        let contents = try contents()
        let list = PlaylistExporter.List(name: name, tracks: try contents.tracks(at: paths))
        guard let root = contents.archive.folders.first else {
            throw AssistantError(String(localized: "Sillon ne suit aucun dossier où poser la playlist. Ajoute un dossier de musique dans l'app."))
        }
        var destination = root.standardizedFileURL
        if let subfolder {
            // Les liens symboliques sont résolus : aucun détour ne mène hors des dossiers suivis.
            let wanted = URL(filePath: subfolder, directoryHint: .isDirectory).resolvingSymlinksInPath()
            let isInside = contents.archive.folders.contains { (wanted.path + "/").hasPrefix($0.resolvingSymlinksInPath().path + "/") }
            guard isInside, (try? wanted.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
                throw AssistantError(String(localized: "« \(subfolder) » n'est pas un dossier suivi par Sillon."))
            }
            destination = wanted
        }
        let exporter = PlaylistExporter()
        let file = TrackFiles.free(destination.appending(path: exporter.fileName(for: list), directoryHint: .notDirectory))
        try exporter.write(list, to: file)
        return (file, list.entries.count)
    }
}
