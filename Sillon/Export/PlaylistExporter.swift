import Foundation
import TagKit

/// Écrit des listes M3U, avec ou sans copie des morceaux à côté.
nonisolated struct PlaylistExporter: Sendable {
    struct List: Sendable {
        var name: String
        var entries: [M3U.Entry]

        init(name: String, entries: [M3U.Entry]) {
            self.name = name
            self.entries = entries
        }

        /// Les morceaux dont le fichier manque sont laissés de côté.
        init(name: String, tracks: [Track]) {
            self.init(name: name, entries: tracks.filter { $0.problem == nil }.map { track in
                M3U.Entry(url: track.saved.url, title: track.row.displayTitle, artist: track.row.artist, duration: track.info.duration)
            })
        }
    }

    var options = M3U.Options()

    func fileName(for list: List) -> String { "\(NamePattern.component(list.name)).\(options.format.fileExtension)" }

    func data(for list: List, in folder: URL) -> Data {
        M3U(name: list.name, entries: list.entries).rendered(in: folder, options: options)
    }

    func write(_ list: List, to file: URL) throws {
        try data(for: list, in: file.deletingLastPathComponent()).write(to: file, options: .atomic)
    }

    /// Copie les morceaux dans un sous-dossier au nom de la liste, puis écrit la liste qui pointe dessus.
    /// Rend les morceaux qui n'ont pas pu être copiés : la liste les laisse de côté.
    @concurrent func copy(
        _ list: List, to folder: URL, progress: @Sendable (Int) async -> Void = { _ in }
    ) async throws -> [TrackFiles.Failure] {
        let music = folder.appending(path: NamePattern.component(list.name), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
        var copied: [M3U.Entry] = [], failures: [TrackFiles.Failure] = []
        for (index, entry) in list.entries.enumerated() {
            do {
                var entry = entry
                entry.url = try copy(entry.url, into: music)
                copied.append(entry)
            } catch {
                failures.append(.init(name: entry.url.lastPathComponent, reason: error.localizedDescription))
            }
            await progress(index + 1)
        }
        let list = List(name: list.name, entries: copied)
        try write(list, to: folder.appending(path: fileName(for: list)))
        return failures
    }

    private func copy(_ source: URL, into folder: URL) throws -> URL {
        let wanted = folder.appending(path: source.lastPathComponent, directoryHint: .notDirectory)
        // Déjà copié lors d'un export précédent, et inchangé depuis.
        if TrackFiles.exists(wanted), FileManager.default.contentsEqual(atPath: source.path, andPath: wanted.path) { return wanted }
        let destination = TrackFiles.free(wanted)
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }
}
