import Foundation

/// Le petit tag historique des 128 derniers octets d'un MP3.
enum ID3v1 {
    static let size = 128

    static func isPresent(_ bytes: Bytes) -> Bool {
        bytes.count == size && bytes.hasPrefix("TAG")
    }

    static func tags(_ bytes: Bytes) -> AudioTags {
        func text(_ range: Range<Int>) -> String {
            let used = Bytes(bytes[range].prefix { $0 != 0 })
            return ID3Text.decode(used, ID3Text.latin1).trimmed
        }
        var tags = AudioTags()
        tags[.title] = text(3..<33)
        tags[.artist] = text(33..<63)
        tags[.album] = text(63..<93)
        tags[.date] = text(93..<97)
        if bytes[125] == 0, bytes[126] != 0 {
            tags[.comment] = text(97..<125)
            tags[.trackNumber] = String(bytes[126])
        } else {
            tags[.comment] = text(97..<127)
        }
        tags[.genre] = ID3Genres.name(Int(bytes[127])) ?? ""
        return tags
    }

    static func serialized(_ tags: AudioTags) -> Bytes {
        func field(_ text: String, _ count: Int) -> Bytes {
            let bytes = Bytes(text.composed.lossyLatin1Bytes.prefix(count))
            return bytes + Bytes(repeating: 0, count: count - bytes.count)
        }
        var bytes = Bytes("TAG".utf8)
        bytes += field(tags[.title], 30) + field(tags[.artist], 30) + field(tags[.album], 30)
        bytes += field(tags.year.map(String.init) ?? "", 4)
        bytes += field(tags[.comment], 28) + [0, UInt8(clamping: Int(tags[.trackNumber]) ?? 0)]
        bytes.append(ID3Genres.code(for: tags.list(.genre).first ?? ""))
        return bytes
    }
}
