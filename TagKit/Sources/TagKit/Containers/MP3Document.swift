import Foundation

/// MP3 : un tag ID3v2 en tête, l'audio, puis parfois un APEv2 et un ID3v1 en queue.
struct MP3Document: TagDocument {
    private var id3: ID3Tag?
    private let tagSize: Int
    private let old: Bytes?
    private let fileSize: Int
    let info: AudioInfo

    init(_ reader: FileReader) throws {
        fileSize = reader.size
        let header = try reader.read(at: 0, count: 10)
        if let size = ID3Tag.totalSize(header: header) {
            tagSize = min(size, reader.size)
            id3 = ID3Tag(try reader.read(at: 0, count: tagSize))
        } else {
            tagSize = 0
        }
        let tail = try reader.read(at: reader.size - ID3v1.size, count: ID3v1.size)
        old = ID3v1.isPresent(tail) ? tail : nil

        let end = fileSize - (old == nil ? 0 : ID3v1.size)
        let audio = tagSize..<max(tagSize, end)
        guard let stream = try MPEGAudio(reader, range: audio) else {
            guard id3 != nil else { throw TagError.unsupportedFormat }
            throw TagError.corrupted(String(localized: "aucune trame audio"))
        }
        var info = stream.info
        var kinds: [String] = []
        if let id3 { kinds.append("ID3v2.\(id3.readVersion)") }
        if old != nil { kinds.append("ID3v1") }
        if try reader.read(at: end - 32, count: 8).hasPrefix("APETAGEX") { kinds.append("APEv2") }
        info.tagKinds = kinds.joined(separator: ", ")
        self.info = info
    }

    var tags: AudioTags {
        id3?.tags ?? old.map(ID3v1.tags) ?? AudioTags()
    }

    func artworkData(_ hash: String) -> Data? { id3?.artworkData(hash) }

    mutating func apply(_ tags: AudioTags, artworkData: (Artwork) throws -> Data) throws {
        var tag = id3 ?? ID3Tag(version: 3)
        try tag.apply(tags, artworkData: artworkData)
        id3 = tag
    }

    func segments(_ options: WriteOptions) throws -> [FileSegment] {
        var head = Bytes()
        if var tag = id3 {
            switch options.id3Version {
            case .keep: break
            case .v23: tag.convert(to: 3)
            case .v24: tag.convert(to: 4)
            }
            head = try tag.serialized(fitting: tagSize)
        }
        let end = fileSize - (old == nil ? 0 : ID3v1.size)
        var segments: [FileSegment] = [.bytes(head), .copy(tagSize..<end)]
        let writesOld = switch options.id3v1 {
        case .always: true
        case .updateIfPresent: old != nil
        case .remove: false
        }
        if writesOld { segments.append(.bytes(ID3v1.serialized(tags))) }
        return segments
    }
}
