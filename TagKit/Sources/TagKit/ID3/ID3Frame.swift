import Compression
import Foundation

/// Un cadre ID3v2, son contenu déjà débarrassé de la compression et de la désynchronisation.
struct ID3Frame: Equatable {
    var id: String
    var payload: Bytes
    /// Drapeaux d'origine d'un cadre qu'on ne sait pas ouvrir (chiffré) : on le recopie tel quel.
    var opaqueFlags: Bytes?

    init(id: String, payload: Bytes, opaqueFlags: Bytes? = nil) {
        self.id = id
        self.payload = payload
        self.opaqueFlags = opaqueFlags
    }
}

// MARK: - Contenus structurés

extension ID3Frame {
    /// Textes d'un cadre `T***`, hors `TXXX`.
    var texts: [String] {
        guard let encoding = payload.first else { return [] }
        return ID3Text.decodeList(Bytes(payload.dropFirst()), encoding)
    }

    static func text(_ id: String, _ values: [String], version: Int) -> ID3Frame {
        // ID3v2.3 n'admet qu'une valeur par cadre.
        let values = version >= 4 ? values : [values.joined(separator: AudioTags.separator)]
        let encoding = ID3Text.bestEncoding(for: values, version: version)
        var payload: Bytes = [encoding]
        for (index, value) in values.enumerated() {
            if index > 0 { payload += ID3Text.terminator(encoding) }
            payload += ID3Text.encode(value, encoding)
        }
        return ID3Frame(id: id, payload: payload)
    }

    /// `TXXX` et `WXXX` : une description puis une valeur.
    var described: (description: String, values: [String])? {
        guard let encoding = payload.first else { return nil }
        let (range, next) = ID3Text.field(in: payload, from: 1, encoding)
        let description = ID3Text.decode(Bytes(payload[range]), encoding)
        let rest = Bytes(payload[next...])
        let values = id == "WXXX"
            ? [ID3Text.decode(Bytes(rest.prefix { $0 != 0 }), ID3Text.latin1)]
            : ID3Text.decodeList(rest, encoding)
        return (description, values)
    }

    static func described(_ id: String, _ description: String, _ values: [String], version: Int) -> ID3Frame {
        if id == "WXXX" {
            let encoding = ID3Text.bestEncoding(for: [description], version: version)
            let url = values.first?.lossyLatin1Bytes ?? []
            return ID3Frame(
                id: id,
                payload: [encoding] + ID3Text.encode(description, encoding) + ID3Text.terminator(encoding) + url
            )
        }
        let values = version >= 4 ? values : [values.joined(separator: AudioTags.separator)]
        let encoding = ID3Text.bestEncoding(for: values + [description], version: version)
        var payload: Bytes = [encoding] + ID3Text.encode(description, encoding)
        for value in values {
            payload += ID3Text.terminator(encoding) + ID3Text.encode(value, encoding)
        }
        return ID3Frame(id: id, payload: payload)
    }

    /// `COMM` et `USLT` : une langue, une description et un texte.
    struct Comment {
        var language: String
        var description: String
        var text: String
    }

    var comment: Comment? {
        guard payload.count >= 4 else { return nil }
        let encoding = payload[0]
        let (range, next) = ID3Text.field(in: payload, from: 4, encoding)
        let (body, _) = ID3Text.field(in: payload, from: next, encoding)
        return Comment(
            language: payload.latin1(1..<4),
            description: ID3Text.decode(Bytes(payload[range]), encoding),
            text: ID3Text.decode(Bytes(payload[body]), encoding)
        )
    }

    static func comment(_ id: String, _ comment: Comment, version: Int) -> ID3Frame {
        let encoding = ID3Text.bestEncoding(for: [comment.description, comment.text], version: version)
        let language = Bytes((comment.language + "   ").lossyLatin1Bytes.prefix(3))
        var payload: Bytes = [encoding] + language
        payload += ID3Text.encode(comment.description, encoding) + ID3Text.terminator(encoding)
        payload += ID3Text.encode(comment.text, encoding)
        return ID3Frame(id: id, payload: payload)
    }

    /// `APIC` : une image embarquée. `nil` pour un simple lien vers une image.
    struct Picture {
        var mime: String
        var kind: Int
        var caption: String
        var data: Bytes
    }

    var picture: Picture? {
        guard payload.count > 4 else { return nil }
        let encoding = payload[0]
        let (mimeRange, afterMime) = ID3Text.field(in: payload, from: 1, ID3Text.latin1)
        let mime = payload.latin1(mimeRange)
        guard mime != "-->", afterMime < payload.count else { return nil }
        let (captionRange, start) = ID3Text.field(in: payload, from: afterMime + 1, encoding)
        guard start < payload.count else { return nil }
        return Picture(
            mime: mime.contains("/") ? mime : "image/\(mime.lowercased())",
            kind: Int(payload[afterMime]),
            caption: ID3Text.decode(Bytes(payload[captionRange]), encoding),
            data: Bytes(payload[start...])
        )
    }

    static func picture(_ picture: Picture, version: Int) -> ID3Frame {
        let encoding = ID3Text.bestEncoding(for: [picture.caption], version: version)
        var payload: Bytes = [encoding] + picture.mime.lossyLatin1Bytes + [0, UInt8(clamping: picture.kind)]
        payload += ID3Text.encode(picture.caption, encoding) + ID3Text.terminator(encoding)
        payload += picture.data
        return ID3Frame(id: "APIC", payload: payload)
    }
}

// MARK: - Lecture et écriture

extension ID3Frame {
    static func isValidID(_ id: ArraySlice<UInt8>) -> Bool {
        id.allSatisfy { (0x41...0x5A).contains($0) || (0x30...0x39).contains($0) }
    }

    /// Lit une suite de cadres. S'arrête au rembourrage ou au premier cadre illisible.
    static func parse(_ bytes: Bytes, from start: Int, version: Int, unsynchronised: Bool) -> [ID3Frame] {
        var frames: [ID3Frame] = []
        var offset = start
        let headerSize = version == 2 ? 6 : 10
        while offset + headerSize <= bytes.count, bytes[offset] != 0 {
            var id: String
            let size: Int
            var flags: Bytes = [0, 0]
            if version == 2 {
                guard isValidID(bytes[offset..<offset + 3]) else { break }
                id = bytes.latin1(offset..<offset + 3)
                size = bytes.be24(offset + 3)
            } else {
                // iTunes a longtemps écrit des identifiants de trois lettres dans des tags 2.3.
                let isShort = bytes[offset + 3] == 0 || bytes[offset + 3] == 0x20
                guard isValidID(bytes[offset..<offset + (isShort ? 3 : 4)]) else { break }
                id = bytes.latin1(offset..<offset + (isShort ? 3 : 4))
                size = version == 4 ? frameSizeV4(bytes, at: offset) : bytes.be32(offset + 4)
                flags = [bytes[offset + 8], bytes[offset + 9]]
            }
            offset += headerSize
            guard size > 0 else { continue }
            guard offset + size <= bytes.count else { break }
            var payload = Bytes(bytes[offset..<offset + size])
            offset += size

            if id.count == 3 {
                guard let modern = modernIDs[id] else { continue }
                if id == "PIC" { payload = modernPicture(payload) }
                id = modern
            }
            frames.append(unpack(id: id, payload: payload, flags: flags, version: version, unsynchronised: unsynchronised))
        }
        return frames
    }

    func serialized(version: Int) -> Bytes {
        var bytes = Bytes(id.utf8.prefix(4))
        if version == 4 { bytes.appendSyncsafe(payload.count) } else { bytes.appendBE32(payload.count) }
        bytes += opaqueFlags ?? [0, 0]
        return bytes + payload
    }

    /// Certains logiciels écrivent en 2.4 des tailles ordinaires au lieu de « syncsafe ».
    /// On retient l'interprétation qui tombe sur un cadre, du rembourrage ou la fin.
    private static func frameSizeV4(_ bytes: Bytes, at offset: Int) -> Int {
        let plain = bytes.be32(offset + 4)
        let safe = bytes.syncsafe(offset + 4)
        if plain == safe { return safe }
        if bytes[offset + 4..<offset + 8].contains(where: { $0 > 0x7F }) { return plain }
        func landsWell(_ size: Int) -> Bool {
            let next = offset + 10 + size
            if next == bytes.count { return true }
            guard next + 4 <= bytes.count else { return false }
            return bytes[next] == 0 || isValidID(bytes[next..<next + 4])
        }
        return !landsWell(safe) && landsWell(plain) ? plain : safe
    }

    private static func unpack(id: String, payload: Bytes, flags: Bytes, version: Int, unsynchronised: Bool) -> ID3Frame {
        var body = payload
        let format = flags[1]
        if version == 3 {
            let compressed = format & 0x80 != 0, encrypted = format & 0x40 != 0, grouped = format & 0x20 != 0
            if encrypted { return ID3Frame(id: id, payload: payload, opaqueFlags: flags) }
            var expected = 0
            if compressed, body.count >= 4 {
                expected = body.be32(0)
                body.removeFirst(4)
            }
            if grouped, !body.isEmpty { body.removeFirst() }
            if compressed {
                guard let inflated = inflate(body, expected: expected) else {
                    return ID3Frame(id: id, payload: payload, opaqueFlags: flags)
                }
                body = inflated
            }
        } else if version == 4 {
            let grouped = format & 0x40 != 0, compressed = format & 0x08 != 0, encrypted = format & 0x04 != 0
            let hasLength = format & 0x01 != 0
            if encrypted { return ID3Frame(id: id, payload: payload, opaqueFlags: flags) }
            var expected = 0
            if grouped, !body.isEmpty { body.removeFirst() }
            if hasLength, body.count >= 4 {
                expected = body.syncsafe(0)
                body.removeFirst(4)
            }
            if format & 0x02 != 0 || unsynchronised { body = resynchronise(body) }
            if compressed {
                guard let inflated = inflate(body, expected: expected) else {
                    return ID3Frame(id: id, payload: payload, opaqueFlags: flags)
                }
                body = inflated
            }
        }
        return ID3Frame(id: id, payload: body)
    }

    /// Retire les zéros glissés après chaque 0xFF par la désynchronisation.
    static func resynchronise(_ bytes: Bytes) -> Bytes {
        var result = Bytes()
        result.reserveCapacity(bytes.count)
        var index = 0
        while index < bytes.count {
            result.append(bytes[index])
            if bytes[index] == 0xFF, index + 1 < bytes.count, bytes[index + 1] == 0 { index += 1 }
            index += 1
        }
        return result
    }

    private static func inflate(_ bytes: Bytes, expected: Int) -> Bytes? {
        guard bytes.count > 2, expected > 0, expected < 1 << 28 else { return nil }
        // Compression attend du « deflate » nu, sans les deux octets d'en-tête zlib.
        let source = Bytes(bytes.dropFirst(2))
        var output = Bytes(repeating: 0, count: expected)
        let written = compression_decode_buffer(&output, expected, source, source.count, nil, COMPRESSION_ZLIB)
        return written == expected ? output : nil
    }

    /// `PIC` d'ID3v2.2 : un format sur trois lettres à la place du type MIME.
    private static func modernPicture(_ payload: Bytes) -> Bytes {
        guard payload.count > 5 else { return payload }
        let format = payload.latin1(1..<4).uppercased()
        let mime = switch format {
        case "PNG": "image/png"
        case "-->": "-->"
        default: "image/jpeg"
        }
        return [payload[0]] + Bytes(mime.utf8) + [0] + payload[4...]
    }

    private static let modernIDs: [String: String] = [
        "TT1": "TIT1", "TT2": "TIT2", "TT3": "TIT3", "TP1": "TPE1", "TP2": "TPE2", "TP3": "TPE3", "TP4": "TPE4",
        "TCM": "TCOM", "TXT": "TEXT", "TLA": "TLAN", "TCO": "TCON", "TAL": "TALB", "TPA": "TPOS", "TRK": "TRCK",
        "TRC": "TSRC", "TYE": "TYER", "TDA": "TDAT", "TIM": "TIME", "TRD": "TRDA", "TMT": "TMED", "TFT": "TFLT",
        "TBP": "TBPM", "TCR": "TCOP", "TPB": "TPUB", "TEN": "TENC", "TSS": "TSSE", "TOF": "TOFN", "TLE": "TLEN",
        "TSI": "TSIZ", "TDY": "TDLY", "TKE": "TKEY", "TOT": "TOAL", "TOA": "TOPE", "TOL": "TOLY", "TOR": "TORY",
        "TXX": "TXXX", "WAF": "WOAF", "WAR": "WOAR", "WAS": "WOAS", "WCM": "WCOM", "WCP": "WCOP", "WPB": "WPUB",
        "WXX": "WXXX", "IPL": "IPLS", "MCI": "MCDI", "ETC": "ETCO", "MLL": "MLLT", "STC": "SYTC", "ULT": "USLT",
        "SLT": "SYLT", "COM": "COMM", "RVA": "RVAD", "EQU": "EQUA", "REV": "RVRB", "PIC": "APIC", "GEO": "GEOB",
        "CNT": "PCNT", "POP": "POPM", "BUF": "RBUF", "CRA": "AENC", "LNK": "LINK", "UFI": "UFID", "TCP": "TCMP",
        "TST": "TSOT", "TSP": "TSOP", "TS2": "TSO2", "TSA": "TSOA", "TSC": "TSOC", "GP1": "GRP1", "MVN": "MVNM",
        "MVI": "MVIN", "PCS": "PCST", "TCT": "TCAT", "TDS": "TDES", "TID": "TGID", "WFD": "WFED", "TKW": "TKWD",
    ]
}
