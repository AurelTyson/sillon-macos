import Foundation

struct FLACDocument: TagDocument {
    private struct Block {
        var type: UInt8
        var body: Bytes
    }

    private static let padding: UInt8 = 1, comment: UInt8 = 4, picture: UInt8 = 6

    /// Début du marqueur `fLaC` : certains fichiers portent un tag ID3 devant, qu'on laisse.
    private let start: Int
    private let audio: Range<Int>
    private var blocks: [Block] = []
    private var comments: VorbisComment
    let info: AudioInfo

    init(_ reader: FileReader, start: Int) throws {
        self.start = start
        var offset = start + 4
        var isLast = false
        while !isLast {
            let header = try reader.readExactly(at: offset, count: 4)
            isLast = header[0] & 0x80 != 0
            let size = header.be24(1)
            blocks.append(Block(type: header[0] & 0x7F, body: try reader.readExactly(at: offset + 4, count: size)))
            offset += 4 + size
        }
        audio = offset..<max(offset, reader.size)

        comments = try blocks.first { $0.type == Self.comment }.map { try VorbisComment($0.body) } ?? VorbisComment()
        guard let stream = blocks.first(where: { $0.type == 0 })?.body, stream.count >= 34 else {
            throw TagError.corrupted(String(localized: "bloc STREAMINFO absent"))
        }
        var info = AudioInfo(format: .flac)
        info.sampleRate = stream.be24(10) >> 4
        info.channels = Int(stream[12] >> 1) & 7 + 1
        info.bitDepth = (Int(stream[12] & 1) << 4 | Int(stream[13] >> 4)) + 1
        let samples = Int(stream[13] & 0x0F) << 32 | stream.be32(14)
        if info.sampleRate > 0, samples > 0 {
            info.duration = Double(samples) / Double(info.sampleRate)
            info.bitrate = Int(Double(audio.count) * 8 / info.duration / 1000)
        }
        info.isVariableBitrate = true
        info.encoder = String(decoding: comments.vendor, as: UTF8.self)
        info.tagKinds = blocks.contains { $0.type == Self.comment } ? "Vorbis" : ""
        self.info = info
    }

    var tags: AudioTags {
        var tags = comments.tags
        tags.artworks = blocks.filter { $0.type == Self.picture }.compactMap { Self.parsePicture($0.body)?.artwork }
        return tags
    }

    func artworkData(_ hash: String) -> Data? {
        blocks.lazy.filter { $0.type == Self.picture }.compactMap { Self.parsePicture($0.body) }
            .first { $0.artwork.hash == hash }?.data
    }

    mutating func apply(_ tags: AudioTags, artworkData: (Artwork) throws -> Data) throws {
        comments.apply(tags)
        guard tags.artworks != self.tags.artworks else { return }
        let existing = blocks.filter { $0.type == Self.picture }.map { ($0, Self.parsePicture($0.body)) }
        blocks.removeAll { $0.type == Self.picture }
        for artwork in tags.artworks {
            if let known = existing.first(where: { $0.1?.artwork == artwork }) {
                blocks.append(known.0)
            } else {
                let data = try existing.first { $0.1?.artwork.hash == artwork.hash }?.1?.data ?? artworkData(artwork)
                blocks.append(Block(type: Self.picture, body: Self.serialize(artwork, data)))
            }
        }
    }

    func segments(_ options: WriteOptions) throws -> [FileSegment] {
        var kept = blocks.filter { $0.type != Self.padding }
        let body = comments.serialized
        if let index = kept.firstIndex(where: { $0.type == Self.comment }) {
            kept[index].body = body
        } else {
            kept.insert(Block(type: Self.comment, body: body), at: min(1, kept.count))
        }
        guard kept.allSatisfy({ $0.body.count < 1 << 24 }) else { throw TagError.tooLarge(String(localized: "16 Mo au plus par image")) }

        // Même place si possible, pour ne pas déplacer l'audio.
        let available = audio.lowerBound - start - 4
        let needed = kept.reduce(0) { $0 + 4 + $1.body.count }
        let spare = available - needed
        let padding = spare == 0 ? nil : (4...(1 << 16)).contains(spare) ? spare - 4 : 8192
        if let padding { kept.append(Block(type: Self.padding, body: Bytes(repeating: 0, count: padding))) }

        var bytes = Bytes("fLaC".utf8)
        for (index, block) in kept.enumerated() {
            bytes.append(block.type | (index == kept.count - 1 ? 0x80 : 0))
            bytes.appendBE24(block.body.count)
            bytes += block.body
        }
        return [.copy(0..<start), .bytes(bytes), .copy(audio)]
    }

    // MARK: - Images

    private static func parsePicture(_ bytes: Bytes) -> (artwork: Artwork, data: Data)? {
        var offset = 0
        func number() -> Int? {
            guard offset + 4 <= bytes.count else { return nil }
            defer { offset += 4 }
            return bytes.be32(offset)
        }
        func block() -> Bytes? {
            guard let size = number(), offset + size <= bytes.count else { return nil }
            defer { offset += size }
            return Bytes(bytes[offset..<offset + size])
        }
        guard let kind = number(), let mime = block(), let caption = block() else { return nil }
        offset += 16
        guard let data = block().map({ Data($0) }) else { return nil }
        let artwork = Artwork(
            payload: data,
            mime: String(decoding: mime, as: UTF8.self),
            kind: Artwork.Kind(rawValue: kind) ?? .other,
            caption: String(decoding: caption, as: UTF8.self)
        )
        return (artwork, data)
    }

    private static func serialize(_ artwork: Artwork, _ data: Data) -> Bytes {
        var bytes = Bytes()
        bytes.appendBE32(artwork.kind.rawValue)
        for text in [artwork.mime, artwork.caption] {
            bytes.appendBE32(text.utf8.count)
            bytes += Bytes(text.utf8)
        }
        for number in [artwork.width, artwork.height, 24, 0, data.count] { bytes.appendBE32(number) }
        return bytes + data
    }
}
