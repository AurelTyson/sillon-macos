import Foundation

/// Un modèle comme `{piste} - {artiste} - {titre}`, qui sert dans les deux sens :
/// fabriquer un nom de fichier, ou retrouver les champs dans un nom existant.
public struct NamePattern: Equatable, Sendable {
    enum Part: Equatable, Sendable {
        case text(String)
        /// `width` : nombre de chiffres minimal, `{piste:3}`.
        case field(TagField, width: Int?)
        /// Année seule, extraite de la date.
        case year
        case fileName
        /// À la lecture d'un nom : un passage à ignorer.
        case skip
    }

    public static var yearToken: String { Wording.isFrench ? "annee" : "year" }
    public static var fileNameToken: String { Wording.isFrench ? "fichier" : "filename" }
    public static var skipToken: String { Wording.isFrench ? "ignorer" : "skip" }

    /// Le modèle proposé pour nommer un fichier, et pour lire son nom.
    public static var standard: String { "{\(TagField.trackNumber.token)} - {\(TagField.artist.token)} - {\(TagField.title.token)}" }

    let parts: [Part]
    /// Jetons inconnus, à signaler à l'écran.
    public let unknownTokens: [String]

    public init(_ text: String) {
        var parts: [Part] = []
        var unknown: [String] = []
        var literal = ""
        var rest = Substring(text)
        func flush() {
            if !literal.isEmpty { parts.append(.text(literal)) }
            literal = ""
        }
        while let open = rest.firstIndex(of: "{") {
            literal += rest[..<open]
            guard let close = rest[open...].firstIndex(of: "}") else {
                rest = rest[open...]
                break
            }
            let content = String(rest[rest.index(after: open)..<close])
            let pieces = content.split(separator: ":", maxSplits: 1).map { String($0).trimmed }
            let name = (pieces.first ?? "").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            rest = rest[rest.index(after: close)...]
            if let part = Self.part(name, width: pieces.count > 1 ? Int(pieces[1]) : nil) {
                flush()
                parts.append(part)
            } else {
                unknown.append(content)
                literal += "{\(content)}"
            }
        }
        literal += rest
        flush()
        self.parts = parts
        unknownTokens = unknown
    }

    private static func part(_ name: String, width: Int?) -> Part? {
        switch name {
        case "annee", "year": .year
        case "fichier", "filename": .fileName
        case "ignorer", "skip": .skip
        default: TagField.named(name).map { .field($0, width: width) }
        }
    }

    public var fields: [TagField] {
        parts.compactMap { if case .field(let field, _) = $0 { field } else { nil } }
    }

    // MARK: - Fabriquer

    /// Remplace les jetons par leurs valeurs, sans rien nettoyer.
    public func text(for tags: AudioTags, fileName: String) -> String {
        parts.map { value($0, tags, fileName) ?? "" }.joined()
    }

    /// Chemin relatif utilisable par le système de fichiers, sans extension.
    /// Les « / » du modèle créent des dossiers ; ceux des valeurs sont remplacés.
    /// Un champ vide emporte son séparateur : sans numéro, `{piste} - {titre}` donne « Titre ».
    public func path(for tags: AudioTags, fileName: String) -> String {
        rendered(for: tags, fileName: fileName).filter { !$0.isEmpty }.joined(separator: "/")
    }

    /// Un nom par dossier du modèle, puis celui du fichier ; vide quand aucun de ses champs n'est rempli.
    func rendered(for tags: AudioTags, fileName: String) -> [String] {
        components.map { parts in
            Self.component(Self.withoutGaps(parts.map { part in
                if case .text(let text) = part { return .literal(text) }
                return .value(Self.safe(value(part, tags, fileName) ?? "", padding: part))
            }))
        }
    }

    /// Le nom du fichier, et pas seulement un dossier, dépend de ce champ.
    func namesFile(with field: TagField) -> Bool {
        components.last?.contains { if case .field(field, _) = $0 { true } else { false } } ?? false
    }

    /// Le modèle découpé en dossiers, puis nom de fichier.
    private var components: [[Part]] {
        var result: [[Part]] = [[]]
        for part in parts {
            guard case .text(let text) = part else {
                result[result.count - 1].append(part)
                continue
            }
            for (index, piece) in text.split(separator: "/", omittingEmptySubsequences: false).enumerated() {
                if index > 0 { result.append([]) }
                if !piece.isEmpty { result[result.count - 1].append(.text(String(piece))) }
            }
        }
        return result
    }

    private enum Piece {
        case literal(String), value(String)

        var text: String {
            switch self {
            case .literal(let text), .value(let text): text
            }
        }
    }

    private static func withoutGaps(_ pieces: [Piece]) -> String {
        var pieces = pieces
        while let gap = pieces.firstIndex(where: { if case .value("") = $0 { true } else { false } }) {
            var before = "", after = ""
            if gap > 0, case .literal(let text) = pieces[gap - 1] { before = text }
            if gap + 1 < pieces.count, case .literal(let text) = pieces[gap + 1] { after = text }
            let isWrapped = [("(", ")"), ("[", "]")].contains { before.hasSuffix($0.0) && after.hasPrefix($0.1) }
            if isWrapped {
                // « Album (année) » : les parenthèses vides partent, la suite reste.
                pieces[gap - 1] = .literal(String(before.dropLast()).trimmed)
                pieces[gap + 1] = .literal(String(after.dropFirst()))
            } else if !after.isEmpty {
                pieces.remove(at: gap + 1)
            } else if !before.isEmpty {
                pieces[gap - 1] = .literal("")
            }
            pieces.remove(at: gap)
        }
        return pieces.map(\.text).joined()
    }

    private func value(_ part: Part, _ tags: AudioTags, _ fileName: String) -> String? {
        switch part {
        case .text(let text): return text
        case .skip: return ""
        case .fileName: return fileName
        case .year: return tags.year.map(String.init)
        case .field(let field, let width):
            // Un album sans artiste propre se range sous l'artiste du morceau.
            let text = field == .albumArtist && tags[field].isEmpty ? tags[.artist] : tags[field]
            guard let width, let number = Int(text) else { return text }
            let digits = String(number)
            return String(repeating: "0", count: max(0, width - digits.count)) + digits
        }
    }

    private static func safe(_ value: String, padding part: Part) -> String {
        var value = value.replacing("/", with: "-").replacing(":", with: "-").replacing("\\", with: "-")
        if case .field(let field, nil) = part, field == .trackNumber, let number = Int(value) {
            // Sans largeur imposée, « 1 » devient « 01 » pour que les fichiers se trient bien.
            value = number < 10 ? "0\(number)" : String(number)
        }
        return value
    }

    /// Nettoie un nom de fichier ou de dossier.
    public static func component(_ name: String) -> String {
        var name = name.composed.components(separatedBy: .controlCharacters).joined()
        name = name.replacing("/", with: "-").replacing(":", with: "-").trimmed
        while name.hasPrefix(".") { name.removeFirst() }
        // 255 octets au plus, en laissant la place de l'extension et d'un numéro.
        while name.utf8.count > 235 { name.removeLast() }
        return name.trimmed
    }

    // MARK: - Reconnaître

    /// Retrouve les champs dans un chemin sans extension. Le modèle s'aligne sur la fin du chemin :
    /// `{artiste}/{titre}` lit aussi le nom du dossier.
    public func match(_ path: String) -> [TagField: String]? {
        let depth = parts.reduce(0) { count, part in
            if case .text(let text) = part { count + text.count { $0 == "/" } } else { count }
        }
        let subject = path.composed.split(separator: "/").suffix(depth + 1).joined(separator: "/")

        var expression = "^"
        var groups: [Part] = []
        for (index, part) in parts.enumerated() {
            if case .text(let text) = part {
                // Les espaces du modèle acceptent aussi « _ » et les espaces multiples.
                expression += text.split(separator: " ", omittingEmptySubsequences: false)
                    .map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: "[ _]+")
                continue
            }
            groups.append(part)
            let isLast = index == parts.count - 1
            switch part {
            case .year: expression += "(\\d{4})"
            case .field(let field, _) where field.isNumeric: expression += "(\\d+)"
            default: expression += isLast ? "([^/]+)" : "([^/]+?)"
            }
        }
        expression += "$"

        guard let regex = try? NSRegularExpression(pattern: expression, options: .caseInsensitive),
              let match = regex.firstMatch(in: subject, range: NSRange(subject.startIndex..., in: subject)) else { return nil }
        var values: [TagField: String] = [:]
        for (index, part) in groups.enumerated() {
            guard let range = Range(match.range(at: index + 1), in: subject) else { continue }
            let text = String(subject[range]).trimmed
            switch part {
            case .field(let field, _): values[field] = field.isNumeric ? String(Int(text) ?? 0) : text
            case .year: values[.date] = text
            default: break
            }
        }
        return values
    }
}
