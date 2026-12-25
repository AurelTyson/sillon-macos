import Foundation
import TagKit

/// Prépare le rangement d'un dossier d'après les tags : qui bouge, et où. Ne touche à aucun fichier.
nonisolated struct FolderOrganizer: Sendable {
    struct Item: Sendable {
        let id: UUID
        let file: URL
        let tags: AudioTags
    }

    struct Move: Identifiable, Equatable, Sendable {
        let id: UUID
        /// Chemins relatifs au dossier rangé.
        let from: String
        let to: String
    }

    struct Plan: Equatable, Sendable {
        var moves: [Move] = []
        var inPlace = 0
        /// Morceaux auxquels il manque un champ du modèle.
        var incomplete = 0
    }

    let root: URL
    var layout: FileLayout
    /// Range aussi les morceaux incomplets, sous « Artiste inconnu » ou « Album inconnu ».
    var movesIncomplete = false

    @concurrent func plan(_ items: [Item]) async throws -> Plan {
        var listing = try FolderListing(root)
        let prefix = root.path(percentEncoded: false)
        var plan = Plan()
        var taken = Set(listing.files.keys)
        var waiting: [(id: UUID, current: String, wanted: String)] = []
        for item in items {
            let path = item.file.path(percentEncoded: false)
            guard path.hasPrefix(prefix) else { continue }
            let isIncomplete = layout.isIncomplete(item.tags)
            if isIncomplete { plan.incomplete += 1 }
            guard movesIncomplete || !isIncomplete, let wanted = layout.path(for: item.tags, file: item.file) else { continue }
            let current = String(path.dropFirst(prefix.count)), spelled = listing.spelled(wanted)
            if spelled == current { plan.inPlace += 1 } else { waiting.append((item.id, current, spelled)) }
        }
        // Ceux qui partent libèrent leur nom.
        for item in waiting { taken.remove(FileLayout.key(item.current)) }
        waiting.sort { ($0.wanted, $0.current) < ($1.wanted, $1.current) }

        // « Titre (2) » reste tel quel tant qu'un autre morceau s'appelle « Titre ».
        let numbered = waiting.filter { item in
            taken.contains(FileLayout.key(item.wanted))
                && FileLayout.variants(of: item.wanted).prefix(20).dropFirst().contains { FileLayout.key($0) == FileLayout.key(item.current) }
                && taken.insert(FileLayout.key(item.current)).inserted
        }
        plan.inPlace += numbered.count
        let settled = Set(numbered.map(\.id))
        for item in waiting where !settled.contains(item.id) {
            guard let free = FileLayout.variants(of: item.wanted).first(where: { taken.insert(FileLayout.key($0)).inserted }) else { continue }
            if free == item.current { plan.inPlace += 1 } else { plan.moves.append(Move(id: item.id, from: item.current, to: free)) }
        }
        return plan
    }
}

extension Library {
    /// Déplace les fichiers prévus, puis supprime les dossiers devenus vides.
    /// Passe par une modification ordinaire : ⌘Z puis ⌘S remettent tout en place.
    func organize(_ plan: FolderOrganizer.Plan, in root: URL) async {
        var snapshots: [UUID: Snapshot] = [:]
        for move in plan.moves {
            guard var snapshot = self[move.id]?.edited else { continue }
            snapshot.url = root.appending(path: move.to, directoryHint: .notDirectory)
            snapshots[move.id] = snapshot
        }
        apply(snapshots, named: String(localized: "Ranger la bibliothèque"))

        // Un fichier attend que celui qui occupe sa place soit parti.
        var waiting = plan.moves
        while !waiting.isEmpty {
            let occupied = Dictionary(waiting.map { (FileLayout.key($0.from), $0.id) }, uniquingKeysWith: { first, _ in first })
            var ready = waiting.filter { move in occupied[FileLayout.key(move.to)].map { $0 == move.id } ?? true }
            // Deux morceaux qui échangent leurs noms : l'enregistrement numérote le second.
            if ready.isEmpty { ready = waiting }
            await save(ready.map(\.id))
            let done = Set(ready.map(\.id))
            waiting.removeAll { done.contains($0.id) }
        }
        let left = Set(plan.moves.map { ($0.from as NSString).deletingLastPathComponent })
        await Self.removeEmptyFolders(left, in: root)
    }

    @concurrent private static func removeEmptyFolders(_ folders: Set<String>, in root: URL) async {
        FolderListing.removeEmptyFolders(folders, in: root)
    }
}
