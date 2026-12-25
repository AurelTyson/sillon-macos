import Foundation

/// M4A et M4B : les tags vivent dans `moov/udta/meta/ilst`, au format d'iTunes.
struct MP4Document: TagDocument {
    private struct Entry {
        var type: String
        var range: Range<Int>
    }

    private let entries: [Entry]
    private let moovRange: Range<Int>
    private let moov: [MP4Atom]
    /// Chaque entrée avec son atome d'origine, recopié tel quel si elle n'a pas changé.
    private var items: [(item: MP4Item, atom: MP4Atom?)]
    let info: AudioInfo

    init(_ reader: FileReader) throws {
        var entries: [Entry] = []
        var offset = 0
        while offset + 8 <= reader.size {
            let header = try reader.read(at: offset, count: 16)
            var size = header.be32(0)
            if size == 1, header.count == 16 { size = header.be64(8) } else if size == 0 { size = reader.size - offset }
            guard size >= 8, size <= reader.size - offset else { throw TagError.corrupted(String(localized: "atome MP4 tronqué")) }
            entries.append(Entry(type: header.latin1(4..<8), range: offset..<offset + size))
            offset += size
        }
        guard let moovEntry = entries.first(where: { $0.type == "moov" }) else { throw TagError.corrupted(String(localized: "atome moov absent")) }
        self.entries = entries
        moovRange = moovEntry.range
        let bytes = try reader.readExactly(at: moovRange.lowerBound, count: moovRange.count)
        moov = MP4Atom.parse(bytes, from: bytes.be32(0) == 1 ? 16 : 8)

        let list = Self.metaChildren(moov)["ilst"].map { MP4Atom.parse($0.body) } ?? []
        items = list.map { (MP4Item($0), $0) }
        info = Self.audioInfo(moov, mediaSize: entries.filter { $0.type == "mdat" }.reduce(0) { $0 + $1.range.count }, hasTags: !list.isEmpty)
    }

    /// `meta` est un atome « complet » : quatre octets de version précèdent ses enfants, sauf chez QuickTime.
    private static func metaOffset(_ meta: MP4Atom) -> Int {
        meta.body.hasPrefix("hdlr", at: 4) ? 0 : 4
    }

    private static func metaChildren(_ moov: [MP4Atom]) -> [MP4Atom] {
        guard let udta = moov["udta"], let meta = MP4Atom.parse(udta.body)["meta"] else { return [] }
        return MP4Atom.parse(meta.body, from: metaOffset(meta))
    }

    private static func audioInfo(_ moov: [MP4Atom], mediaSize: Int, hasTags: Bool) -> AudioInfo {
        var info = AudioInfo(format: .aac)
        info.tagKinds = hasTags ? "iTunes" : ""
        for track in moov where track.type == "trak" {
            guard let media = MP4Atom.parse(track.body)["mdia"].map({ MP4Atom.parse($0.body) }),
                  media["hdlr"]?.body.hasPrefix("soun", at: 8) == true,
                  let header = media["mdhd"]?.body, header.count >= 20 else { continue }
            let isLong = header[0] == 1 && header.count >= 32
            let scale = header.be32(isLong ? 20 : 12)
            let length = isLong ? header.be64(24) : header.be32(16)
            if scale > 0 { info.duration = Double(length) / Double(scale) }

            let table = media["minf"].map { MP4Atom.parse($0.body) }?["stbl"].map { MP4Atom.parse($0.body) }
            if let sample = table?["stsd"].flatMap({ MP4Atom.parse($0.body, from: 8).first }), sample.body.count >= 28 {
                info.channels = sample.body.be16(16)
                info.sampleRate = sample.body.be16(24)
                if sample.type == "alac" {
                    info.format = .alac
                    info.bitDepth = sample.body.be16(18)
                    // Le champ sur 16 bits ne va pas au-delà de 65 kHz ; le cookie ALAC donne la vraie valeur.
                    if let cookie = MP4Atom.parse(sample.body, from: 28)["alac"]?.body, cookie.count >= 28 {
                        info.bitDepth = Int(cookie[9])
                        info.channels = Int(cookie[13])
                        info.sampleRate = cookie.be32(24)
                    }
                }
            }
            break
        }
        if info.duration > 0 { info.bitrate = Int((Double(mediaSize) * 8 / info.duration / 1000).rounded()) }
        info.isVariableBitrate = true
        return info
    }

    // MARK: - Correspondances

    private static let itunes = "----:com.apple.iTunes:"

    /// Première clé : celle qu'on écrit.
    private static let textFields: [(TagField, [String])] = [
        (.title, ["©nam"]), (.artist, ["©ART"]), (.albumArtist, ["aART"]), (.album, ["©alb"]), (.genre, ["©gen"]),
        (.date, ["©day"]), (.grouping, ["©grp"]), (.composer, ["©wrt"]), (.comment, ["©cmt"]), (.lyrics, ["©lyr"]),
        (.copyright, ["cprt"]), (.encoderSettings, ["©too"]), (.titleSort, ["sonm"]), (.artistSort, ["soar"]),
        (.albumArtistSort, ["soaa"]), (.albumSort, ["soal"]), (.composerSort, ["soco"]), (.work, ["©wrk"]),
        (.movementName, ["©mvn"]), (.encodedBy, ["©enc"]),
        (.subtitle, [itunes + "SUBTITLE"]), (.discSubtitle, [itunes + "DISCSUBTITLE"]),
        (.initialKey, [itunes + "initialkey"]), (.mood, [itunes + "MOOD"]), (.language, [itunes + "LANGUAGE"]),
        (.lyricist, [itunes + "LYRICIST"]), (.conductor, [itunes + "CONDUCTOR", "©con"]),
        (.remixer, [itunes + "REMIXER"]), (.originalDate, [itunes + "ORIGINALDATE"]),
        (.publisher, [itunes + "LABEL", itunes + "PUBLISHER", "©pub"]), (.isrc, [itunes + "ISRC"]),
        (.catalogNumber, [itunes + "CATALOGNUMBER"]), (.barcode, [itunes + "BARCODE"]),
        (.mediaType, [itunes + "MEDIA"]), (.website, [itunes + "WEBSITE"]),
    ]

    private static let numbers: [(TagField, String, bytes: Int)] = [
        (.bpm, "tmpo", 2), (.compilation, "cpil", 1), (.movementNumber, "©mvi", 2), (.movementTotal, "©mvc", 2),
    ]
    private static let pairs: [(TagField, TagField, String)] = [
        (.trackNumber, .trackTotal, "trkn"), (.discNumber, .discTotal, "disk"),
    ]
    private static let rating = itunes + "RATING"

    private static let handledKeys: Set<String> = Set(textFields.flatMap(\.1)).union(numbers.map(\.1))
        .union(pairs.map(\.2)).union([rating, "gnre", "covr"])

    private func first(_ keys: [String]) -> MP4Item? {
        for key in keys {
            if let found = items.first(where: { $0.item.key.caseInsensitiveCompare(key) == .orderedSame }) { return found.item }
        }
        return nil
    }

    private static func isHandled(_ item: MP4Item) -> Bool {
        handledKeys.contains { $0.caseInsensitiveCompare(item.key) == .orderedSame }
    }

    // MARK: - TagDocument

    var tags: AudioTags {
        var tags = AudioTags()
        for (field, keys) in Self.textFields { tags.setList(first(keys)?.texts ?? [], for: field) }
        if tags[.genre].isEmpty, let code = first(["gnre"])?.number { tags[.genre] = ID3Genres.name(code - 1) ?? "" }
        for (field, key, _) in Self.numbers {
            guard let number = first([key])?.number, number > 0 else { continue }
            tags[field] = String(number)
        }
        for (number, total, key) in Self.pairs {
            guard let bytes = first([key])?.values.first?.bytes, bytes.count >= 6 else { continue }
            if bytes.be16(2) > 0 { tags[number] = String(bytes.be16(2)) }
            if bytes.be16(4) > 0 { tags[total] = String(bytes.be16(4)) }
        }
        if let rating = first([Self.rating])?.texts.first.flatMap(Int.init) {
            tags.stars = rating <= 5 ? rating : Int((Double(rating) / 20).rounded())
        }
        for value in items.filter({ $0.item.key == "covr" }).flatMap(\.item.values) where !value.bytes.isEmpty {
            tags.artworks.append(Artwork(payload: Data(value.bytes)))
        }
        for (item, atom) in items where !Self.isHandled(item) {
            if !item.texts.isEmpty {
                tags.extras.append(ExtraField(key: item.key, value: item.texts.joined(separator: AudioTags.separator)))
            } else if let number = item.number {
                tags.extras.append(ExtraField(key: item.key, value: String(number)))
            } else {
                tags.binaries.append(BinaryItem(key: item.key, payload: (atom ?? item.atom).body))
            }
        }
        return tags
    }

    func artworkData(_ hash: String) -> Data? {
        items.filter { $0.item.key == "covr" }.flatMap(\.item.values).first { $0.bytes.contentHash == hash }.map { Data($0.bytes) }
    }

    mutating func apply(_ new: AudioTags, artworkData: (Artwork) throws -> Data) throws {
        let current = tags
        func changed(_ field: TagField) -> Bool { new[field] != current[field] }

        for (field, keys) in Self.textFields where changed(field) {
            let texts = new.list(field)
            replace(field == .genre ? keys + ["gnre"] : keys, with: texts.isEmpty ? nil : MP4Item(key: keys[0], texts: texts))
        }
        for (field, key, size) in Self.numbers where changed(field) {
            let number = Int((Double(new[field].replacing(",", with: ".")) ?? 0).rounded())
            replace([key], with: number <= 0 ? nil : Self.number(key, number, size))
        }
        for (number, total, key) in Self.pairs where changed(number) || changed(total) {
            let values = [Int(new[number]) ?? 0, Int(new[total]) ?? 0]
            var bytes: Bytes = [0, 0]
            for value in values { bytes.appendBE16(min(0xFFFF, max(0, value))) }
            if key == "trkn" { bytes += [0, 0] }
            replace([key], with: values == [0, 0] ? nil : MP4Item(type: key, values: [.init(type: 0, bytes: bytes)]))
        }
        if changed(.rating) {
            replace([Self.rating], with: new.stars == 0 ? nil : MP4Item(key: Self.rating, texts: [String(new.stars * 20)]))
        }
        if new.artworks != current.artworks {
            let values = try new.artworks.map { artwork in
                let data = try self.artworkData(artwork.hash) ?? artworkData(artwork)
                return MP4Item.Value(type: artwork.mime == "image/png" ? MP4Item.png : MP4Item.jpeg, bytes: Bytes(data))
            }
            replace(["covr"], with: values.isEmpty ? nil : MP4Item(type: "covr", values: values))
        }
        if new.extras != current.extras { setExtras(new.extras) }
        if new.binaries != current.binaries {
            let kept = Set(new.binaries.map(\.id))
            items.removeAll { entry in
                guard !Self.isHandled(entry.item), entry.item.texts.isEmpty, entry.item.number == nil else { return false }
                return !kept.contains(BinaryItem(key: entry.item.key, payload: (entry.atom ?? entry.item.atom).body).id)
            }
        }
    }

    private static func number(_ key: String, _ value: Int, _ size: Int) -> MP4Item {
        let bytes = (0..<size).reversed().map { UInt8((value >> ($0 * 8)) & 0xFF) }
        return MP4Item(type: key, values: [.init(type: MP4Item.integer, bytes: bytes)])
    }

    private mutating func replace(_ keys: [String], with item: MP4Item?) {
        func matches(_ entry: (item: MP4Item, atom: MP4Atom?)) -> Bool {
            keys.contains { $0.caseInsensitiveCompare(entry.item.key) == .orderedSame }
        }
        let position = items.firstIndex(where: matches)
        items.removeAll(where: matches)
        if let item { items.insert((item, nil), at: min(position ?? items.count, items.count)) }
    }

    private mutating func setExtras(_ wanted: [ExtraField]) {
        var remaining = wanted
        items = items.compactMap { entry in
            guard !Self.isHandled(entry.item) else { return entry }
            let isText = !entry.item.texts.isEmpty
            guard isText || entry.item.number != nil else { return entry }
            guard let match = remaining.firstIndex(where: { $0.key == entry.item.key }) else { return nil }
            let new = remaining.remove(at: match)
            guard !new.value.isEmpty else { return nil }
            if isText {
                guard new.value != entry.item.texts.joined(separator: AudioTags.separator) else { return entry }
                let isList = entry.item.texts.count > 1
                return (MP4Item(key: new.key, texts: isList ? new.value.components(separatedBy: AudioTags.separator) : [new.value]), nil)
            }
            guard let number = Int(new.value), number >= 0, number != entry.item.number else { return entry }
            return (Self.number(new.key, number, entry.item.values[0].bytes.count), nil)
        }
        for extra in remaining where !extra.value.isEmpty && !extra.key.trimmed.isEmpty {
            let isNative = extra.key.hasPrefix("----:") || (extra.key.hasPrefix("©") && extra.key.count == 4)
            items.append((MP4Item(key: isNative ? extra.key : Self.itunes + ExtraKey.neutral(extra.key), texts: [extra.value]), nil))
        }
    }

    // MARK: - Écriture

    func segments(_ options: WriteOptions) throws -> [FileSegment] {
        let list = MP4Atom(type: "ilst", body: items.map { $0.atom ?? $0.item.atom }.serialized)
        let mediaFollows = entries.contains { $0.type == "mdat" && $0.range.lowerBound > moovRange.lowerBound }
        let size = moovRange.count

        // 1. Reprendre exactement la place de l'ancien `moov`, avec un atome `free` pour combler.
        let bare = rebuiltMoov(list, padding: nil)
        let spare = size - bare.count
        if spare == 0 { return replacingMoov(with: bare) }
        if spare >= 8, spare <= 1 << 16 || !mediaFollows { return replacingMoov(with: rebuiltMoov(list, padding: spare - 8)) }

        // 2. Sinon, un `moov` neuf. S'il précède l'audio, les adresses des échantillons se décalent d'autant.
        var padded = rebuiltMoov(list, padding: 2048)
        let shift = padded.count - size
        if mediaFollows {
            guard !entries.contains(where: { $0.type == "moof" }) else { throw TagError.fragmentedMP4 }
            try Self.shiftOffsets(in: &padded, by: shift, from: moovRange.upperBound)
        }
        return replacingMoov(with: padded)
    }

    private func replacingMoov(with bytes: Bytes) -> [FileSegment] {
        [.copy(0..<moovRange.lowerBound), .bytes(bytes), .copy(moovRange.upperBound..<(entries.last?.range.upperBound ?? moovRange.upperBound))]
    }

    private func rebuiltMoov(_ list: MP4Atom, padding: Int?) -> Bytes {
        var children = moov
        var userData = moov["udta"].map { MP4Atom.parse($0.body) } ?? []
        var prefix: Bytes = [0, 0, 0, 0]
        var metaAtoms: [MP4Atom] = []
        if let meta = userData["meta"] {
            let offset = Self.metaOffset(meta)
            prefix = Bytes(meta.body[..<min(offset, meta.body.count)])
            metaAtoms = MP4Atom.parse(meta.body, from: offset)
        }
        if metaAtoms["hdlr"] == nil {
            var handler = Bytes(repeating: 0, count: 8)
            handler += Bytes("mdirappl".utf8) + Bytes(repeating: 0, count: 9)
            metaAtoms.insert(MP4Atom(type: "hdlr", body: handler), at: 0)
        }
        metaAtoms.removeAll { $0.type == "free" }
        if let index = metaAtoms.firstIndex(where: { $0.type == "ilst" }) { metaAtoms[index] = list } else { metaAtoms.append(list) }
        if let padding { metaAtoms.append(MP4Atom(type: "free", body: Bytes(repeating: 0, count: padding))) }

        let meta = MP4Atom(type: "meta", body: prefix + metaAtoms.serialized)
        if let index = userData.firstIndex(where: { $0.type == "meta" }) { userData[index] = meta } else { userData.append(meta) }
        let udta = MP4Atom(type: "udta", body: userData.serialized)
        if let index = children.firstIndex(where: { $0.type == "udta" }) { children[index] = udta } else { children.append(udta) }
        return MP4Atom(type: "moov", body: children.serialized).serialized
    }

    /// Corrige les tables `stco` et `co64` : l'audio placé après `moov` a bougé.
    private static func shiftOffsets(in bytes: inout Bytes, by shift: Int, from threshold: Int) throws {
        func walk(_ range: Range<Int>) throws {
            var offset = range.lowerBound
            while offset + 8 <= range.upperBound {
                var size = bytes.be32(offset)
                var header = 8
                if size == 1 {
                    size = bytes.be64(offset + 8)
                    header = 16
                }
                guard size >= header, offset + size <= range.upperBound else { return }
                let body = offset + header
                switch bytes.latin1(offset + 4..<offset + 8) {
                case "trak", "mdia", "minf", "stbl":
                    try walk(body..<offset + size)
                case "stco":
                    for index in 0..<bytes.be32(body + 4) {
                        let position = body + 8 + index * 4
                        let old = bytes.be32(position)
                        guard old >= threshold else { continue }
                        guard old + shift <= 0xFFFF_FFFF else { throw TagError.tooLarge(String(localized: "4 Go")) }
                        bytes.putBE32(old + shift, at: position)
                    }
                case "co64":
                    for index in 0..<bytes.be32(body + 4) {
                        let position = body + 8 + index * 8
                        let old = bytes.be64(position)
                        if old >= threshold { bytes.putBE64(old + shift, at: position) }
                    }
                default:
                    break
                }
                offset += size
            }
        }
        try walk(8..<bytes.count)
    }
}
