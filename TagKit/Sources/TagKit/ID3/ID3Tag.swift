import Foundation

/// Un tag ID3v2. À l'écriture, seuls les champs modifiés changent :
/// tous les autres cadres sont recopiés octet pour octet.
struct ID3Tag {
    /// Version majeure telle que lue (2, 3 ou 4). Un tag 2.2 est converti en 2.3 à l'écriture.
    private(set) var readVersion: Int
    /// Version des cadres en mémoire, 3 ou 4.
    private(set) var version: Int
    private(set) var frames: [ID3Frame]
    /// Place occupée dans le fichier, en-tête et rembourrage compris.
    private(set) var originalSize: Int

    init(version: Int) {
        readVersion = version
        self.version = version
        frames = []
        originalSize = 0
    }

    /// Taille totale annoncée par un en-tête de dix octets, ou `nil` s'il n'y a pas de tag.
    static func totalSize(header: Bytes) -> Int? {
        guard header.count >= 10, header.hasPrefix("ID3"), (2...4).contains(header[3]), header[4] != 0xFF else { return nil }
        let hasFooter = header[3] == 4 && header[5] & 0x10 != 0
        return 10 + header.syncsafe(6) + (hasFooter ? 10 : 0)
    }

    init?(_ bytes: Bytes) {
        guard let total = Self.totalSize(header: bytes) else { return nil }
        let major = Int(bytes[3])
        let flags = bytes[5]
        let end = min(bytes.count, 10 + bytes.syncsafe(6))
        var body = Bytes(bytes[10..<end])
        let unsynchronised = flags & 0x80 != 0
        if unsynchronised, major < 4 { body = ID3Frame.resynchronise(body) }

        var start = 0
        if flags & 0x40 != 0, major > 2, body.count >= 4 {
            start = major == 4 ? body.syncsafe(0) : body.be32(0) + 4
        }
        readVersion = major
        version = major == 4 ? 4 : 3
        originalSize = total
        frames = start < body.count
            ? ID3Frame.parse(body, from: start, version: major, unsynchronised: unsynchronised)
            : []
    }

    // MARK: - Correspondances

    private static let textFields: [(TagField, String)] = [
        (.title, "TIT2"), (.subtitle, "TIT3"), (.artist, "TPE1"), (.albumArtist, "TPE2"), (.album, "TALB"),
        (.discSubtitle, "TSST"), (.compilation, "TCMP"), (.bpm, "TBPM"), (.initialKey, "TKEY"), (.mood, "TMOO"),
        (.language, "TLAN"), (.grouping, "TIT1"), (.composer, "TCOM"), (.lyricist, "TEXT"), (.conductor, "TPE3"),
        (.remixer, "TPE4"), (.movementName, "MVNM"), (.publisher, "TPUB"), (.copyright, "TCOP"), (.isrc, "TSRC"),
        (.mediaType, "TMED"), (.encodedBy, "TENC"), (.encoderSettings, "TSSE"), (.titleSort, "TSOT"),
        (.artistSort, "TSOP"), (.albumArtistSort, "TSO2"), (.albumSort, "TSOA"), (.composerSort, "TSOC"),
        (.genre, "TCON"),
    ]

    private static let pairs: [(number: TagField, total: TagField, id: String)] = [
        (.trackNumber, .trackTotal, "TRCK"), (.discNumber, .discTotal, "TPOS"),
        (.movementNumber, .movementTotal, "MVIN"),
    ]

    private static let userFields: [(TagField, String)] = [
        (.catalogNumber, "CATALOGNUMBER"), (.barcode, "BARCODE"), (.work, "WORK"),
    ]

    private static let dateIDs: Set<String> = ["TDRC", "TYER", "TDAT", "TIME", "TRDA"]
    private static let originalDateIDs: Set<String> = ["TDOR", "TORY"]

    private static let handledIDs = Set(textFields.map(\.1)).union(pairs.map(\.id))
        .union(dateIDs).union(originalDateIDs).union(["WOAR"])

    // MARK: - Lecture

    var tags: AudioTags {
        var tags = AudioTags()
        for (field, id) in Self.textFields {
            let values = texts(id)
            switch field {
            case .genre: tags.setList(values.flatMap(ID3Genres.resolve), for: field)
            case .compilation: tags[.compilation] = values.first == "1" ? "1" : ""
            default: tags.setList(values, for: field)
            }
        }
        for pair in Self.pairs {
            let parts = (texts(pair.id).first ?? "").split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
            tags[pair.number] = parts.first.map { String($0).trimmed } ?? ""
            tags[pair.total] = parts.count > 1 ? String(parts[1]).trimmed : ""
        }
        for (field, name) in Self.userFields {
            tags.setList(frames.first { Self.isUser($0, name) }?.described?.values ?? [], for: field)
        }
        tags[.date] = texts("TDRC").first ?? legacyDate
        tags[.originalDate] = texts("TDOR").first ?? texts("TORY").first ?? ""
        tags[.website] = frames.first { $0.id == "WOAR" }.map { ID3Text.decode(Bytes($0.payload.prefix { $0 != 0 }), 0) } ?? ""
        tags[.comment] = mainIndex(of: "COMM").flatMap { frames[$0].comment?.text } ?? ""
        tags[.lyrics] = mainIndex(of: "USLT").flatMap { frames[$0].comment?.text } ?? ""
        if let popularity = mainIndex(of: "POPM") { tags.stars = Self.stars(in: frames[popularity]) }

        for index in frames.indices {
            switch role(at: index) {
            case .field: break
            case .artwork(let artwork): tags.artworks.append(artwork)
            case .extra(let extra): tags.extras.append(extra)
            case .binary(let item): tags.binaries.append(item)
            }
        }
        return tags
    }

    func artworkData(_ hash: String) -> Data? {
        for frame in frames where frame.id == "APIC" {
            if let picture = frame.picture, picture.data.contentHash == hash { return Data(picture.data) }
        }
        return nil
    }

    private enum Role {
        case field, artwork(Artwork), extra(ExtraField), binary(BinaryItem)
    }

    private func role(at index: Int) -> Role {
        let frame = frames[index]
        let id = frame.id
        if frame.opaqueFlags != nil { return .binary(BinaryItem(key: id, detail: String(localized: "chiffré"), payload: frame.payload)) }
        if Self.handledIDs.contains(id) { return .field }
        switch id {
        case "APIC":
            guard let artwork = Self.artwork(frame) else { break }
            return .artwork(artwork)
        case "TXXX", "WXXX":
            if Self.userFields.contains(where: { Self.isUser(frame, $0.1) }) { return .field }
            guard let described = frame.described else { break }
            return .extra(ExtraField(key: "\(id):\(described.description)", value: joined(described.values)))
        case "COMM", "USLT":
            if index == mainIndex(of: id) { return .field }
            guard let comment = frame.comment else { break }
            return .extra(ExtraField(key: "\(id):\(comment.description):\(comment.language)", value: comment.text))
        case "POPM":
            if index == mainIndex(of: id) { return .field }
        case _ where id.hasPrefix("T"), "IPLS", "GRP1":
            return .extra(ExtraField(key: id, value: joined(frame.texts)))
        case _ where id.hasPrefix("W"):
            return .extra(ExtraField(key: id, value: ID3Text.decode(Bytes(frame.payload.prefix { $0 != 0 }), 0)))
        default:
            break
        }
        return .binary(BinaryItem(key: id, detail: Self.detail(of: frame), payload: frame.payload))
    }

    private static func artwork(_ frame: ID3Frame) -> Artwork? {
        guard let picture = frame.picture else { return nil }
        return Artwork(
            payload: Data(picture.data),
            mime: picture.mime,
            kind: Artwork.Kind(rawValue: picture.kind) ?? .other,
            caption: picture.caption
        )
    }

    /// Propriétaire d'un `PRIV`, d'un `UFID`… : la première chaîne lisible du cadre.
    private static func detail(of frame: ID3Frame) -> String {
        guard ["PRIV", "UFID", "CHAP", "CTOC", "POPM"].contains(frame.id) else { return "" }
        return frame.payload.latin1(0..<(frame.payload.firstIndex(of: 0) ?? 0))
    }

    private func texts(_ id: String) -> [String] {
        frames.filter { $0.id == id && $0.opaqueFlags == nil }.flatMap(\.texts)
    }

    private static func isUser(_ frame: ID3Frame, _ name: String) -> Bool {
        frame.id == "TXXX" && frame.described?.description.caseInsensitiveCompare(name) == .orderedSame
    }

    /// Le commentaire sans description est celui que montrent les lecteurs ;
    /// iTunes en ajoute d'autres pour ses réglages (`iTunNORM`…).
    private func mainIndex(of id: String) -> Int? {
        if id == "COMM" {
            return frames.firstIndex { $0.id == id && $0.comment?.description.isEmpty == true }
        }
        return frames.firstIndex { $0.id == id }
    }

    /// ID3v2.3 répartit la date entre l'année, « JJMM » et « HHMM ».
    private var legacyDate: String {
        guard let year = texts("TYER").first, !year.isEmpty else { return texts("TRDA").first ?? "" }
        guard let day = texts("TDAT").first, day.count == 4, day.allSatisfy(\.isNumber), year.count == 4 else { return year }
        return "\(year)-\(day.suffix(2))-\(day.prefix(2))"
    }

    private func joined(_ values: [String]) -> String { values.joined(separator: AudioTags.separator) }

    // MARK: - Modification

    mutating func apply(_ new: AudioTags, artworkData: (Artwork) throws -> Data) throws {
        let current = tags
        let changed = Set(TagField.allCases.filter { new[$0] != current[$0] })

        for (field, id) in Self.textFields where changed.contains(field) {
            replace(id, with: new.list(field).isEmpty ? nil : .text(id, new.list(field), version: version))
        }
        for pair in Self.pairs where changed.contains(pair.number) || changed.contains(pair.total) {
            let number = new[pair.number], total = new[pair.total]
            let text = total.isEmpty ? number : "\(number)/\(total)"
            replace(pair.id, with: text.isEmpty ? nil : .text(pair.id, [text], version: version))
        }
        for (field, name) in Self.userFields where changed.contains(field) {
            let values = new.list(field)
            replace(where: { Self.isUser($0, name) }, with: values.isEmpty ? [] : [.described("TXXX", name, values, version: version)])
        }
        if changed.contains(.date) { setDate(new[.date]) }
        if changed.contains(.originalDate) {
            let id = version == 4 ? "TDOR" : "TORY"
            let value = version == 4 ? new[.originalDate] : String(new[.originalDate].prefix(4))
            replace(where: { Self.originalDateIDs.contains($0.id) }, with: value.isEmpty ? [] : [.text(id, [value], version: version)])
        }
        if changed.contains(.website) {
            replace("WOAR", with: new[.website].isEmpty ? nil : ID3Frame(id: "WOAR", payload: new[.website].lossyLatin1Bytes))
        }
        if changed.contains(.comment) { setComment("COMM", new[.comment]) }
        if changed.contains(.lyrics) { setComment("USLT", new[.lyrics]) }
        if changed.contains(.rating) { setStars(new.stars) }

        if new.artworks != current.artworks { try setArtworks(new.artworks, artworkData) }
        if new.extras != current.extras { setExtras(new.extras) }
        if new.binaries != current.binaries { keepBinaries(new.binaries) }
    }

    private mutating func replace(_ id: String, with frame: ID3Frame?) {
        replace(where: { $0.id == id }, with: frame.map { [$0] } ?? [])
    }

    /// Remplace des cadres en gardant leur place dans le tag.
    private mutating func replace(where matches: (ID3Frame) -> Bool, with new: [ID3Frame]) {
        let position = frames.firstIndex(where: matches)
        frames.removeAll(where: matches)
        if let position { frames.insert(contentsOf: new, at: min(position, frames.count)) } else { frames += new }
    }

    private mutating func setDate(_ date: String) {
        var new: [ID3Frame] = []
        if version == 4 {
            if !date.isEmpty { new = [.text("TDRC", [date], version: version)] }
        } else if !date.isEmpty {
            new = [.text("TYER", [String(date.prefix(4))], version: version)]
            if let match = date.firstMatch(of: /^\d{4}-(\d{2})-(\d{2})/) {
                new.append(.text("TDAT", ["\(match.output.2)\(match.output.1)"], version: version))
            }
        }
        replace(where: { Self.dateIDs.contains($0.id) }, with: new)
    }

    private mutating func setComment(_ id: String, _ text: String) {
        let index = mainIndex(of: id)
        if text.isEmpty {
            if let index { frames.remove(at: index) }
            return
        }
        var comment = index.flatMap { frames[$0].comment } ?? ID3Frame.Comment(language: "eng", description: "", text: "")
        comment.text = text
        let frame = ID3Frame.comment(id, comment, version: version)
        if let index { frames[index] = frame } else { frames.append(frame) }
    }

    private static let starBytes: [UInt8] = [0, 1, 64, 128, 196, 255]

    private static func stars(in frame: ID3Frame) -> Int {
        guard let end = frame.payload.firstIndex(of: 0), end + 1 < frame.payload.count else { return 0 }
        return switch frame.payload[end + 1] {
        case 0: 0
        case 1..<32: 1
        case 32..<96: 2
        case 96..<160: 3
        case 160..<224: 4
        default: 5
        }
    }

    private mutating func setStars(_ stars: Int) {
        let index = mainIndex(of: "POPM")
        // Adresse que l'Explorateur Windows et la plupart des lecteurs reconnaissent.
        var payload = index.map { frames[$0].payload } ?? Bytes("Windows Media Player 9 Series".utf8) + [0, 0]
        guard let end = payload.firstIndex(of: 0) else { return }
        if end + 1 < payload.count { payload[end + 1] = Self.starBytes[stars] } else { payload.append(Self.starBytes[stars]) }
        let hasCounter = payload.count > end + 2
        if stars == 0, !hasCounter {
            if let index { frames.remove(at: index) }
        } else if let index {
            frames[index].payload = payload
        } else {
            frames.append(ID3Frame(id: "POPM", payload: payload))
        }
    }

    private mutating func setArtworks(_ artworks: [Artwork], _ data: (Artwork) throws -> Data) throws {
        var existing: [(Artwork, ID3Frame)] = []
        for frame in frames where frame.id == "APIC" && frame.opaqueFlags == nil {
            if let artwork = Self.artwork(frame) { existing.append((artwork, frame)) }
        }
        var new: [ID3Frame] = []
        for artwork in artworks {
            if let known = existing.first(where: { $0.0 == artwork }) {
                new.append(known.1)
                continue
            }
            let bytes = try existing.first { $0.0.hash == artwork.hash }?.1.picture?.data ?? Bytes(data(artwork))
            new.append(.picture(
                .init(mime: artwork.mime, kind: artwork.kind.rawValue, caption: artwork.caption, data: bytes),
                version: version
            ))
        }
        replace(where: { $0.id == "APIC" && $0.opaqueFlags == nil && Self.artwork($0) != nil }, with: new)
    }

    private mutating func setExtras(_ wanted: [ExtraField]) {
        var remaining = wanted
        var kept: [ID3Frame] = []
        for index in frames.indices {
            guard case .extra(let extra) = role(at: index) else {
                kept.append(frames[index])
                continue
            }
            guard let match = remaining.firstIndex(where: { $0.key == extra.key }) else { continue }
            let new = remaining.remove(at: match)
            if new.value == extra.value {
                kept.append(frames[index])
            } else if !new.value.isEmpty {
                let wasList = (frames[index].id == "TXXX" ? frames[index].described?.values.count : frames[index].texts.count) ?? 0 > 1
                kept.append(extraFrame(new, splitting: wasList))
            }
        }
        frames = kept
        for extra in remaining where !extra.value.isEmpty && !extra.key.trimmed.isEmpty {
            frames.append(extraFrame(extra, splitting: false))
        }
    }

    private func extraFrame(_ extra: ExtraField, splitting: Bool) -> ID3Frame {
        let values = splitting ? extra.value.components(separatedBy: AudioTags.separator) : [extra.value]
        let key = extra.key
        for id in ["TXXX", "WXXX"] where key.hasPrefix(id + ":") {
            return .described(id, String(key.dropFirst(5)), values, version: version)
        }
        for id in ["COMM", "USLT"] where key.hasPrefix(id + ":") {
            let rest = key.dropFirst(5)
            let split = rest.lastIndex(of: ":")
            let description = String(split.map { rest[..<$0] } ?? rest)
            let language = split.map { String(rest[rest.index(after: $0)...]) } ?? "eng"
            return .comment(id, .init(language: language, description: description, text: extra.value), version: version)
        }
        let isFrameID = key.utf8.count == 4 && ID3Frame.isValidID(ArraySlice(key.utf8))
        if isFrameID, key.hasPrefix("T") || key == "IPLS" || key == "GRP1" { return .text(key, values, version: version) }
        if isFrameID, key.hasPrefix("W") { return ID3Frame(id: key, payload: extra.value.lossyLatin1Bytes) }
        return .described("TXXX", ExtraKey.neutral(key), values, version: version)
    }

    private mutating func keepBinaries(_ wanted: [BinaryItem]) {
        let ids = Set(wanted.map(\.id))
        let kept = frames.indices.filter { index in
            guard case .binary(let item) = role(at: index) else { return true }
            return ids.contains(item.id)
        }
        frames = kept.map { frames[$0] }
    }

    // MARK: - Changement de version

    /// Passe d'ID3v2.3 à 2.4 ou l'inverse : encodages, dates et tailles diffèrent.
    mutating func convert(to target: Int) {
        // Un cadre chiffré ne peut pas être traduit : on garde alors la version d'origine.
        guard target != version, !frames.contains(where: { $0.opaqueFlags != nil }) else { return }
        let before = tags
        let source = version
        version = target
        frames = frames.compactMap { Self.recoded($0, from: source, to: target) }
        if target == 4 {
            // Le 2.3 colle les valeurs multiples avec « ; » ; le 2.4 sait les séparer.
            for (field, id) in Self.textFields where field.isMultiValued && before[field].contains(";") {
                let values = before[field].split(separator: ";").map { String($0).trimmed }.filter { !$0.isEmpty }
                replace(id, with: .text(id, values, version: target))
            }
        }
        replace(where: { Self.originalDateIDs.contains($0.id) }, with: [])
        setDate(before[.date])
        if !before[.originalDate].isEmpty {
            let value = target == 4 ? before[.originalDate] : String(before[.originalDate].prefix(4))
            frames.append(.text(target == 4 ? "TDOR" : "TORY", [value], version: target))
        }
    }

    private static func recoded(_ frame: ID3Frame, from source: Int, to target: Int) -> ID3Frame? {
        var frame = frame
        switch frame.id {
        case "TXXX", "WXXX":
            guard let described = frame.described else { return frame }
            return .described(frame.id, described.description, described.values, version: target)
        case "COMM", "USLT":
            guard let comment = frame.comment else { return frame }
            return .comment(frame.id, comment, version: target)
        case "APIC":
            guard let picture = frame.picture else { return frame }
            return .picture(picture, version: target)
        case "TIPL" where target == 3:
            return .text("IPLS", frame.texts, version: 4).legacyEncoded
        case "IPLS" where target == 4:
            return .text("TIPL", frame.texts, version: target)
        case "ASPI", "SEEK":
            return nil
        case "CHAP", "CTOC":
            frame.payload = recodedChapter(frame, from: source, to: target)
            return frame
        case _ where frame.id.hasPrefix("T") || ["GRP1", "MVNM", "MVIN"].contains(frame.id):
            return .text(frame.id, frame.texts, version: target)
        default:
            return frame
        }
    }

    /// Un chapitre contient lui-même des cadres (titre, image…), à traduire aussi.
    private static func recodedChapter(_ frame: ID3Frame, from source: Int, to target: Int) -> Bytes {
        let payload = frame.payload
        guard let end = payload.firstIndex(of: 0) else { return payload }
        var start = end + 1
        if frame.id == "CHAP" {
            start += 16
        } else {
            guard start + 2 <= payload.count else { return payload }
            let children = Int(payload[start + 1])
            start += 2
            for _ in 0..<children {
                guard start < payload.count, let next = payload[start...].firstIndex(of: 0) else { return payload }
                start = next + 1
            }
        }
        guard start <= payload.count else { return payload }
        let children = ID3Frame.parse(payload, from: start, version: source, unsynchronised: false)
        return payload[..<start] + children.compactMap { recoded($0, from: source, to: target) }
            .flatMap { $0.serialized(version: target) }
    }

    // MARK: - Écriture

    /// Le tag entier, prêt à être posé en tête de fichier. Il réutilise la place existante
    /// quand il y tient, pour ne pas déplacer l'audio.
    func serialized(fitting available: Int, padding: Int = 4096) throws -> Bytes {
        guard !frames.isEmpty else { return [] }
        var body = Bytes()
        for frame in frames { body += frame.serialized(version: version) }
        let needed = 10 + body.count
        let fits = needed <= available && available - needed <= 1 << 16
        let total = fits ? available : needed + padding
        guard total - 10 < 1 << 28 else { throw TagError.tooLarge(String(localized: "256 Mo au plus pour un tag ID3")) }
        var bytes: Bytes = [0x49, 0x44, 0x33, UInt8(version), 0, 0]
        bytes.appendSyncsafe(total - 10)
        bytes += body
        bytes += Bytes(repeating: 0, count: total - bytes.count)
        return bytes
    }
}

extension ID3Frame {
    /// `IPLS` accepte une liste même en 2.3, mais pas l'UTF-8.
    fileprivate var legacyEncoded: ID3Frame {
        let values = texts
        let encoding = ID3Text.bestEncoding(for: values, version: 3)
        var payload: Bytes = [encoding]
        for value in values { payload += ID3Text.encode(value, encoding) + ID3Text.terminator(encoding) }
        return ID3Frame(id: id, payload: payload)
    }
}

/// Les clés d'un champ libre portent la marque de leur format ; on la retire
/// quand le champ passe d'un format à l'autre.
enum ExtraKey {
    static func neutral(_ key: String) -> String {
        for prefix in ["TXXX:", "WXXX:", "COMM:", "USLT:"] where key.hasPrefix(prefix) {
            return String(key.dropFirst(prefix.count))
        }
        if key.hasPrefix("----:") { return String(key.split(separator: ":").last ?? "") }
        return key
    }
}
