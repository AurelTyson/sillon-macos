import Foundation

/// WAV et AIFF : une suite de blocs, dont un peut contenir un tag ID3v2.
struct ChunkDocument: TagDocument {
    enum Kind { case wav, aiff }

    private struct Chunk {
        var id: String
        /// En-tête de huit octets compris, sans l'octet de bourrage éventuel.
        var range: Range<Int>
        var body: Range<Int> { range.lowerBound + 8..<range.upperBound }
    }

    private let kind: Kind
    private let chunks: [Chunk]
    private let fileSize: Int
    private let form: Bytes
    private var id3: ID3Tag?
    private var listInfo: [(id: String, value: Bytes)] = []
    /// Début du bloc `LIST` de type INFO ; un WAV peut en avoir d'autres, à ne pas toucher.
    private var infoStart: Int?
    let info: AudioInfo

    init(_ reader: FileReader, kind: Kind) throws {
        self.kind = kind
        fileSize = reader.size
        form = try reader.readExactly(at: 0, count: 12)

        var chunks: [Chunk] = []
        var offset = 12
        while offset + 8 <= reader.size {
            let header = try reader.readExactly(at: offset, count: 8)
            let size = kind == .wav ? header.le32(4) : header.be32(4)
            let end = min(reader.size, offset + 8 + size)
            chunks.append(Chunk(id: header.latin1(0..<4), range: offset..<end))
            offset = end + (size & 1)
        }
        self.chunks = chunks

        var info = AudioInfo(format: kind == .wav ? .wav : .aiff)
        var kinds: [String] = []
        for chunk in chunks {
            switch chunk.id {
            case "id3 ", "ID3 ":
                id3 = ID3Tag(try reader.read(at: chunk.body.lowerBound, count: chunk.body.count))
                if let id3 { kinds.append("ID3v2.\(id3.readVersion)") }
            case "LIST":
                let body = try reader.read(at: chunk.body.lowerBound, count: min(chunk.body.count, 1 << 20))
                if body.hasPrefix("INFO") {
                    listInfo = Self.parseInfo(body)
                    infoStart = chunk.range.lowerBound
                    kinds.append("INFO")
                }
            case "fmt ":
                let body = try reader.read(at: chunk.body.lowerBound, count: 16)
                guard body.count == 16 else { throw TagError.corrupted(String(localized: "bloc fmt")) }
                info.channels = body.le16(2)
                info.sampleRate = body.le32(4)
                info.bitrate = body.le32(8) * 8 / 1000
                info.bitDepth = body.le16(14)
            case "COMM":
                let body = try reader.read(at: chunk.body.lowerBound, count: 18)
                guard body.count == 18 else { throw TagError.corrupted(String(localized: "bloc COMM")) }
                info.channels = body.be16(0)
                info.bitDepth = body.be16(6)
                info.sampleRate = Self.extended(body)
                if info.sampleRate > 0 { info.duration = Double(body.be32(2)) / Double(info.sampleRate) }
                info.bitrate = info.sampleRate * info.channels * info.bitDepth / 1000
            default:
                break
            }
        }
        if kind == .wav, let data = chunks.first(where: { $0.id == "data" }), info.bitrate > 0 {
            info.duration = Double(data.body.count) * 8 / Double(info.bitrate * 1000)
        }
        info.tagKinds = kinds.joined(separator: ", ")
        self.info = info
    }

    /// Fréquence d'échantillonnage d'un AIFF : un flottant sur 80 bits.
    private static func extended(_ body: Bytes) -> Int {
        let exponent = (body.be16(8) & 0x7FFF) - 16383
        guard (0...31).contains(exponent) else { return 0 }
        return body.be32(10) >> (31 - exponent)
    }

    // MARK: - LIST INFO

    private static let infoFields: [(TagField, String)] = [
        (.title, "INAM"), (.artist, "IART"), (.album, "IPRD"), (.comment, "ICMT"), (.date, "ICRD"),
        (.genre, "IGNR"), (.trackNumber, "ITRK"), (.copyright, "ICOP"),
    ]

    private static func parseInfo(_ body: Bytes) -> [(id: String, value: Bytes)] {
        var items: [(id: String, value: Bytes)] = []
        var offset = 4
        while offset + 8 <= body.count {
            let size = body.le32(offset + 4)
            let end = min(body.count, offset + 8 + size)
            items.append((body.latin1(offset..<offset + 4), Bytes(body[offset + 8..<end])))
            offset = end + (size & 1)
        }
        return items
    }

    private var infoTags: AudioTags {
        var tags = AudioTags()
        for (field, id) in Self.infoFields {
            guard let item = listInfo.first(where: { $0.id == id }) else { continue }
            let bytes = Bytes(item.value.prefix { $0 != 0 })
            tags[field] = (String(bytes: bytes, encoding: .utf8) ?? ID3Text.decode(bytes, ID3Text.latin1)).trimmed
        }
        return tags
    }

    // MARK: - TagDocument

    var tags: AudioTags { id3?.tags ?? infoTags }

    func artworkData(_ hash: String) -> Data? { id3?.artworkData(hash) }

    mutating func apply(_ tags: AudioTags, artworkData: (Artwork) throws -> Data) throws {
        var tag = id3 ?? ID3Tag(version: 3)
        try tag.apply(tags, artworkData: artworkData)
        id3 = tag
        guard infoStart != nil else { return }
        // D'autres logiciels ne lisent que ces textes-là : on ne les laisse pas mentir.
        for (field, id) in Self.infoFields {
            listInfo.removeAll { $0.id == id }
            if !tags[field].isEmpty { listInfo.append((id, Bytes(tags[field].utf8) + [0])) }
        }
    }

    func segments(_ options: WriteOptions) throws -> [FileSegment] {
        guard form.hasPrefix("RIFF") || form.hasPrefix("FORM") else { throw TagError.unsupportedFormat }
        var tail: [FileSegment] = []
        var length = 4
        func add(_ segment: FileSegment) {
            tail.append(segment)
            length += segment.count
        }
        for chunk in chunks where !["id3 ", "ID3 "].contains(chunk.id) {
            if chunk.range.lowerBound == infoStart { continue }
            let isPadded = chunk.range.count & 1 == 1
            let hasPadByte = isPadded && chunk.range.upperBound < fileSize
            add(.copy(chunk.range.lowerBound..<chunk.range.upperBound + (hasPadByte ? 1 : 0)))
            if isPadded, !hasPadByte { add(.bytes([0])) }
        }
        if !listInfo.isEmpty {
            var body = Bytes("INFO".utf8)
            for item in listInfo {
                body += Bytes(item.id.utf8)
                body.appendLE32(item.value.count)
                body += item.value + (item.value.count & 1 == 1 ? [0] : [])
            }
            add(.bytes(chunk("LIST", body)))
        }
        if var tag = id3 {
            switch options.id3Version {
            case .keep: break
            case .v23: tag.convert(to: 3)
            case .v24: tag.convert(to: 4)
            }
            let bytes = try tag.serialized(fitting: 0, padding: 0)
            if !bytes.isEmpty { add(.bytes(chunk(kind == .wav ? "id3 " : "ID3 ", bytes))) }
        }
        guard length < 0xFFFF_FFFF else { throw TagError.tooLarge(String(localized: "4 Go")) }

        var head = Bytes(form[0..<4])
        if kind == .wav { head.appendLE32(length) } else { head.appendBE32(length) }
        head += form[8..<12]
        return [.bytes(head)] + tail
    }

    private func chunk(_ id: String, _ body: Bytes) -> Bytes {
        var bytes = Bytes(id.utf8)
        if kind == .wav { bytes.appendLE32(body.count) } else { bytes.appendBE32(body.count) }
        bytes += body
        if body.count & 1 == 1 { bytes.append(0) }
        return bytes
    }
}
