import Foundation

/// Tout ce qu'on peut lire et modifier dans un fichier audio.
public struct AudioTags: Equatable, Codable, Sendable {
    /// Séparateur affiché entre les valeurs d'un champ qui en accepte plusieurs.
    public static let separator = "; "

    public private(set) var values: [TagField: [String]]
    public var artworks: [Artwork]
    /// Champs texte propres au format, modifiables par leur clé d'origine.
    public var extras: [ExtraField]
    /// Données non textuelles : on peut les garder ou les supprimer.
    public var binaries: [BinaryItem]

    public init(
        values: [TagField: [String]] = [:],
        artworks: [Artwork] = [],
        extras: [ExtraField] = [],
        binaries: [BinaryItem] = []
    ) {
        self.values = values.filter { !$0.value.isEmpty }
        self.artworks = artworks
        self.extras = extras
        self.binaries = binaries
    }

    public subscript(field: TagField) -> String {
        get { values[field]?.joined(separator: Self.separator) ?? "" }
        set {
            guard newValue != self[field] else { return }
            if newValue.isEmpty {
                values[field] = nil
            } else if field.isMultiValued {
                let parts = newValue.split(separator: ";").map { String($0).trimmed }.filter { !$0.isEmpty }
                values[field] = parts.isEmpty ? nil : parts
            } else {
                values[field] = [newValue]
            }
        }
    }

    public func list(_ field: TagField) -> [String] { values[field] ?? [] }

    mutating func setList(_ list: [String], for field: TagField) {
        let kept = list.filter { !$0.isEmpty }
        values[field] = kept.isEmpty ? nil : kept
    }

    public var isEmpty: Bool {
        values.isEmpty && artworks.isEmpty && extras.isEmpty && binaries.isEmpty
    }

    /// Pochette de face, ou à défaut la première image.
    public var cover: Artwork? {
        artworks.first { $0.kind == .frontCover } ?? artworks.first
    }

    public var year: Int? {
        guard let digits = self[.date].firstMatch(of: /\d{4}/) else { return nil }
        return Int(digits.output)
    }

    /// Note de 0 à 5 étoiles.
    public var stars: Int {
        get { min(5, max(0, Int(self[.rating]) ?? 0)) }
        set { self[.rating] = newValue <= 0 ? "" : String(min(5, newValue)) }
    }

    public var isCompilation: Bool {
        get { self[.compilation] == "1" }
        set { self[.compilation] = newValue ? "1" : "" }
    }
}

public struct ExtraField: Identifiable, Equatable, Codable, Sendable {
    public var id: UUID
    public var key: String
    public var value: String

    public init(id: UUID = UUID(), key: String, value: String) {
        self.id = id
        self.key = key
        self.value = value
    }

    // L'identifiant ne sert qu'à l'affichage : deux champs identiques sont égaux.
    public static func == (left: Self, right: Self) -> Bool {
        left.key == right.key && left.value == right.value
    }

    private enum CodingKeys: String, CodingKey { case key, value }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            key: try container.decode(String.self, forKey: .key),
            value: try container.decode(String.self, forKey: .value)
        )
    }
}

public struct BinaryItem: Identifiable, Hashable, Codable, Sendable {
    public var key: String
    public var detail: String
    public var byteCount: Int
    public var hash: String

    public var id: String { key + hash }

    init(key: String, detail: String = "", payload: Bytes) {
        self.key = key
        self.detail = detail
        byteCount = payload.count
        hash = payload.contentHash
    }
}
