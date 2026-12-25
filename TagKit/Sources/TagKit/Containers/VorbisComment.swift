import Foundation

/// Les « commentaires Vorbis » de FLAC : des paires `CLÉ=valeur` en UTF-8.
struct VorbisComment {
    private(set) var vendor: Bytes
    private(set) var entries: [(key: String, value: String)]

    init() {
        vendor = Bytes("Sillon".utf8)
        entries = []
    }

    init(_ bytes: Bytes) throws {
        var offset = 0
        func next() throws -> Bytes {
            guard offset + 4 <= bytes.count else { throw TagError.corrupted(String(localized: "commentaires Vorbis")) }
            let size = bytes.le32(offset)
            guard offset + 4 + size <= bytes.count else { throw TagError.corrupted(String(localized: "commentaires Vorbis")) }
            defer { offset += 4 + size }
            return Bytes(bytes[offset + 4..<offset + 4 + size])
        }
        vendor = try next()
        entries = []
        guard offset + 4 <= bytes.count else { return }
        let count = bytes.le32(offset)
        offset += 4
        for _ in 0..<count {
            let entry = String(decoding: try next(), as: UTF8.self)
            guard let equal = entry.firstIndex(of: "=") else { continue }
            entries.append((String(entry[..<equal]), String(entry[entry.index(after: equal)...])))
        }
    }

    /// Première clé : celle qu'on écrit. Les suivantes sont des variantes reconnues à la lecture.
    private static let fields: [(TagField, [String])] = [
        (.title, ["TITLE"]), (.subtitle, ["SUBTITLE"]), (.artist, ["ARTIST"]),
        (.albumArtist, ["ALBUMARTIST", "ALBUM ARTIST", "ALBUM_ARTIST"]), (.album, ["ALBUM"]), (.genre, ["GENRE"]),
        (.date, ["DATE", "YEAR"]), (.discSubtitle, ["DISCSUBTITLE"]), (.compilation, ["COMPILATION"]),
        (.bpm, ["BPM"]), (.initialKey, ["INITIALKEY", "KEY"]), (.mood, ["MOOD"]),
        (.language, ["LANGUAGE"]), (.grouping, ["GROUPING"]), (.composer, ["COMPOSER"]), (.lyricist, ["LYRICIST"]),
        (.conductor, ["CONDUCTOR"]), (.remixer, ["REMIXER"]), (.work, ["WORK"]), (.movementName, ["MOVEMENTNAME"]),
        (.comment, ["COMMENT", "DESCRIPTION"]), (.lyrics, ["LYRICS", "UNSYNCEDLYRICS"]),
        (.originalDate, ["ORIGINALDATE"]), (.publisher, ["LABEL", "PUBLISHER", "ORGANIZATION"]),
        (.copyright, ["COPYRIGHT"]), (.isrc, ["ISRC"]), (.catalogNumber, ["CATALOGNUMBER"]), (.barcode, ["BARCODE"]),
        (.mediaType, ["MEDIA"]), (.website, ["WEBSITE"]), (.encodedBy, ["ENCODEDBY", "ENCODED-BY"]),
        (.encoderSettings, ["ENCODER"]), (.titleSort, ["TITLESORT"]), (.artistSort, ["ARTISTSORT"]),
        (.albumArtistSort, ["ALBUMARTISTSORT"]), (.albumSort, ["ALBUMSORT"]), (.composerSort, ["COMPOSERSORT"]),
    ]

    private static let pairs: [(TagField, [String], TagField, [String])] = [
        (.trackNumber, ["TRACKNUMBER"], .trackTotal, ["TRACKTOTAL", "TOTALTRACKS"]),
        (.discNumber, ["DISCNUMBER"], .discTotal, ["DISCTOTAL", "TOTALDISCS"]),
        (.movementNumber, ["MOVEMENT"], .movementTotal, ["MOVEMENTTOTAL"]),
    ]

    private static let handledKeys: Set<String> = Set(fields.flatMap(\.1))
        .union(pairs.flatMap { $0.1 + $0.3 }).union(["RATING"])

    private func values(_ keys: [String]) -> [String] {
        for key in keys {
            let found = entries.filter { $0.key.uppercased() == key }.map(\.value)
            if !found.isEmpty { return found }
        }
        return []
    }

    var tags: AudioTags {
        var tags = AudioTags()
        for (field, keys) in Self.fields { tags.setList(values(keys), for: field) }
        if tags[.compilation] != "1" { tags[.compilation] = "" }
        for (number, numberKeys, total, totalKeys) in Self.pairs {
            let parts = (values(numberKeys).first ?? "").split(separator: "/", maxSplits: 1)
            tags[number] = parts.first.map { String($0).trimmed } ?? ""
            tags[total] = values(totalKeys).first ?? (parts.count > 1 ? String(parts[1]).trimmed : "")
        }
        if let rating = values(["RATING"]).first.flatMap(Int.init) {
            tags.stars = rating <= 5 ? rating : Int((Double(rating) / 20).rounded())
        }
        tags.extras = entries.filter { !Self.handledKeys.contains($0.key.uppercased()) }
            .map { ExtraField(key: $0.key, value: $0.value) }
        return tags
    }

    mutating func apply(_ new: AudioTags) {
        let current = tags
        func changed(_ field: TagField) -> Bool { new[field] != current[field] }

        for (field, keys) in Self.fields where changed(field) { replace(keys, with: new.list(field)) }
        for (number, numberKeys, total, totalKeys) in Self.pairs where changed(number) || changed(total) {
            replace(numberKeys, with: new.list(number))
            replace(totalKeys, with: new.list(total))
        }
        if changed(.rating) { replace(["RATING"], with: new.stars == 0 ? [] : [String(new.stars * 20)]) }
        if new.extras != current.extras {
            entries.removeAll { !Self.handledKeys.contains($0.key.uppercased()) }
            for extra in new.extras where !extra.value.isEmpty {
                // La norme n'admet que l'ASCII imprimable, sans « = ».
                let key = ExtraKey.neutral(extra.key).filter { $0.isASCII && $0 != "=" && !$0.isNewline }
                if !key.isEmpty { entries.append((key, extra.value.composed)) }
            }
        }
    }

    private mutating func replace(_ keys: [String], with values: [String]) {
        let position = entries.firstIndex { keys.contains($0.key.uppercased()) }
        entries.removeAll { keys.contains($0.key.uppercased()) }
        let new = values.map { (key: keys[0], value: $0.composed) }
        entries.insert(contentsOf: new, at: min(position ?? entries.count, entries.count))
    }

    var serialized: Bytes {
        var bytes = Bytes()
        bytes.appendLE32(vendor.count)
        bytes += vendor
        bytes.appendLE32(entries.count)
        for entry in entries {
            let text = Bytes("\(entry.key)=\(entry.value)".utf8)
            bytes.appendLE32(text.count)
            bytes += text
        }
        return bytes
    }
}
