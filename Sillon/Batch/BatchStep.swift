import Foundation
import TagKit

/// Une étape dans la fenêtre de traitement, avec une identité stable pour la liste.
struct BatchStep: Identifiable, Equatable {
    let id = UUID()
    var operation: BatchOperation
}

extension BatchOperation {
    /// Étapes proposées dans le menu « Ajouter une étape », groupées par usage.
    static let templates: [[BatchOperation]] = [
        [
            .set(field: .album, value: ""),
            .clear(fields: [.comment]),
            .copy(from: .artist, to: .albumArtist),
            .swap(.artist, .title),
        ],
        [
            .replace(fields: [], find: "", with: "", isRegex: false, matchesCase: false),
            .changeCase(fields: [.title, .artist, .album], .title),
            .cleanup(CleanupOptions()),
        ],
        [
            .number(start: 1, digits: 1, setsTotal: true, restartsPerAlbum: false),
            .readFileName(pattern: NamePattern.standard),
            .rename(pattern: NamePattern.standard),
        ],
        [
            .resizeArtwork(side: 800, quality: 0.85),
            .removeArtwork,
        ],
    ]

    var label: String {
        switch self {
        case .set: String(localized: "Remplir un champ")
        case .clear: String(localized: "Vider des champs")
        case .replace: String(localized: "Rechercher et remplacer")
        case .changeCase: String(localized: "Changer la casse")
        case .cleanup: String(localized: "Nettoyer")
        case .number: String(localized: "Numéroter les pistes")
        case .copy: String(localized: "Copier un champ")
        case .swap: String(localized: "Échanger deux champs")
        case .readFileName: String(localized: "Lire le nom du fichier")
        case .rename: String(localized: "Renommer les fichiers")
        case .setArtwork: String(localized: "Mettre une pochette")
        case .resizeArtwork: String(localized: "Réduire les pochettes")
        case .removeArtwork: String(localized: "Retirer les images")
        }
    }

    var symbol: String {
        switch self {
        case .set: "pencil"
        case .clear: "eraser"
        case .replace: "text.magnifyingglass"
        case .changeCase: "textformat"
        case .cleanup: "sparkles"
        case .number: "number"
        case .copy: "doc.on.doc"
        case .swap: "arrow.left.arrow.right"
        case .readFileName: "arrow.right.doc.on.clipboard"
        case .rename: "character.cursor.ibeam"
        case .setArtwork: "photo"
        case .resizeArtwork: "arrow.down.right.and.arrow.up.left"
        case .removeArtwork: "photo.badge.minus"
        }
    }
}

/// Ce qu'un traitement change dans un morceau.
nonisolated struct BatchChange: Identifiable, Sendable {
    struct Line: Identifiable, Equatable, Sendable {
        var id: String { label }
        let label: String
        let before: String
        let after: String
    }

    let id: UUID
    let title: String
    let lines: [Line]

    static func lines(from before: Snapshot, to after: Snapshot) -> [Line] {
        var lines = TagField.allCases.compactMap { field in
            before.tags[field] == after.tags[field] ? nil : Line(label: field.label, before: before.tags[field], after: after.tags[field])
        }
        if before.tags.extras != after.tags.extras {
            lines.append(.init(label: String(localized: "Autres champs"), before: "\(before.tags.extras.count)", after: "\(after.tags.extras.count)"))
        }
        if before.tags.artworks != after.tags.artworks {
            lines.append(.init(label: String(localized: "Images"), before: describe(before.tags.artworks), after: describe(after.tags.artworks)))
        }
        if before.url != after.url {
            let folder = before.url.deletingLastPathComponent()
            lines.append(.init(label: String(localized: "Fichier"), before: before.url.lastPathComponent, after: M3U.relativePath(of: after.url, from: folder)))
        }
        return lines
    }

    private static func describe(_ artworks: [Artwork]) -> String {
        artworks.map { "\($0.width) × \($0.height)" }.joined(separator: ", ")
    }
}

nonisolated enum BatchRunner {
    /// Aperçu : ce qui changerait, sans décoder d'image.
    @concurrent static func preview(_ operations: [BatchOperation], on snapshots: [(id: UUID, snapshot: Snapshot)]) async -> [BatchChange] {
        let items = snapshots.map { BatchItem(id: $0.id, tags: $0.snapshot.tags, url: $0.snapshot.url) }
        let results = BatchEngine().run(operations, on: items)
        return zip(items, results).compactMap { before, after in
            let lines = BatchChange.lines(from: Snapshot(url: before.url, tags: before.tags), to: Snapshot(url: after.url, tags: after.tags))
            guard !lines.isEmpty else { return nil }
            let title = before.tags[.title].isEmpty ? before.fileName : before.tags[.title]
            return BatchChange(id: before.id, title: title, lines: lines)
        }
    }

    /// Résultat complet. `files` donne le fichier sur le disque de chaque morceau, où lire les images.
    @concurrent static func run(
        _ operations: [BatchOperation], on snapshots: [(id: UUID, snapshot: Snapshot)], files: [URL: URL]
    ) async -> [UUID: Snapshot] {
        let engine = BatchEngine { artwork, url, side, quality in
            ArtworkLoader.resize(artwork, in: files[url] ?? url, side: side, quality: quality)
        }
        let items = snapshots.map { BatchItem(id: $0.id, tags: $0.snapshot.tags, url: $0.snapshot.url) }
        let results = engine.run(operations, on: items).map { ($0.id, Snapshot(url: $0.url, tags: $0.tags)) }
        return Dictionary(results, uniquingKeysWith: { first, _ in first })
    }
}
