import Foundation
import Synchronization
import TagKit

/// Ce qui est gardé entre deux lancements. Les tags y sont un cache : le fichier audio fait foi.
nonisolated struct LibraryArchive: Codable, Sendable {
    struct StoredTrack: Codable, Sendable {
        var id: UUID
        var snapshot: Snapshot
        var info: AudioInfo
        var fileSize: Int
        var modified: Date
        var added: Date
    }

    var tracks: [StoredTrack] = []
    var playlists: [Playlist] = []
    var smartPlaylists: [SmartPlaylist] = []
    var recipes: [Recipe] = []
    var folders: [URL] = []
    /// Fichiers retirés à la main d'un dossier suivi, à ne pas faire revenir tout seuls.
    var ignoredPaths: Set<String> = []
}

/// Lit et écrit la bibliothèque, une écriture à la fois.
nonisolated final class LibraryStorage: Sendable {
    private let file: URL
    /// Numéro de la dernière version écrite : une sauvegarde en retard n'écrase pas une plus récente.
    private let written = Mutex(0)

    init(folder: URL) {
        file = folder.appending(path: "library.json")
    }

    static var defaultFolder: URL { .applicationSupportDirectory.appending(path: "Sillon") }

    /// Lit la bibliothèque sans rien changer sur le disque, même si elle est illisible.
    static func peek(in folder: URL) throws -> LibraryArchive? {
        let file = folder.appending(path: "library.json")
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return nil }
        return try JSONDecoder().decode(LibraryArchive.self, from: Data(contentsOf: file))
    }

    /// `nil` quand il n'y a encore rien sur le disque.
    @concurrent func load() async throws -> LibraryArchive? {
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return nil }
        do {
            return try JSONDecoder().decode(LibraryArchive.self, from: Data(contentsOf: file))
        } catch {
            // On met l'archive illisible de côté au lieu de l'écraser à la prochaine sauvegarde.
            let backup = file.deletingLastPathComponent()
                .appending(path: "library-illisible-\(Int(Date().timeIntervalSince1970)).json")
            try FileManager.default.moveItem(at: file, to: backup)
            throw error
        }
    }

    @concurrent func save(_ archive: LibraryArchive, version: Int) async throws {
        try saveNow(archive, version: version)
    }

    func saveNow(_ archive: LibraryArchive, version: Int) throws {
        let data = try JSONEncoder().encode(archive)
        try written.withLock { written in
            guard version > written else { return }
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            written = version
        }
    }
}
