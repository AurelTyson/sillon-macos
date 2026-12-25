import Foundation

/// Une étape de traitement par lot. Les étapes s'enchaînent, et une recette les garde pour plus tard.
public enum BatchOperation: Codable, Equatable, Sendable {
    /// `value` accepte les jetons `{artiste}`, `{titre}`…
    case set(field: TagField, value: String)
    case clear(fields: [TagField])
    /// `fields` vide : tous les champs texte.
    case replace(fields: [TagField], find: String, with: String, isRegex: Bool, matchesCase: Bool)
    case changeCase(fields: [TagField], LetterCase)
    case cleanup(CleanupOptions)
    case number(start: Int, digits: Int, setsTotal: Bool, restartsPerAlbum: Bool)
    case copy(from: TagField, to: TagField)
    case swap(TagField, TagField)
    case readFileName(pattern: String)
    case rename(pattern: String)
    case setArtwork(Artwork)
    case resizeArtwork(side: Int, quality: Double)
    case removeArtwork
}

/// Un morceau tel que le traitement par lot le voit et le transforme.
public struct BatchItem: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var tags: AudioTags
    public var url: URL

    public init(id: UUID, tags: AudioTags, url: URL) {
        self.id = id
        self.tags = tags
        self.url = url
    }

    public var fileName: String { url.deletingPathExtension().lastPathComponent }
}

/// Applique des étapes à des morceaux, sans toucher au disque : le même code sert à l'aperçu et au résultat.
public struct BatchEngine: Sendable {
    /// Redimensionne une image. Absent dans l'aperçu, où seules les dimensions comptent.
    public typealias Resizer = @Sendable (_ artwork: Artwork, _ url: URL, _ side: Int, _ quality: Double) -> Artwork?

    public var resizer: Resizer?

    public init(resizer: Resizer? = nil) { self.resizer = resizer }

    /// Champs qu'une opération « partout » peut modifier sans surprise.
    public static let textFields: [TagField] = [
        .title, .subtitle, .artist, .albumArtist, .album, .genre, .composer, .lyricist, .conductor, .remixer,
        .grouping, .comment, .publisher, .copyright, .discSubtitle, .work, .movementName,
    ]

    public func run(_ operations: [BatchOperation], on items: [BatchItem]) -> [BatchItem] {
        operations.reduce(items) { apply($1, to: $0) }
    }

    private func apply(_ operation: BatchOperation, to items: [BatchItem]) -> [BatchItem] {
        switch operation {
        case .number(let start, let digits, let setsTotal, let restarts):
            return number(items, start: start, digits: digits, setsTotal: setsTotal, restarts: restarts)
        case .replace(let fields, let find, let replacement, let isRegex, let matchesCase):
            guard let regex = Self.expression(find, isRegex: isRegex, matchesCase: matchesCase) else { return items }
            let template = isRegex ? replacement : NSRegularExpression.escapedTemplate(for: replacement)
            return edit(items, fields) { text in
                regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
            }
        case .changeCase(let fields, let letterCase):
            return edit(items, fields, letterCase.apply)
        case .rename(let pattern):
            let pattern = NamePattern(pattern)
            return Self.withoutCollisions(items.map { rename($0, pattern) })
        default:
            return items.map { item in
                var item = item
                apply(operation, to: &item)
                return item
            }
        }
    }

    private func apply(_ operation: BatchOperation, to item: inout BatchItem) {
        switch operation {
        case .set(let field, let value):
            item.tags[field] = NamePattern(value).text(for: item.tags, fileName: item.fileName)
        case .clear(let fields):
            for field in fields { item.tags[field] = "" }
        case .copy(let source, let destination):
            item.tags[destination] = item.tags[source]
        case .swap(let first, let second):
            let value = item.tags[first]
            item.tags[first] = item.tags[second]
            item.tags[second] = value
        case .cleanup(let options):
            clean(&item.tags, options)
        case .readFileName(let pattern):
            let path = item.url.deletingPathExtension().path(percentEncoded: false)
            for (field, value) in NamePattern(pattern).match(path) ?? [:] { item.tags[field] = value }
        case .setArtwork(let artwork):
            item.tags.artworks.removeAll { $0.kind == artwork.kind }
            item.tags.artworks.insert(artwork, at: 0)
        case .removeArtwork:
            item.tags.artworks = []
        case .resizeArtwork(let side, let quality):
            let url = item.url
            item.tags.artworks = item.tags.artworks.map { artwork in
                guard max(artwork.width, artwork.height) > side else { return artwork }
                if let resizer { return resizer(artwork, url, side, quality) ?? artwork }
                var preview = artwork
                let scale = Double(side) / Double(max(artwork.width, artwork.height))
                preview.width = Int((Double(artwork.width) * scale).rounded())
                preview.height = Int((Double(artwork.height) * scale).rounded())
                return preview
            }
        case .number, .replace, .changeCase, .rename:
            break
        }
    }

    /// `nil` si l'expression est vide ou mal formée.
    public static func expression(_ find: String, isRegex: Bool, matchesCase: Bool) -> NSRegularExpression? {
        guard !find.isEmpty else { return nil }
        let pattern = isRegex ? find : NSRegularExpression.escapedPattern(for: find)
        return try? NSRegularExpression(pattern: pattern, options: matchesCase ? [] : .caseInsensitive)
    }

    private func edit(_ items: [BatchItem], _ fields: [TagField], _ transform: (String) -> String) -> [BatchItem] {
        let fields = fields.isEmpty ? Self.textFields : fields
        return items.map { item in
            var item = item
            for field in fields where !item.tags[field].isEmpty { item.tags[field] = transform(item.tags[field]) }
            return item
        }
    }

    private func clean(_ tags: inout AudioTags, _ options: CleanupOptions) {
        if options.removesComments { tags[.comment] = "" }
        for field in Self.textFields + [.titleSort, .artistSort, .albumArtistSort, .albumSort, .composerSort] {
            var text = tags[field]
            guard !text.isEmpty else { continue }
            if options.repairsAccents { text = TextCleaner.repairAccents(text) }
            if options.replacesUnderscores { text = text.replacing("_", with: " ") }
            if options.trimsSpaces, !field.isMultiline { text = TextCleaner.collapseSpaces(text) }
            tags[field] = text
        }
        if options.movesFeaturing, let (artist, guest) = TextCleaner.splitFeaturing(tags[.artist]) {
            tags[.artist] = artist
            if !tags[.title].localizedCaseInsensitiveContains(guest) { tags[.title] += " (feat. \(guest))" }
        }
        if options.stripsLeadingZeros {
            for field in [TagField.trackNumber, .trackTotal, .discNumber, .discTotal] {
                if let number = Int(tags[field]) { tags[field] = number == 0 ? "" : String(number) }
            }
        }
        if options.removesLeftovers {
            // `iTunSMPB` n'y est pas : il sert à enchaîner les morceaux sans blanc.
            let noise = [
                "COMM:iTunNORM", "COMM:iTunPGAP", "COMM:iTunes_CDDB", "TXXX:iTun", "----:com.apple.iTunes:iTunNORM",
                "----:com.apple.iTunes:iTunes_CDDB", "TLEN", "TXXX:Software", "TXXX:comment",
            ]
            tags.extras.removeAll { extra in
                extra.value.trimmed.isEmpty || noise.contains { extra.key.lowercased().hasPrefix($0.lowercased()) }
            }
            tags.binaries.removeAll { ["PRIV", "MCDI", "NCON", "GEOB"].contains($0.key) }
        }
    }

    private func number(_ items: [BatchItem], start: Int, digits: Int, setsTotal: Bool, restarts: Bool) -> [BatchItem] {
        var next: [String: Int] = [:]
        func group(_ item: BatchItem) -> String {
            guard restarts else { return "" }
            // Un même album dans deux dossiers reste deux albums.
            return [item.tags[.album], item.tags[.discNumber], item.url.deletingLastPathComponent().path].joined(separator: "\u{1F}")
        }
        var result = items
        for index in result.indices {
            let key = group(result[index])
            let value = next[key] ?? start
            next[key] = value + 1
            let text = String(value)
            result[index].tags[.trackNumber] = String(repeating: "0", count: max(0, digits - text.count)) + text
        }
        if setsTotal {
            for index in result.indices {
                result[index].tags[.trackTotal] = String((next[group(result[index])] ?? start) - 1)
            }
        }
        return result
    }

    private func rename(_ item: BatchItem, _ pattern: NamePattern) -> BatchItem {
        let path = pattern.path(for: item.tags, fileName: item.fileName)
        guard !path.isEmpty else { return item }
        var item = item
        let fileExtension = item.url.pathExtension
        item.url = item.url.deletingLastPathComponent()
            .appending(path: path + (fileExtension.isEmpty ? "" : ".\(fileExtension)"), directoryHint: .notDirectory)
        return item
    }

    /// Deux morceaux qui prendraient le même nom : le second devient « Nom (2) ».
    private static func withoutCollisions(_ items: [BatchItem]) -> [BatchItem] {
        var taken: Set<String> = []
        return items.map { item in
            var item = item
            let folder = item.url.deletingLastPathComponent()
            let name = item.fileName, fileExtension = item.url.pathExtension
            var copy = 2
            while !taken.insert(item.url.path.lowercased()).inserted {
                item.url = folder.appending(path: "\(name) (\(copy)).\(fileExtension)", directoryHint: .notDirectory)
                copy += 1
            }
            return item
        }
    }
}
