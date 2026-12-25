import Darwin
import Foundation

public enum TagError: LocalizedError, Equatable {
    case unsupportedFormat
    case corrupted(String)
    case missingFile
    case readOnly
    case fragmentedMP4
    case artworkUnavailable
    case tooLarge(String)
    case io(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat: String(localized: "Ce format de fichier n’est pas pris en charge.")
        case .corrupted(let detail): String(localized: "Le fichier est abîmé ou incomplet (\(detail)).")
        case .missingFile: String(localized: "Le fichier est introuvable.")
        case .readOnly: String(localized: "Le fichier est en lecture seule.")
        case .fragmentedMP4: String(localized: "Ce MP4 est fragmenté : ses métadonnées ne peuvent pas être modifiées sans risque.")
        case .artworkUnavailable: String(localized: "L’image de la pochette n’est plus disponible.")
        case .tooLarge(let detail): String(localized: "Trop volumineux pour ce format (\(detail)).")
        case .io(let detail): String(localized: "Erreur de lecture ou d’écriture : \(detail).")
        }
    }

    static var lastPOSIX: TagError {
        switch errno {
        case ENOENT: .missingFile
        case EACCES, EPERM, EROFS: .readOnly
        default: .io(String(cString: strerror(errno)))
        }
    }
}

/// Lecture à la demande : on ne charge jamais tout le fichier audio.
final class FileReader {
    let url: URL
    let size: Int
    private let descriptor: Int32

    init(_ url: URL) throws {
        self.url = url
        let opened = Darwin.open(url.path(percentEncoded: false), O_RDONLY)
        guard opened >= 0 else { throw TagError.lastPOSIX }
        var status = stat()
        guard fstat(opened, &status) == 0 else {
            close(opened)
            throw TagError.lastPOSIX
        }
        descriptor = opened
        size = Int(status.st_size)
    }

    deinit { close(descriptor) }

    /// Lit `count` octets, ou moins si la fin du fichier est atteinte.
    func read(at offset: Int, count: Int) throws -> Bytes {
        let available = min(count, size - offset)
        guard offset >= 0, available > 0 else { return [] }
        var bytes = Bytes(repeating: 0, count: available)
        var done = 0
        while done < available {
            let received = bytes.withUnsafeMutableBytes { buffer in
                pread(descriptor, buffer.baseAddress! + done, available - done, off_t(offset + done))
            }
            guard received >= 0 else { throw TagError.lastPOSIX }
            if received == 0 { break }
            done += received
        }
        if done < available { bytes.removeLast(available - done) }
        return bytes
    }

    /// Lit exactement `count` octets ou échoue.
    func readExactly(at offset: Int, count: Int) throws -> Bytes {
        let bytes = try read(at: offset, count: count)
        guard bytes.count == count else { throw TagError.corrupted(String(localized: "fin de fichier inattendue")) }
        return bytes
    }
}

/// Morceau du fichier à produire : des octets neufs, ou une plage reprise telle quelle de l'original.
enum FileSegment {
    case bytes(Bytes)
    case copy(Range<Int>)

    var count: Int {
        switch self {
        case .bytes(let bytes): bytes.count
        case .copy(let range): range.count
        }
    }
}

/// Réécrit un fichier sans jamais laisser l'original à moitié écrit :
/// tout se prépare dans une copie à côté, qui prend sa place d'un seul coup.
enum FileRewriter {
    static func rewrite(_ url: URL, segments: [FileSegment], keepModificationDate: Bool) throws {
        // On suit les liens symboliques pour ne pas remplacer le lien par un fichier.
        let target = url.resolvingSymlinksInPath()
        let path = target.path(percentEncoded: false)
        guard access(path, F_OK) == 0 else { throw TagError.missingFile }
        guard access(path, W_OK) == 0 else { throw TagError.readOnly }

        var original = stat()
        guard stat(path, &original) == 0 else { throw TagError.lastPOSIX }

        let temporary = target.deletingLastPathComponent()
            .appending(path: ".sillon-\(UUID().uuidString).tmp")
            .path(percentEncoded: false)
        var succeeded = false
        defer { if !succeeded { unlink(temporary) } }

        if audioStaysInPlace(segments) {
            try patchClone(of: path, at: temporary, segments: segments)
        } else {
            try assemble(from: path, to: temporary, segments: segments)
        }

        if keepModificationDate {
            let times = [original.st_atimespec, original.st_mtimespec]
            utimensat(AT_FDCWD, temporary, times, 0)
        }
        guard rename(temporary, path) == 0 else { throw TagError.lastPOSIX }
        succeeded = true
    }

    private static func audioStaysInPlace(_ segments: [FileSegment]) -> Bool {
        var position = 0
        for segment in segments {
            if case .copy(let range) = segment, range.lowerBound != position { return false }
            position += segment.count
        }
        return true
    }

    /// Cas courant : l'audio ne bouge pas. Sur APFS la copie est un clone instantané,
    /// il ne reste qu'à écrire les octets qui changent.
    private static func patchClone(of path: String, at temporary: String, segments: [FileSegment]) throws {
        guard copyfile(path, temporary, nil, copyfile_flags_t(COPYFILE_CLONE)) == 0 else { throw TagError.lastPOSIX }
        let output = Darwin.open(temporary, O_WRONLY)
        guard output >= 0 else { throw TagError.lastPOSIX }
        defer { close(output) }
        var position = 0
        for segment in segments {
            if case .bytes(let bytes) = segment { try write(bytes[...], to: output, at: position) }
            position += segment.count
        }
        guard ftruncate(output, off_t(position)) == 0 else { throw TagError.lastPOSIX }
        futimens(output, nil)
        fsync(output)
    }

    private static func assemble(from path: String, to temporary: String, segments: [FileSegment]) throws {
        let input = Darwin.open(path, O_RDONLY)
        guard input >= 0 else { throw TagError.lastPOSIX }
        defer { close(input) }
        let output = Darwin.open(temporary, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard output >= 0 else { throw TagError.lastPOSIX }
        defer { close(output) }

        let chunkSize = 1 << 20
        var buffer = Bytes(repeating: 0, count: chunkSize)
        var position = 0
        for segment in segments {
            switch segment {
            case .bytes(let bytes):
                try write(bytes[...], to: output, at: position)
            case .copy(let range):
                var done = 0
                while done < range.count {
                    let wanted = min(chunkSize, range.count - done)
                    let received = buffer.withUnsafeMutableBytes {
                        pread(input, $0.baseAddress!, wanted, off_t(range.lowerBound + done))
                    }
                    guard received >= 0 else { throw TagError.lastPOSIX }
                    guard received > 0 else { throw TagError.corrupted(String(localized: "fin de fichier inattendue")) }
                    try write(buffer[0..<received], to: output, at: position + done)
                    done += received
                }
            }
            position += segment.count
        }
        // Droits, attributs étendus (tags du Finder…) et listes d'accès de l'original.
        fcopyfile(input, output, nil, copyfile_flags_t(COPYFILE_METADATA))
        futimens(output, nil)
        fsync(output)

        if let created = try? FileManager.default.attributesOfItem(atPath: path)[.creationDate] {
            try? FileManager.default.setAttributes([.creationDate: created], ofItemAtPath: temporary)
        }
    }

    private static func write(_ bytes: ArraySlice<UInt8>, to output: Int32, at offset: Int) throws {
        var done = 0
        while done < bytes.count {
            let written = bytes.withUnsafeBytes {
                pwrite(output, $0.baseAddress! + done, bytes.count - done, off_t(offset + done))
            }
            guard written > 0 else { throw TagError.lastPOSIX }
            done += written
        }
    }
}
