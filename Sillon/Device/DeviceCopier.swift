import Foundation
import TagKit

/// Copie des morceaux et des playlists sur une carte, une clé ou un baladeur, en ne recopiant que ce qui a changé.
///
/// Un fichier caché, `.sillon.json`, retient ce que Sillon a posé sur le support :
/// tout ce qui n'y figure pas appartient à l'utilisateur, et n'est ni remplacé ni supprimé.
nonisolated struct DeviceCopier: Equatable, Sendable {
    struct Item: Sendable {
        let id: UUID
        let file: URL
        let tags: AudioTags
        let size: Int
        let modified: Date
        let duration: Double
        var isLossless = false
    }

    struct List: Sendable {
        var name: String
        var trackIDs: [UUID]
    }

    enum PlaylistStyle: String, Sendable {
        case m3u8, m3u, hiby

        /// Les baladeurs sous HiBy OS (TempoTec, HiBy) ne cherchent leurs playlists que là, à la racine de la carte.
        static let hibyFolder = "playlist_data"

        var options: M3U.Options {
            switch self {
            case .m3u8: .init()
            case .m3u: .init(format: .m3u)
            case .hiby: .init(format: .m3u, isExtended: false, forWindows: true, hasMark: true)
            }
        }
    }

    struct Options: Equatable, Sendable {
        var layout: FileLayout
        /// Écrit les tags des MP3 en ID3v2.3, que tous les baladeurs savent lire.
        var usesOldTags = true
        /// Convertit en AAC, à ce débit, ce qui est sans perte. `nil` : tout part tel quel.
        var bitrate: Int?
        /// Retire du support les morceaux copiés auparavant et qui ne font plus partie de la liste.
        var removesOthers = false
        /// `nil` : pas de playlists.
        var playlists: PlaylistStyle? = .m3u8
    }

    struct Copy: Identifiable, Equatable, Sendable {
        let id: UUID
        let path: String
        /// Taille sur le support, estimée si le morceau est converti.
        let size: Int
        var isConverted = false
    }

    struct Plan: Equatable, Sendable {
        var copies: [Copy] = []
        var upToDate = 0
        /// Fichiers copiés auparavant, à supprimer : remplacés sous un autre nom, ou retirés de la liste.
        var removals: [String] = []
        /// Copiés auparavant, plus dans la liste, mais laissés là.
        var others = 0
        /// Où se trouve chaque morceau de la liste une fois la copie finie.
        var paths: [UUID: String] = [:]
        var bytes = 0
        /// Place qui manque sur le support.
        var shortage = 0

        var isEmpty: Bool { copies.isEmpty && removals.isEmpty }
    }

    struct Progress: Equatable, Sendable {
        var path = ""
        var files = 0
        var bytes = 0
    }

    struct Outcome: Sendable {
        var copied = 0
        var removed = 0
        var playlists = 0
        var failures: [TrackFiles.Failure] = []
        /// Pourquoi la copie s'est arrêtée avant la fin.
        var interruption: String?
    }

    struct Manifest: Codable, Sendable {
        struct Entry: Codable, Sendable {
            var id: UUID
            var path: String
            var sourceSize: Int
            var sourceModified: Date
            var usesOldTags: Bool
            /// Taille sur le support ; `nil` tant que la copie n'est pas finie.
            var size: Int?
            /// Débit de la conversion en AAC. Absent des carnets d'avant la 1.3.0, et des copies telles quelles.
            var bitrate: Int?
        }

        var files: [String: Entry] = [:]
        /// Noms dans le dossier de musique, ou « playlist_data/Nom.m3u » depuis la racine du support.
        var playlists: Set<String> = []
    }

    /// Dossier de musique sur le support. Il peut ne pas encore exister.
    let folder: URL
    var options: Options
    /// Racine du support, quand le dossier de musique n'y est pas.
    var root: URL?

    private var manifestFile: URL { folder.appending(path: ".sillon.json", directoryHint: .notDirectory) }

    private var nearestFolder: URL {
        var url = folder
        while !TrackFiles.exists(url), url.pathComponents.count > 1 { url.deleteLastPathComponent() }
        return url
    }

    /// Une erreur de lecture arrête tout : passer pour une carte neuve doublerait chaque morceau.
    private func manifest() throws -> Manifest {
        guard TrackFiles.exists(manifestFile) else { return Manifest() }
        let data = try Data(contentsOf: manifestFile)
        // Abîmé : on repart de zéro, et ce qui est sur le support est laissé tel quel.
        guard var manifest = try? JSONDecoder().decode(Manifest.self, from: data) else { return Manifest() }
        // La carte a pu passer par d'autres mains : aucun chemin du carnet ne doit mener hors du dossier.
        manifest.files = manifest.files.filter { key, entry in key == FileLayout.key(entry.path) && !entry.path.split(separator: "/").contains("..") }
        manifest.playlists = manifest.playlists.filter { name in
            let parts = name.split(separator: "/", omittingEmptySubsequences: false)
            return parts.count == 1 || parts.count == 2 && parts[0] == PlaylistStyle.hibyFolder && parts[1].hasSuffix(".m3u")
        }
        return manifest
    }

    private func usesOldTags(_ item: Item) -> Bool { options.usesOldTags && item.file.pathExtension.lowercased() == "mp3" }

    /// Débit de conversion du morceau, ou `nil` s'il part tel quel.
    private func bitrate(_ item: Item) -> Int? { item.isLossless ? options.bitrate : nil }

    /// Chemin sur le support. Un morceau converti change d'extension.
    private func path(for item: Item) -> String? {
        let file = bitrate(item) == nil ? item.file : item.file.deletingPathExtension().appendingPathExtension("m4a")
        return options.layout.path(for: item.tags, file: file)
    }

    private func size(of item: Item) -> Int {
        guard let bitrate = bitrate(item), item.duration > 0 else { return item.size }
        return AACEncoder.estimatedSize(duration: item.duration, bitrate: bitrate, artworks: item.tags.artworks)
    }

    // MARK: - Préparation

    /// Compare la liste voulue à ce qui est déjà sur le support. N'écrit rien.
    @concurrent func plan(_ items: [Item]) async throws -> Plan {
        // Avant la première copie, le dossier n'existe pas : on vérifie seulement que le support répond.
        let exists = TrackFiles.exists(folder)
        var listing = exists ? try FolderListing(folder) : FolderListing()
        if !exists { _ = try FileManager.default.contentsOfDirectory(atPath: nearestFolder.path(percentEncoded: false)) }
        let onDevice = listing.files, manifest = try manifest()

        var plan = Plan(), taken: Set<String> = []
        // La bibliothèque suit peut-être aussi ce support : ces morceaux y sont déjà, on ne les copie pas sur eux-mêmes.
        let prefix = folder.path(percentEncoded: false)
        let residents = Set(items.map { $0.file.path(percentEncoded: false) }.filter { $0.hasPrefix(prefix) })
        let kept = Set(residents.map { FileLayout.key(String($0.dropFirst(prefix.count))) })
        let wanted = items.filter { !residents.contains($0.file.path(percentEncoded: false)) }
            .compactMap { item in path(for: item).map { (item: item, path: $0) } }
            .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        for (item, path) in wanted {
            try Task.checkCancellation()
            let path = listing.spelled(path)
            for candidate in FileLayout.variants(of: path) {
                let key = FileLayout.key(candidate), entry = manifest.files[key], size = onDevice[key]
                guard !taken.contains(key) else { continue }
                // Un fichier que Sillon n'a pas copié : le même, on le garde ; un autre, on n'y touche pas.
                let isSame = entry == nil && size == item.size && bitrate(item) == nil
                if size != nil, entry == nil, !isSame { continue }
                taken.insert(key)
                plan.paths[item.id] = candidate
                if isSame || (size != nil && size == entry?.size && isCurrent(entry, for: item)) {
                    plan.upToDate += 1
                } else {
                    let copy = Copy(id: item.id, path: candidate, size: self.size(of: item), isConverted: bitrate(item) != nil)
                    plan.copies.append(copy)
                    plan.bytes += copy.size
                }
                break
            }
        }

        let block = FileStream.blockSize(at: nearestFolder)
        func occupied(_ size: Int) -> Int { (size + block - 1) / block * block }
        var freed = 0
        let listed = Set(items.map(\.id))
        for (key, entry) in manifest.files where !taken.contains(key) && !kept.contains(key) {
            // Supprimé ou modifié depuis notre copie : ce n'est plus notre fichier.
            guard let size = onDevice[key], size == entry.size else { continue }
            if listed.contains(entry.id) || options.removesOthers {
                plan.removals.append(entry.path)
                freed += occupied(size)
            } else {
                plan.others += 1
            }
        }
        plan.removals.sort()
        if let available = Self.available(at: nearestFolder) {
            for copy in plan.copies { freed += occupied(onDevice[FileLayout.key(copy.path)] ?? 0) }
            plan.shortage = max(0, plan.copies.reduce(0) { $0 + occupied($1.size) } - freed - available)
        }
        return plan
    }

    private static func available(at url: URL) -> Int? {
        var fresh = url
        fresh.removeAllCachedResourceValues()
        return try? fresh.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
    }

    private func isCurrent(_ entry: Manifest.Entry?, for item: Item) -> Bool {
        guard let entry else { return false }
        return entry.id == item.id && entry.sourceSize == item.size && entry.usesOldTags == usesOldTags(item) && entry.bitrate == bitrate(item)
            && abs(entry.sourceModified.timeIntervalSince(item.modified)) < 1
    }

    // MARK: - Copie

    /// Applique un plan. Les fichiers partent un par un et dans l'ordre : beaucoup de baladeurs les jouent
    /// dans l'ordre où ils ont été écrits.
    @concurrent func run(
        _ plan: Plan, items: [Item], lists: [List], progress: @MainActor @Sendable (Progress) -> Void = { _ in }
    ) async -> Outcome {
        var outcome = Outcome(), state = Progress()
        guard var manifest = try? manifest() else {
            outcome.interruption = String(localized: "Le support ne répond plus.")
            return outcome
        }
        var missing = Set(plan.copies.map(\.id))
        let sources = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var conversions = ConversionQueue()
        do {
            try FileStream.makeFolder(folder)
            FileStream.removeLeftovers(in: folder)
            remove(plan.removals, from: &manifest, &outcome)
            for (id, path) in plan.paths {
                guard let item = sources[id] else { continue }
                // Noté avant de copier : une copie interrompue se reconnaît, et se reprend.
                let key = FileLayout.key(path), known = manifest.files[key]
                // Déjà là sans nous : on s'en sert, mais il reste à son propriétaire.
                if known == nil, !missing.contains(id) { continue }
                manifest.files[key] = .init(
                    id: id, path: path, sourceSize: item.size, sourceModified: item.modified, usesOldTags: usesOldTags(item),
                    size: missing.contains(id) ? nil : known?.size, bitrate: bitrate(item)
                )
            }
            try save(manifest)

            var lastSave = ContinuousClock.now
            for (index, copy) in plan.copies.enumerated() {
                guard let item = sources[copy.id] else { continue }
                for next in plan.copies[index...].prefix(ConversionQueue.depth) {
                    if let item = sources[next.id], let bitrate = bitrate(item) { try conversions.prepare(item, bitrate: bitrate) }
                }
                state.path = copy.path
                await progress(state)
                let start = state.bytes
                do {
                    let size = try await transfer(item, converted: conversions.take(item.id), to: copy.path) { written in
                        state.bytes = start + min(written, copy.size)
                        await progress(state)
                    }
                    manifest.files[FileLayout.key(copy.path)]?.size = size
                    missing.remove(copy.id)
                    outcome.copied += 1
                } catch let error where !isFatal(error) {
                    outcome.failures.append(.init(name: copy.path, reason: error.localizedDescription))
                }
                state.files += 1
                state.bytes = start + copy.size
                // Assez souvent pour reprendre après une coupure, assez peu pour ne pas ralentir la copie.
                if lastSave.duration(to: .now) > .seconds(20) {
                    try save(manifest)
                    lastSave = .now
                }
            }
            outcome.playlists = try write(lists, tracks: plan.paths.filter { !missing.contains($0.key) }, sources, &manifest)
        } catch is CancellationError {
            outcome.interruption = String(localized: "Copie arrêtée. Relance-la pour la reprendre où elle en était.")
        } catch {
            outcome.interruption = TrackFiles.exists(folder.deletingLastPathComponent())
                ? error.localizedDescription : String(localized: "Le support a été débranché pendant la copie.")
        }
        await conversions.close()
        try? save(manifest)
        await progress(state)
        return outcome
    }

    private func save(_ manifest: Manifest) throws {
        try FileStream.save(JSONEncoder().encode(manifest), to: manifestFile)
    }

    /// Plus de place, support débranché ou en lecture seule : inutile d'essayer les morceaux suivants.
    private func isFatal(_ error: any Error) -> Bool {
        if error is CancellationError { return true }
        if let code = (error as? POSIXError)?.code, [.ENOSPC, .EIO, .ENXIO, .ENODEV, .EROFS, .EDQUOT].contains(code) { return true }
        return !TrackFiles.exists(folder)
    }

    private func remove(_ paths: [String], from manifest: inout Manifest, _ outcome: inout Outcome) {
        for path in paths {
            let file = folder.appending(path: path, directoryHint: .notDirectory)
            guard unlink(file.path(percentEncoded: false)) == 0 else { continue }
            FileStream.removeCompanion(of: file)
            manifest.files[FileLayout.key(path)] = nil
            outcome.removed += 1
        }
        FolderListing.removeEmptyFolders(Set(paths.map { ($0 as NSString).deletingLastPathComponent }), in: folder)
    }

    /// Copie un morceau, ou sa version convertie, et rend sa taille sur le support.
    private func transfer(_ item: Item, converted: URL?, to path: String, progress: (Int) async -> Void) async throws -> Int {
        let destination = folder.appending(path: path, directoryHint: .notDirectory)
        try FileStream.makeFolder(destination.deletingLastPathComponent())
        if let converted {
            defer { try? FileManager.default.removeItem(at: converted) }
            return try await FileStream.copy(converted, to: destination, through: folder, dated: item.modified, progress: progress)
        }
        guard usesOldTags(item) else { return try await FileStream.copy(item.file, to: destination, through: folder, dated: item.modified, progress: progress) }
        // Les tags se convertissent sur le Mac : la carte ne reçoit qu'une écriture.
        let converted = URL.temporaryDirectory.appending(path: "sillon-\(UUID().uuidString).mp3")
        defer { try? FileManager.default.removeItem(at: converted) }
        try FileManager.default.copyItem(at: item.file, to: converted)
        try TagFile.write(item.tags, to: converted, options: WriteOptions(id3Version: .v23))
        return try await FileStream.copy(converted, to: destination, through: folder, dated: item.modified, progress: progress)
    }

    /// Où se trouve une playlist, d'après son nom dans le carnet.
    private func playlist(_ name: String) -> URL { (name.contains("/") ? root ?? folder : folder).appending(path: name) }

    /// Écrit les playlists avec les seuls morceaux présents sur le support. Rend leur nombre.
    private func write(_ lists: [List], tracks paths: [UUID: String], _ items: [UUID: Item], _ manifest: inout Manifest) throws -> Int {
        guard let style = options.playlists else { return 0 }
        let exporter = PlaylistExporter(options: style.options)
        let prefix = style == .hiby ? "\(PlaylistStyle.hibyFolder)/" : ""
        let place = playlist(prefix)
        FileStream.removeLeftovers(in: place)
        var written: Set<String> = []
        for list in lists {
            let entries = list.trackIDs.compactMap { id -> M3U.Entry? in
                guard let path = paths[id], let item = items[id] else { return nil }
                let url = folder.appending(path: path, directoryHint: .notDirectory)
                return M3U.Entry(url: url, title: item.tags[.title], artist: item.tags[.artist], duration: item.duration)
            }
            guard !entries.isEmpty else { continue }
            let content = PlaylistExporter.List(name: list.name, entries: entries)
            let title = FileLayout.portable(NamePattern.component(list.name))
            let name = FileLayout.variants(of: "\(prefix)\(title).\(style.options.format.fileExtension)").first {
                // Une playlist posée là par quelqu'un d'autre garde son nom.
                !written.contains($0) && (manifest.playlists.contains($0) || !TrackFiles.exists(playlist($0)))
            }
            guard let name else { continue }
            try FileStream.makeFolder(place)
            try FileStream.save(exporter.data(for: content, in: place), to: playlist(name))
            written.insert(name)
        }
        if options.removesOthers {
            for name in manifest.playlists.subtracting(written) {
                unlink(playlist(name).path(percentEncoded: false))
            }
            manifest.playlists = []
        }
        manifest.playlists.formUnion(written)
        return written.count
    }
}
