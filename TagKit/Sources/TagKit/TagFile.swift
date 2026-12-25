import Foundation

/// Un fichier audio ouvert : ses tags, ses caractéristiques, et de quoi le réécrire.
protocol TagDocument {
    var tags: AudioTags { get }
    var info: AudioInfo { get }
    func artworkData(_ hash: String) -> Data?
    /// Reporte les différences avec `tags` ; ce qui n'a pas changé reste intact.
    mutating func apply(_ tags: AudioTags, artworkData: (Artwork) throws -> Data) throws
    func segments(_ options: WriteOptions) throws -> [FileSegment]
}

public struct WriteOptions: Codable, Equatable, Sendable {
    public enum ID3Version: String, Codable, CaseIterable, Sendable { case keep, v23, v24 }
    public enum ID3v1Policy: String, Codable, CaseIterable, Sendable { case updateIfPresent, always, remove }

    public var id3Version: ID3Version
    public var id3v1: ID3v1Policy
    public var keepModificationDate: Bool

    public init(
        id3Version: ID3Version = .keep,
        id3v1: ID3v1Policy = .updateIfPresent,
        keepModificationDate: Bool = false
    ) {
        self.id3Version = id3Version
        self.id3v1 = id3v1
        self.keepModificationDate = keepModificationDate
    }
}

/// Point d'entrée du module : lire et écrire les tags d'un fichier.
public enum TagFile {
    public static let supportedExtensions: Set<String> = [
        "mp3", "m4a", "m4b", "m4p", "mp4", "flac", "wav", "wave", "aif", "aiff", "aifc",
    ]

    public static func isSupported(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    public static func read(_ url: URL) throws -> (tags: AudioTags, info: AudioInfo) {
        let document = try open(url)
        return (document.tags, document.info)
    }

    /// Octets d'une image : dans la session si elle vient d'être ajoutée, sinon dans le fichier.
    public static func artworkData(_ artwork: Artwork, in url: URL, vault: ArtworkVault = .shared) -> Data? {
        vault.data(for: artwork.hash) ?? (try? open(url))?.artworkData(artwork.hash)
    }

    /// Écrit les tags puis relit le fichier : ce qui est rendu est ce qui est vraiment sur le disque.
    @discardableResult
    public static func write(
        _ tags: AudioTags,
        to url: URL,
        options: WriteOptions = WriteOptions(),
        vault: ArtworkVault = .shared
    ) throws -> (tags: AudioTags, info: AudioInfo) {
        var document = try open(url)
        let before = document.tags
        let kept = Set(tags.artworks.map(\.hash))
        for artwork in before.artworks where !kept.contains(artwork.hash) {
            // L'image quitte le fichier : on la garde pour pouvoir annuler.
            if let data = document.artworkData(artwork.hash) { vault.keep(data, hash: artwork.hash) }
        }
        try document.apply(tags) { artwork in
            guard let data = vault.data(for: artwork.hash) else { throw TagError.artworkUnavailable }
            return data
        }
        let segments = try document.segments(options)
        try FileRewriter.rewrite(url, segments: segments, keepModificationDate: options.keepModificationDate)
        return try read(url)
    }

    static func open(_ url: URL) throws -> any TagDocument {
        let reader = try FileReader(url)
        let start = try reader.read(at: 0, count: 12)
        guard start.count == 12 else { throw TagError.unsupportedFormat }
        if start.hasPrefix("fLaC") { return try FLACDocument(reader, start: 0) }
        if start.hasPrefix("ftyp", at: 4) { return try MP4Document(reader) }
        if start.hasPrefix("RIFF"), start.hasPrefix("WAVE", at: 8) { return try ChunkDocument(reader, kind: .wav) }
        if start.hasPrefix("FORM"), start.hasPrefix("AIF", at: 8) { return try ChunkDocument(reader, kind: .aiff) }
        if let tagSize = ID3Tag.totalSize(header: start), try reader.read(at: tagSize, count: 4).hasPrefix("fLaC") {
            return try FLACDocument(reader, start: tagSize)
        }
        return try MP3Document(reader)
    }
}
