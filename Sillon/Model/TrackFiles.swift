import Foundation
import TagKit

/// Travail sur le disque, toujours hors du fil principal.
nonisolated enum TrackFiles {
    struct Loaded: Sendable {
        var snapshot: Snapshot
        var info: AudioInfo
        var fileSize: Int
        var modified: Date
    }

    struct Failure: Identifiable, Sendable {
        let id = UUID()
        var name: String
        var reason: String
    }

    static func load(_ url: URL) throws -> Loaded {
        let (tags, info) = try TagFile.read(url)
        let (size, modified) = attributes(of: url)
        return Loaded(snapshot: Snapshot(url: url, tags: tags), info: info, fileSize: size, modified: modified)
    }

    static func attributes(of url: URL) -> (size: Int, modified: Date) {
        // `URL` garde les valeurs déjà lues : on passe par une copie neuve.
        var fresh = URL(filePath: url.path(percentEncoded: false))
        fresh.removeAllCachedResourceValues()
        let values = try? fresh.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        return (values?.fileSize ?? 0, values?.contentModificationDate ?? .distantPast)
    }

    static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
    }

    struct Scan: Sendable {
        var audio: [URL] = []
        var playlists: [URL] = []
        var folders: [URL] = []
    }

    /// Trie ce qu'on dépose : morceaux, playlists, et dossiers avec les morceaux qu'ils contiennent.
    @concurrent static func scan(_ urls: [URL]) async -> Scan { scanNow(urls) }

    static func scanNow(_ urls: [URL]) -> Scan {
        var scan = Scan()
        func sort(_ url: URL) {
            if TagFile.isSupported(url) { scan.audio.append(url.standardizedFileURL) }
            if ["m3u", "m3u8"].contains(url.pathExtension.lowercased()) { scan.playlists.append(url) }
        }
        for url in urls {
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
                sort(url)
                continue
            }
            scan.folders.append(URL(filePath: url.path(percentEncoded: false), directoryHint: .isDirectory).standardizedFileURL)
            let options: FileManager.DirectoryEnumerationOptions = [.skipsHiddenFiles, .skipsPackageDescendants]
            guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil, options: options) else { continue }
            let found = files.compactMap { $0 as? URL }
            for file in found.sorted(by: { $0.path.localizedStandardCompare($1.path) == .orderedAscending }) where TagFile.isSupported(file) {
                sort(file)
            }
        }
        return scan
    }

    /// Écrit les tags puis déplace le fichier si son nom a changé.
    static func save(_ wanted: Snapshot, over saved: Snapshot, options: WriteOptions) throws -> Loaded {
        if wanted.tags != saved.tags { try TagFile.write(wanted.tags, to: saved.url, options: options) }
        let destination = wanted.url == saved.url ? saved.url : try move(saved.url, to: wanted.url)
        return try load(destination)
    }

    private static func move(_ source: URL, to wanted: URL) throws -> URL {
        let manager = FileManager.default
        try manager.createDirectory(at: wanted.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Sur un disque qui ignore la casse, « a.mp3 » → « A.mp3 » désigne le même fichier.
        let isCaseChange = source.path.lowercased() == wanted.path.lowercased()
        let destination = isCaseChange ? wanted : free(wanted)
        try manager.moveItem(at: source, to: destination)
        return destination
    }

    /// Premier nom libre : « Titre.mp3 », puis « Titre (2).mp3 »…
    static func free(_ url: URL) -> URL {
        guard exists(url) else { return url }
        let folder = url.deletingLastPathComponent()
        let name = url.deletingPathExtension().lastPathComponent
        for copy in 2... {
            let candidate = folder.appending(path: "\(name) (\(copy)).\(url.pathExtension)", directoryHint: .notDirectory)
            if !exists(candidate) { return candidate }
        }
        return url
    }

    /// Applique un travail à chaque élément, quelques-uns à la fois, et rend compte de l'avancée.
    @concurrent static func forEach<Item: Sendable, Output: Sendable>(
        _ items: [Item],
        limit: Int = 8,
        progress: @Sendable @escaping (Int) async -> Void = { _ in },
        _ work: @Sendable @escaping (Item) -> Output
    ) async -> [Output] {
        var results = [Output?](repeating: nil, count: items.count)
        await withTaskGroup(of: (Int, Output).self) { group in
            var next = 0, done = 0
            while next < min(limit, items.count) {
                let index = next
                group.addTask { (index, work(items[index])) }
                next += 1
            }
            for await (index, output) in group {
                results[index] = output
                done += 1
                if done % 25 == 0 || done == items.count { await progress(done) }
                if next < items.count {
                    let index = next
                    group.addTask { (index, work(items[index])) }
                    next += 1
                }
            }
        }
        return results.compactMap { $0 }
    }
}
