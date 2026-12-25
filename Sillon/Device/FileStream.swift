import Foundation

/// Copie le contenu d'un fichier, et rien d'autre : ni attributs étendus, ni droits, que les cartes ne savent pas garder.
nonisolated enum FileStream {
    private static let chunkSize = 1 << 20

    /// La copie se prépare dans `folder`, sur le même disque, et prend son nom une fois complète. Rend sa taille.
    /// L'ancienne version part d'abord : sur une carte presque pleine, il n'y a pas la place pour les deux.
    static func copy(
        _ source: URL, to destination: URL, through folder: URL, dated date: Date, progress: (Int) async -> Void = { _ in }
    ) async throws -> Int {
        let input = open(source.path(percentEncoded: false), O_RDONLY)
        guard input >= 0 else { throw lastError }
        defer { close(input) }
        let temporary = folder.appending(path: ".sillon-\(UUID().uuidString).tmp")
        let path = temporary.path(percentEncoded: false)
        let output = open(path, O_WRONLY | O_CREAT | O_EXCL, 0o644)
        guard output >= 0 else { throw lastError }
        unlink(destination.path(percentEncoded: false))
        var isComplete = false
        defer {
            if !isComplete { unlink(path) }
            removeCompanion(of: temporary)
        }

        var size = 0
        do {
            defer { close(output) }
            var buffer = [UInt8](repeating: 0, count: chunkSize)
            var lastReport = ContinuousClock.now
            while true {
                try Task.checkCancellation()
                let count = read(input, &buffer, chunkSize)
                guard count >= 0 else { throw lastError }
                if count == 0 { break }
                var done = 0
                while done < count {
                    let written = buffer.withUnsafeBytes { write(output, $0.baseAddress! + done, count - done) }
                    guard written > 0 else { throw lastError }
                    done += written
                }
                size += count
                if lastReport.duration(to: .now) > .milliseconds(100) {
                    lastReport = .now
                    await progress(size)
                }
            }
            // Vraiment sur la carte avant d'annoncer le morceau suivant.
            guard fsync(output) == 0 else { throw lastError }
            let seconds = date.timeIntervalSince1970
            let time = timespec(tv_sec: Int(seconds.rounded(.down)), tv_nsec: 0)
            futimens(output, [time, time])
        }
        guard rename(path, destination.path(percentEncoded: false)) == 0 else { throw lastError }
        isComplete = true
        removeCompanion(of: destination)
        return size
    }

    /// Remplace un petit fichier d'un seul coup : un support arraché laisse l'ancienne version, jamais une moitié.
    static func save(_ data: Data, to file: URL) throws {
        let temporary = file.deletingLastPathComponent().appending(path: ".sillon-\(UUID().uuidString).tmp")
        let path = temporary.path(percentEncoded: false)
        defer {
            unlink(path)
            removeCompanion(of: temporary)
        }
        try data.write(to: temporary)
        let descriptor = open(path, O_RDONLY)
        guard descriptor >= 0 else { throw lastError }
        defer { close(descriptor) }
        guard fsync(descriptor) == 0, rename(path, file.path(percentEncoded: false)) == 0 else { throw lastError }
        removeCompanion(of: file)
    }

    /// Crée un dossier et ses parents, sans leur « ._Nom ».
    static func makeFolder(_ folder: URL) throws {
        guard !TrackFiles.exists(folder) else { return }
        try makeFolder(folder.deletingLastPathComponent())
        guard mkdir(folder.path(percentEncoded: false), 0o755) == 0 || errno == EEXIST else { throw lastError }
        removeCompanion(of: folder)
    }

    /// Tout ce que contient un dossier. `FileManager` passe sous silence les « ._Nom », qui comptent sur une carte.
    static func names(in folder: URL) -> [String]? {
        guard let stream = opendir(folder.path(percentEncoded: false)) else { return nil }
        defer { closedir(stream) }
        var names: [String] = []
        while let entry = readdir(stream) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
                pointer.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) { String(cString: $0) }
            }
            if name != ".", name != ".." { names.append(name) }
        }
        return names
    }

    /// Taille des blocs du disque : un fichier en occupe toujours un nombre entier.
    static func blockSize(at url: URL) -> Int {
        var info = statfs()
        return statfs(url.path(percentEncoded: false), &info) == 0 ? max(1, Int(info.f_bsize)) : 4096
    }

    /// Efface ce qu'une copie interrompue brutalement a pu laisser.
    static func removeLeftovers(in folder: URL) {
        let path = folder.path(percentEncoded: false)
        for name in names(in: folder) ?? [] where name.hasSuffix(".tmp") {
            if name.hasPrefix(".sillon-") || name.hasPrefix("._.sillon-") { unlink("\(path)/\(name)") }
        }
    }

    /// Supprime le « ._Nom » que macOS crée à côté d'un fichier sur les disques sans attributs étendus,
    /// et que bien des baladeurs prennent pour un morceau illisible.
    static func removeCompanion(of file: URL) {
        let companion = file.deletingLastPathComponent().appending(path: "._\(file.lastPathComponent)", directoryHint: .notDirectory)
        unlink(companion.path(percentEncoded: false))
    }

    private static var lastError: POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
}
