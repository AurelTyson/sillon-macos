import Foundation

/// Les quatre encodages de texte d'ID3v2.
enum ID3Text {
    static let latin1: UInt8 = 0
    static let utf16: UInt8 = 1
    static let utf16BigEndian: UInt8 = 2
    static let utf8: UInt8 = 3

    /// Encodage le plus simple que la version du tag autorise pour ces textes.
    static func bestEncoding(for texts: [String], version: Int) -> UInt8 {
        if version >= 4 { return utf8 }
        return texts.allSatisfy { $0.composed.latin1Bytes != nil } ? latin1 : utf16
    }

    static func encode(_ text: String, _ encoding: UInt8) -> Bytes {
        let text = text.composed
        switch encoding {
        case utf8:
            return Bytes(text.utf8)
        case utf16, utf16BigEndian:
            var bytes: Bytes = encoding == utf16 ? [0xFF, 0xFE] : []
            for unit in text.utf16 {
                let low = UInt8(unit & 0xFF), high = UInt8(unit >> 8)
                bytes += encoding == utf16 ? [low, high] : [high, low]
            }
            return bytes
        default:
            return text.lossyLatin1Bytes
        }
    }

    static func terminator(_ encoding: UInt8) -> Bytes {
        encoding == utf16 || encoding == utf16BigEndian ? [0, 0] : [0]
    }

    /// Toutes les valeurs d'un cadre texte, séparées par des zéros.
    static func decodeList(_ bytes: Bytes, _ encoding: UInt8) -> [String] {
        var values: [String] = []
        var offset = 0
        var littleEndian = encoding != utf16BigEndian
        while offset < bytes.count {
            let (range, next) = field(in: bytes, from: offset, encoding)
            values.append(decode(Bytes(bytes[range]), encoding, &littleEndian))
            offset = next
        }
        while values.last?.isEmpty == true { values.removeLast() }
        return values
    }

    static func decode(_ bytes: Bytes, _ encoding: UInt8) -> String {
        var littleEndian = encoding != utf16BigEndian
        return decode(bytes, encoding, &littleEndian)
    }

    /// Plage du texte qui commence à `offset`, et position après son zéro final.
    static func field(in bytes: Bytes, from offset: Int, _ encoding: UInt8) -> (Range<Int>, next: Int) {
        if encoding == utf16 || encoding == utf16BigEndian {
            var index = offset
            while index + 1 < bytes.count {
                if bytes[index] == 0, bytes[index + 1] == 0 { return (offset..<index, index + 2) }
                index += 2
            }
            return (offset..<bytes.count, bytes.count)
        }
        let end = bytes[offset...].firstIndex(of: 0) ?? bytes.count
        return (offset..<end, min(end + 1, bytes.count))
    }

    private static func decode(_ bytes: Bytes, _ encoding: UInt8, _ littleEndian: inout Bool) -> String {
        switch encoding {
        case utf8:
            return String(decoding: bytes, as: UTF8.self)
        case utf16, utf16BigEndian:
            var start = 0
            if bytes.count >= 2 {
                if bytes[0] == 0xFF, bytes[1] == 0xFE {
                    littleEndian = true
                    start = 2
                } else if bytes[0] == 0xFE, bytes[1] == 0xFF {
                    littleEndian = false
                    start = 2
                }
            }
            var units: [UInt16] = []
            var index = start
            while index + 1 < bytes.count {
                let first = UInt16(bytes[index]), second = UInt16(bytes[index + 1])
                units.append(littleEndian ? (second << 8) | first : (first << 8) | second)
                index += 2
            }
            return String(decoding: units, as: UTF16.self)
        default:
            // Beaucoup de logiciels écrivent du Windows-1252 en le déclarant Latin-1.
            return String(bytes: bytes, encoding: .windowsCP1252) ?? bytes.latin1(0..<bytes.count)
        }
    }
}
