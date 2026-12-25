import AppKit
import Foundation
import Observation
import TagKit

/// La bibliothèque : morceaux, playlists, et toutes les façons de les modifier.
/// Une modification reste en mémoire jusqu'à l'enregistrement, et s'annule avec ⌘Z.
@Observable
final class Library {
    struct Activity: Equatable {
        var label: String
        var done: Int
        var total: Int
    }

    struct Report: Identifiable {
        let id = UUID()
        var title: String
        var failures: [TrackFiles.Failure]
    }

    private(set) var tracks: [Track] = []
    private(set) var playlists: [Playlist] = []
    private(set) var smartPlaylists: [SmartPlaylist] = []
    private(set) var recipes: [Recipe] = []
    private(set) var folders: [URL] = []
    /// Augmente quand la composition ou le classement peut avoir changé, pas à chaque lettre tapée.
    private(set) var revision = 0
    private(set) var dirtyCount = 0
    private(set) var isLoaded = false
    /// Aucune bibliothèque n'attendait sur le disque : l'app sert pour la première fois.
    private(set) var isNew = false
    private(set) var activity: Activity?
    var report: Report?

    @ObservationIgnored var undoManager: UndoManager?
    @ObservationIgnored var writeOptions: () -> WriteOptions = { WriteOptions() }
    @ObservationIgnored private var ignoredPaths: Set<String> = []
    @ObservationIgnored private var positions: [UUID: Int] = [:]
    @ObservationIgnored private let storage: LibraryStorage
    @ObservationIgnored private lazy var loading = Task { await loadArchive() }
    @ObservationIgnored private var archiveVersion = 0
    @ObservationIgnored private var pendingArchive: Task<Void, Never>?
    @ObservationIgnored private var typing: (key: String, before: [UUID: Snapshot])?

    init(folder: URL = LibraryStorage.defaultFolder) {
        storage = LibraryStorage(folder: folder)
    }

    // MARK: - Accès

    subscript(id: UUID) -> Track? { positions[id].map { tracks[$0] } }

    func tracks(_ ids: some Sequence<UUID>) -> [Track] { ids.compactMap { self[$0] } }

    func playlist(_ id: UUID) -> Playlist? { playlists.first { $0.id == id } }

    func smartPlaylist(_ id: UUID) -> SmartPlaylist? { smartPlaylists.first { $0.id == id } }

    var dirtyIDs: [UUID] { tracks.filter(\.isDirty).map(\.id) }

    // MARK: - Chargement

    /// Un fichier ouvert au lancement et la fenêtre demandent tous deux la bibliothèque : elle n'est lue qu'une fois.
    func load() async { await loading.value }

    private func loadArchive() async {
        do {
            let stored = try await storage.load()
            let archive = stored ?? LibraryArchive()
            isNew = stored == nil
            tracks = archive.tracks.map {
                Track(id: $0.id, snapshot: $0.snapshot, info: $0.info, fileSize: $0.fileSize, modified: $0.modified, added: $0.added)
            }
            playlists = archive.playlists
            smartPlaylists = archive.smartPlaylists
            recipes = archive.recipes
            folders = archive.folders
            ignoredPaths = archive.ignoredPaths
        } catch {
            report = Report(title: String(localized: "La bibliothèque n’a pas pu être relue"), failures: [
                .init(name: "library.json", reason: String(localized: "\(error.localizedDescription) Une copie est gardée à côté."))
            ])
        }
        isLoaded = true
        structureChanged()
        await refresh()
    }

    private func structureChanged() {
        positions = Dictionary(uniqueKeysWithValues: tracks.indices.map { (tracks[$0].id, $0) })
        dirtyCount = tracks.count { $0.isDirty }
        revision += 1
        archiveSoon()
    }

    /// Regroupe les sauvegardes rapprochées en une seule.
    private func archiveSoon() {
        guard isLoaded else { return }
        pendingArchive?.cancel()
        // Une bibliothèque jetée entre-temps, comme celles des tests, ne doit pas revenir écrire son dossier.
        pendingArchive = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await self?.archiveNow()
        }
    }

    func archiveNow() async {
        guard isLoaded else { return }
        let (archive, version) = nextArchive()
        do {
            try await storage.save(archive, version: version)
        } catch {
            reportArchiveFailure(error)
        }
    }

    private func nextArchive() -> (LibraryArchive, version: Int) {
        archiveVersion += 1
        return (LibraryArchive(
            tracks: tracks.map {
                .init(id: $0.id, snapshot: $0.saved, info: $0.info, fileSize: $0.fileSize, modified: $0.modified, added: $0.added)
            },
            playlists: playlists, smartPlaylists: smartPlaylists, recipes: recipes, folders: folders,
            ignoredPaths: ignoredPaths
        ), archiveVersion)
    }

    private func reportArchiveFailure(_ error: any Error) {
        report = Report(title: String(localized: "La bibliothèque n’a pas pu être sauvegardée"), failures: [
            .init(name: "library.json", reason: error.localizedDescription)
        ])
    }

    /// Dernières écritures avant de quitter, sans rendre la main : la fermeture peut être demandée
    /// depuis une tâche du fil principal, qui bloquerait toute autre tâche. Rend `false` en cas d'échec.
    func finish(saving: Bool) -> Bool {
        guard isLoaded else { return true }
        pendingArchive?.cancel()
        endTyping()
        if saving {
            let targets = tracks.filter(\.isDirty), options = writeOptions()
            applySaved(targets.map { track in (track, Result { try TrackFiles.save(track.edited, over: track.saved, options: options) }) })
            if dirtyCount > 0 { return false }
        }
        let (archive, version) = nextArchive()
        do {
            try storage.saveNow(archive, version: version)
            return true
        } catch {
            reportArchiveFailure(error)
            return false
        }
    }

    // MARK: - Ajout et retrait

    /// Ajoute fichiers, dossiers et playlists. Rend les morceaux correspondants, déjà connus compris.
    @discardableResult
    func add(_ urls: [URL]) async -> [UUID] {
        let found = await TrackFiles.scan(urls)
        // Un dossier déjà couvert par un autre n'a pas besoin d'être suivi deux fois.
        for folder in found.folders where !folders.contains(where: { folder.path.hasPrefix($0.path + "/") || folder == $0 }) {
            folders.append(folder)
        }
        ignoredPaths.subtract(found.audio.map(\.path))
        let ids = await addFiles(found.audio)
        for list in found.playlists { await importPlaylist(list) }
        return ids
    }

    private func addFiles(_ urls: [URL]) async -> [UUID] {
        var known = Dictionary(tracks.map { ($0.saved.url.standardizedFileURL.path, $0.id) }, uniquingKeysWith: { first, _ in first })
        var seen: Set<String> = []
        let new = urls.filter { known[$0.path] == nil && seen.insert($0.path).inserted }
        if !new.isEmpty {
            activity = Activity(label: String(localized: "Lecture des morceaux"), done: 0, total: new.count)
            let results = await TrackFiles.forEach(new, progress: { await self.advance(to: $0) }, { url in
                (url, Result { try TrackFiles.load(url) })
            })
            let now = Date()
            var failures: [TrackFiles.Failure] = []
            for (url, result) in results {
                switch result {
                case .success(let loaded):
                    let track = Track(
                        snapshot: loaded.snapshot, info: loaded.info, fileSize: loaded.fileSize,
                        modified: loaded.modified, added: now
                    )
                    tracks.append(track)
                    known[url.path] = track.id
                case .failure(let error):
                    failures.append(.init(name: url.lastPathComponent, reason: error.localizedDescription))
                }
            }
            activity = nil
            if !failures.isEmpty { report = Report(title: String(localized: "Certains fichiers n’ont pas pu être lus"), failures: failures) }
        }
        structureChanged()
        return urls.compactMap { known[$0.path] }
    }

    private func advance(to done: Int) { activity?.done = done }

    /// Retire des morceaux de la bibliothèque ; les fichiers restent où ils sont.
    func remove(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        endTyping()
        ignoredPaths.formUnion(tracks(ids).map(\.saved.url.standardizedFileURL.path))
        replaceState(
            named: String(localized: "Retirer de la bibliothèque"),
            tracks: tracks.filter { !ids.contains($0.id) },
            playlists: playlists.map { list in
                var list = list
                list.trackIDs.removeAll { ids.contains($0) }
                return list
            }
        )
    }

    private func replaceState(named name: String, tracks: [Track], playlists: [Playlist]) {
        let old = (self.tracks, self.playlists)
        self.tracks = tracks
        self.playlists = playlists
        structureChanged()
        undoManager?.registerUndo(withTarget: self) { library in
            MainActor.assumeIsolated { library.replaceState(named: name, tracks: old.0, playlists: old.1) }
        }
        undoManager?.setActionName(name)
    }

    func removeFolder(_ url: URL, withTracks: Bool) {
        folders.removeAll { $0 == url }
        if withTracks {
            let prefix = url.path(percentEncoded: false)
            remove(Set(tracks.filter { $0.url.path(percentEncoded: false).hasPrefix(prefix) }.map(\.id)))
        }
        archiveSoon()
    }

    /// Relit ce qui a changé sur le disque et cherche les nouveautés dans les dossiers suivis.
    func refresh() async {
        let stored = tracks.map { (id: $0.id, url: $0.saved.url, size: $0.fileSize, modified: $0.modified, wasMissing: $0.problem != nil) }
        enum Outcome: Sendable { case same, missing, changed(TrackFiles.Loaded), unreadable(String) }
        let outcomes = await TrackFiles.forEach(stored) { item -> Outcome in
            guard TrackFiles.exists(item.url) else { return .missing }
            let (size, modified) = TrackFiles.attributes(of: item.url)
            let isSame = size == item.size && abs(modified.timeIntervalSince(item.modified)) < 1
            if isSame, !item.wasMissing { return .same }
            do { return .changed(try TrackFiles.load(item.url)) } catch { return .unreadable(error.localizedDescription) }
        }
        var hasChanges = false
        for (item, outcome) in zip(stored, outcomes) {
            // Enregistré pendant qu'on relisait : ce qu'on a lu est déjà périmé.
            guard let index = positions[item.id], tracks[index].saved.url == item.url, tracks[index].modified == item.modified else { continue }
            switch outcome {
            case .same: continue
            case .missing: tracks[index].markMissing(String(localized: "Fichier introuvable"))
            case .unreadable(let reason): tracks[index].markMissing(reason)
            case .changed(let loaded):
                // Une modification en attente l'emporte sur le changement extérieur.
                guard !tracks[index].isDirty else { continue }
                tracks[index].reload(loaded.snapshot, info: loaded.info, fileSize: loaded.fileSize, modified: loaded.modified)
            }
            hasChanges = true
        }
        if hasChanges { structureChanged() }

        let folders = folders
        guard !folders.isEmpty else { return }
        let found = await TrackFiles.scan(folders).audio
        let known = Set(tracks.flatMap { [$0.saved.url.path, $0.url.path] })
        let new = found.filter { !known.contains($0.path) && !ignoredPaths.contains($0.path) }
        if !new.isEmpty { _ = await addFiles(new) }
    }

    /// Retrouve des fichiers absents par leur nom dans un dossier.
    func relocate(_ ids: Set<UUID>, in folder: URL) async {
        let found = await TrackFiles.scan([folder]).audio
        let byName = Dictionary(found.map { ($0.lastPathComponent.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        var lost: [TrackFiles.Failure] = []
        for id in ids {
            guard let index = positions[id], tracks[index].problem != nil else { continue }
            let name = tracks[index].saved.url.lastPathComponent
            if let url = byName[name.lowercased()], let loaded = try? TrackFiles.load(url) {
                tracks[index].reload(loaded.snapshot, info: loaded.info, fileSize: loaded.fileSize, modified: loaded.modified)
            } else {
                lost.append(.init(name: name, reason: String(localized: "Absent de « \(folder.lastPathComponent) »")))
            }
        }
        structureChanged()
        if !lost.isEmpty { report = Report(title: String(localized: "Certains fichiers restent introuvables"), failures: lost) }
    }

    // MARK: - Modification des tags

    /// Modifie des morceaux d'un coup, en une seule étape d'annulation.
    func edit(_ ids: some Sequence<UUID>, named name: String, _ change: (inout AudioTags) -> Void) {
        endTyping()
        var new: [UUID: Snapshot] = [:]
        for id in ids {
            guard var snapshot = self[id]?.edited else { continue }
            change(&snapshot.tags)
            new[id] = snapshot
        }
        apply(new, named: name)
    }

    func apply(_ snapshots: [UUID: Snapshot], named name: String) {
        endTyping()
        var old: [UUID: Snapshot] = [:]
        for (id, snapshot) in snapshots {
            guard let index = positions[id], tracks[index].edited != snapshot else { continue }
            old[id] = tracks[index].edited
            tracks[index].edit(snapshot)
        }
        guard !old.isEmpty else { return }
        structureChanged()
        undoManager?.registerUndo(withTarget: self) { library in
            MainActor.assumeIsolated { library.apply(old, named: name) }
        }
        undoManager?.setActionName(name)
    }

    /// Modification au fil de la frappe : visible tout de suite, mais une seule étape d'annulation
    /// pour toute la saisie, et le tableau ne se retrie pas pendant qu'on tape.
    func type(_ ids: [UUID], key: String, _ change: (inout Snapshot) -> Void) {
        let key = key + ids.map(\.uuidString).joined()
        if typing?.key != key {
            endTyping()
            typing = (key, Dictionary(uniqueKeysWithValues: tracks(ids).map { ($0.id, $0.edited) }))
        }
        for id in ids {
            guard let index = positions[id] else { continue }
            var snapshot = tracks[index].edited
            change(&snapshot)
            if snapshot != tracks[index].edited { tracks[index].edit(snapshot) }
        }
        dirtyCount = tracks.count { $0.isDirty }
    }

    var isTyping: Bool { typing != nil }

    func endTyping() {
        guard let (_, before) = typing else { return }
        typing = nil
        let old = before.filter { self[$0.key]?.edited != $0.value }
        guard !old.isEmpty else { return }
        structureChanged()
        undoManager?.registerUndo(withTarget: self) { library in
            MainActor.assumeIsolated { library.apply(old, named: String(localized: "Saisie")) }
        }
        undoManager?.setActionName(String(localized: "Saisie"))
    }

    func revert(_ ids: some Sequence<UUID>) {
        let saved = tracks(ids).filter(\.isDirty).map { ($0.id, $0.saved) }
        apply(Dictionary(uniqueKeysWithValues: saved), named: String(localized: "Revenir à la version enregistrée"))
    }

    // MARK: - Enregistrement

    func save(_ ids: [UUID]? = nil) async {
        endTyping()
        guard activity == nil else { return }
        let targets = tracks(ids ?? dirtyIDs).filter(\.isDirty)
        guard !targets.isEmpty else { return }
        activity = Activity(label: String(localized: "Enregistrement"), done: 0, total: targets.count)
        let options = writeOptions()
        let results = await TrackFiles.forEach(targets, limit: 4, progress: { await self.advance(to: $0) }, { track in
            (track, Result { try TrackFiles.save(track.edited, over: track.saved, options: options) })
        })
        activity = nil
        applySaved(results)
        await archiveNow()
    }

    private func applySaved(_ results: [(Track, Result<TrackFiles.Loaded, any Error>)]) {
        var failures: [TrackFiles.Failure] = []
        for (track, result) in results {
            guard let index = positions[track.id] else { continue }
            switch result {
            case .success(let loaded):
                let current = tracks[index].edited
                tracks[index].reload(loaded.snapshot, info: loaded.info, fileSize: loaded.fileSize, modified: loaded.modified)
                // On a continué à taper pendant l'écriture : on garde cette suite.
                if current != track.edited { tracks[index].edit(current) }
            case .failure(let error):
                if case TagError.missingFile = error { tracks[index].markMissing(String(localized: "Fichier introuvable")) }
                failures.append(.init(name: track.saved.url.lastPathComponent, reason: error.localizedDescription))
            }
        }
        structureChanged()
        if !failures.isEmpty { report = Report(title: String(localized: "Certains morceaux n’ont pas pu être enregistrés"), failures: failures) }
    }

}

// MARK: - Playlists et recettes

extension Library {
    private func setPlaylists(_ new: [Playlist], named name: String) {
        guard new != playlists else { return }
        let old = playlists
        playlists = new
        revision += 1
        archiveSoon()
        undoManager?.registerUndo(withTarget: self) { library in
            MainActor.assumeIsolated { library.setPlaylists(old, named: name) }
        }
        undoManager?.setActionName(name)
    }

    @discardableResult
    func createPlaylist(named name: String = String(localized: "Nouvelle playlist"), with ids: [UUID] = []) -> UUID {
        var list = Playlist(name: freeName(name, among: playlists.map(\.name)))
        list.insert(ids)
        setPlaylists(playlists + [list], named: String(localized: "Créer une playlist"))
        return list.id
    }

    func updatePlaylist(_ id: UUID, named action: String, _ change: (inout Playlist) -> Void) {
        setPlaylists(playlists.map { list in
            guard list.id == id else { return list }
            var list = list
            change(&list)
            return list
        }, named: action)
    }

    func deletePlaylist(_ id: UUID) {
        setPlaylists(playlists.filter { $0.id != id }, named: String(localized: "Supprimer la playlist"))
    }

    func movePlaylists(from source: IndexSet, to destination: Int) {
        var new = playlists
        let moved = source.map { new[$0] }
        let target = destination - source.count { $0 < destination }
        for index in source.reversed() { new.remove(at: index) }
        new.insert(contentsOf: moved, at: target)
        setPlaylists(new, named: String(localized: "Ordonner les playlists"))
    }

    /// Ajoute des fichiers à une playlist, en les faisant entrer dans la bibliothèque si besoin.
    func addFiles(_ urls: [URL], toPlaylist id: UUID, at index: Int? = nil) async {
        let ids = await add(urls)
        updatePlaylist(id, named: String(localized: "Ajouter à la playlist")) { $0.insert(ids, at: index) }
    }

    @discardableResult
    func importPlaylist(_ url: URL) async -> UUID? {
        do {
            let list = try M3U(contentsOf: url)
            let files = list.entries.map(\.url)
            let present = files.filter { $0.isFileURL && TrackFiles.exists($0) && TagFile.isSupported($0) }
            let ids = await addFiles(present.map(\.standardizedFileURL))
            let id = createPlaylist(named: list.name, with: ids)
            let absent = files.filter { !present.contains($0) }
            if !absent.isEmpty {
                report = Report(title: String(localized: "Des morceaux de « \(list.name) » manquent"), failures: absent.map {
                    .init(name: $0.lastPathComponent, reason: $0.isFileURL ? $0.path(percentEncoded: false) : String(localized: "Adresse en ligne"))
                })
            }
            return id
        } catch {
            report = Report(title: String(localized: "La playlist n’a pas pu être lue"), failures: [
                .init(name: url.lastPathComponent, reason: error.localizedDescription)
            ])
            return nil
        }
    }

    func saveSmartPlaylist(_ list: SmartPlaylist) {
        if let index = smartPlaylists.firstIndex(where: { $0.id == list.id }) {
            smartPlaylists[index] = list
        } else {
            smartPlaylists.append(list)
        }
        revision += 1
        archiveSoon()
    }

    func deleteSmartPlaylist(_ id: UUID) {
        smartPlaylists.removeAll { $0.id == id }
        revision += 1
        archiveSoon()
    }

    func saveRecipe(named name: String, _ operations: [BatchOperation]) {
        recipes.removeAll { $0.name == name }
        recipes.append(Recipe(name: name, operations: operations))
        archiveSoon()
    }

    func deleteRecipe(_ id: UUID) {
        recipes.removeAll { $0.id == id }
        archiveSoon()
    }

    private func freeName(_ name: String, among names: [String]) -> String {
        guard names.contains(name) else { return name }
        return (2...).lazy.map { "\(name) \($0)" }.first { !names.contains($0) } ?? name
    }
}
