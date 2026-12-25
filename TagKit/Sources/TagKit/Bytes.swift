import Foundation

typealias Bytes = [UInt8]

// Lecture et écriture d'entiers dans des octets bruts.
extension Array where Element == UInt8 {
    func be16(_ offset: Int) -> Int {
        let high = Int(self[offset]) << 8
        return high | Int(self[offset + 1])
    }

    func be24(_ offset: Int) -> Int {
        let high = Int(self[offset]) << 16
        return high | be16(offset + 1)
    }

    func be32(_ offset: Int) -> Int {
        let high = be16(offset) << 16
        return high | be16(offset + 2)
    }

    func be64(_ offset: Int) -> Int {
        let high = UInt64(be32(offset)) << 32
        return Int(clamping: high | UInt64(be32(offset + 4)))
    }

    func le16(_ offset: Int) -> Int {
        let high = Int(self[offset + 1]) << 8
        return high | Int(self[offset])
    }

    func le32(_ offset: Int) -> Int {
        let high = le16(offset + 2) << 16
        return high | le16(offset)
    }

    /// Entier « syncsafe » d'ID3 : sept bits utiles par octet.
    func syncsafe(_ offset: Int) -> Int {
        var value = 0
        for index in 0..<4 {
            value = (value << 7) | Int(self[offset + index] & 0x7F)
        }
        return value
    }

    func hasPrefix(_ text: String, at offset: Int = 0) -> Bool {
        let wanted = Array(text.utf8)
        guard offset >= 0, count >= offset + wanted.count else { return false }
        for index in wanted.indices where self[offset + index] != wanted[index] {
            return false
        }
        return true
    }

    func latin1(_ range: Range<Int>) -> String {
        var scalars = String.UnicodeScalarView()
        for byte in self[range] {
            scalars.append(Unicode.Scalar(byte))
        }
        return String(scalars)
    }

    mutating func appendBE16(_ value: Int) {
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8(value & 0xFF))
    }

    mutating func appendBE24(_ value: Int) {
        append(UInt8((value >> 16) & 0xFF))
        appendBE16(value)
    }

    mutating func appendBE32(_ value: Int) {
        appendBE16((value >> 16) & 0xFFFF)
        appendBE16(value & 0xFFFF)
    }

    mutating func appendBE64(_ value: Int) {
        appendBE32((value >> 32) & 0xFFFF_FFFF)
        appendBE32(value & 0xFFFF_FFFF)
    }

    mutating func appendLE32(_ value: Int) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }

    mutating func appendSyncsafe(_ value: Int) {
        append(UInt8((value >> 21) & 0x7F))
        append(UInt8((value >> 14) & 0x7F))
        append(UInt8((value >> 7) & 0x7F))
        append(UInt8(value & 0x7F))
    }

    mutating func putBE32(_ value: Int, at offset: Int) {
        self[offset] = UInt8((value >> 24) & 0xFF)
        self[offset + 1] = UInt8((value >> 16) & 0xFF)
        self[offset + 2] = UInt8((value >> 8) & 0xFF)
        self[offset + 3] = UInt8(value & 0xFF)
    }

    mutating func putBE64(_ value: Int, at offset: Int) {
        putBE32((value >> 32) & 0xFFFF_FFFF, at: offset)
        putBE32(value & 0xFFFF_FFFF, at: offset + 4)
    }
}

extension String {
    /// Octets Latin-1, ou `nil` si un caractère n'y existe pas.
    var latin1Bytes: Bytes? {
        var bytes = Bytes()
        bytes.reserveCapacity(utf8.count)
        for scalar in unicodeScalars {
            guard scalar.value <= 0xFF else { return nil }
            bytes.append(UInt8(scalar.value))
        }
        return bytes
    }

    /// Latin-1 avec « ? » pour ce qui n'y entre pas (ID3v1).
    var lossyLatin1Bytes: Bytes {
        unicodeScalars.map { $0.value <= 0xFF ? UInt8($0.value) : 0x3F }
    }

    /// Forme composée : « é » en un seul caractère, comme l'attendent les lecteurs.
    var composed: String { precomposedStringWithCanonicalMapping }

    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
