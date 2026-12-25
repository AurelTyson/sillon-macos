import Foundation

/// Un atome MP4 en mémoire.
struct MP4Atom {
    var type: String
    var body: Bytes

    /// Découpe une suite d'atomes. S'arrête au premier atome incohérent.
    static func parse(_ bytes: Bytes, from start: Int = 0) -> [MP4Atom] {
        var atoms: [MP4Atom] = []
        var offset = start
        while offset + 8 <= bytes.count {
            var size = bytes.be32(offset)
            var header = 8
            if size == 1, offset + 16 <= bytes.count {
                size = bytes.be64(offset + 8)
                header = 16
            } else if size == 0 {
                size = bytes.count - offset
            }
            guard size >= header, offset + size <= bytes.count else { break }
            atoms.append(MP4Atom(type: bytes.latin1(offset + 4..<offset + 8), body: Bytes(bytes[offset + header..<offset + size])))
            offset += size
        }
        return atoms
    }

    var serialized: Bytes {
        var bytes = Bytes()
        bytes.reserveCapacity(body.count + 8)
        bytes.appendBE32(body.count + 8)
        bytes += type.lossyLatin1Bytes
        return bytes + body
    }
}

extension [MP4Atom] {
    subscript(type: String) -> MP4Atom? { first { $0.type == type } }

    var serialized: Bytes { flatMap(\.serialized) }
}

/// Une entrée de la liste `ilst` d'iTunes.
struct MP4Item: Equatable {
    struct Value: Equatable {
        var type: Int
        var locale: Int = 0
        var bytes: Bytes
    }

    static let utf8 = 1, jpeg = 13, png = 14, integer = 21

    var type: String
    /// Domaine et nom d'un champ libre `----`.
    var mean = ""
    var name = ""
    var values: [Value]

    init(_ atom: MP4Atom) {
        type = atom.type
        values = []
        for child in MP4Atom.parse(atom.body) {
            switch child.type {
            case "mean": mean = String(decoding: child.body.dropFirst(4), as: UTF8.self)
            case "name": name = String(decoding: child.body.dropFirst(4), as: UTF8.self)
            case "data" where child.body.count >= 8:
                values.append(Value(type: child.body.be32(0), locale: child.body.be32(4), bytes: Bytes(child.body[8...])))
            default: break
            }
        }
    }

    init(type: String, values: [Value]) {
        self.type = type
        self.values = values
    }

    init(key: String, texts: [String]) {
        let parts = key.split(separator: ":", maxSplits: 2).map(String.init)
        type = parts[0]
        if parts.count == 3 {
            mean = parts[1]
            name = parts[2]
        }
        values = texts.map { Value(type: Self.utf8, bytes: Bytes($0.composed.utf8)) }
    }

    var key: String { type == "----" ? "----:\(mean):\(name)" : type }

    var texts: [String] {
        values.filter { $0.type == Self.utf8 || (type == "----" && $0.type == 0) }
            .map { String(decoding: $0.bytes, as: UTF8.self) }
    }

    /// Entier signé des atomes numériques (`tmpo`, `cpil`, `stik`…).
    var number: Int? {
        guard let value = values.first, value.type == Self.integer || value.type == 0, (1...8).contains(value.bytes.count) else { return nil }
        return value.bytes.reduce(0) { ($0 << 8) | Int($1) }
    }

    var atom: MP4Atom {
        var children: [MP4Atom] = []
        if type == "----" {
            children.append(MP4Atom(type: "mean", body: [0, 0, 0, 0] + Bytes(mean.utf8)))
            children.append(MP4Atom(type: "name", body: [0, 0, 0, 0] + Bytes(name.utf8)))
        }
        for value in values {
            var body = Bytes()
            body.appendBE32(value.type)
            body.appendBE32(value.locale)
            children.append(MP4Atom(type: "data", body: body + value.bytes))
        }
        return MP4Atom(type: type, body: children.serialized)
    }
}
