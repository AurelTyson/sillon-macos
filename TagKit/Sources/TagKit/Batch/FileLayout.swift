import Foundation

/// Où va un morceau dans une arborescence rangée d'après ses tags, comme `Artiste/Album/01 - Titre.mp3`.
public struct FileLayout: Equatable, Sendable {
    public struct Preset: Identifiable, Sendable {
        public let label: String
        public let pattern: String
        public var id: String { pattern }
    }

    public static let presets = [
        Preset(label: "Artiste / Album / 01 - Titre", pattern: "{artistealbum}/{album}/{piste:2} - {titre}"),
        Preset(label: "Artiste / Année - Album / 01 - Titre", pattern: "{artistealbum}/{annee} - {album}/{piste:2} - {titre}"),
        Preset(label: "Artiste / Album / 1-01 - Titre", pattern: "{artistealbum}/{album}/{disque}-{piste:2} - {titre}"),
        Preset(label: "Genre / Artiste / Album / 01 - Titre", pattern: "{genre}/{artistealbum}/{album}/{piste:2} - {titre}"),
        Preset(label: "Artiste / Titre", pattern: "{artiste}/{titre}"),
        Preset(label: "Tout au même endroit : Artiste - Titre", pattern: "{artiste} - {titre}"),
    ]

    public var pattern: NamePattern
    /// Noms acceptés par les cartes et clés formatées en FAT ou exFAT.
    public var isPortable: Bool

    public init(pattern: NamePattern, isPortable: Bool = false) {
        self.pattern = pattern
        self.isPortable = isPortable
    }

    /// Un champ du modèle manque, et un nom de repli prendrait sa place.
    public func isIncomplete(_ tags: AudioTags) -> Bool {
        pattern.fields.contains { field in
            switch field {
            case .albumArtist: tags[.albumArtist].isEmpty && tags[.artist].isEmpty && !tags.isCompilation
            case .artist, .album, .title, .genre: tags[field].isEmpty
            default: false
            }
        }
    }

    /// Chemin relatif avec extension, ou `nil` si le modèle ne donne aucun nom.
    public func path(for tags: AudioTags, file: URL) -> String? {
        let name = file.deletingPathExtension().lastPathComponent
        var filled = tags
        if tags[.albumArtist].isEmpty {
            // Le premier artiste, pour que « Nina; Paul » reste avec les autres albums de Nina.
            filled[.albumArtist] = tags.isCompilation ? "Compilations" : tags.list(.artist).first ?? "Artiste inconnu"
        }
        for (field, fallback) in [(TagField.artist, "Artiste inconnu"), (.album, "Album inconnu"), (.genre, "Genre inconnu")]
        where tags[field].isEmpty { filled[field] = fallback }

        var components = pattern.rendered(for: filled, fileName: name)
        // Sans titre, le fichier garde son nom : c'est tout ce qu'on sait de lui.
        if tags[.title].isEmpty, pattern.namesFile(with: .title) { components[components.count - 1] = NamePattern.component(name) }
        guard components.last?.isEmpty == false else { return nil }
        components.removeAll(where: \.isEmpty)
        if isPortable { components = components.map(Self.portable) }
        let fileExtension = file.pathExtension
        return components.joined(separator: "/") + (fileExtension.isEmpty ? "" : ".\(fileExtension)")
    }

    /// Remplace ce que FAT et Windows refusent dans un nom.
    public static func portable(_ component: String) -> String {
        var name = component.replacing("\"", with: "'").replacing("?", with: "")
        for character in ["<", ">", "|", "*", "\\", ":"] { name = name.replacing(character, with: "-") }
        while name.hasSuffix(".") || name.hasSuffix(" ") { name.removeLast() }
        return name.trimmed.isEmpty ? "_" : name.trimmed
    }

    /// « Nom.mp3 », « Nom (2).mp3 », « Nom (3).mp3 »…
    public static func variants(of path: String) -> some Sequence<String> {
        let url = URL(filePath: "/\(path)", directoryHint: .notDirectory)
        let fileExtension = url.pathExtension.isEmpty ? "" : ".\(url.pathExtension)"
        let stem = String(path.dropLast(fileExtension.count))
        return (1...).lazy.map { $0 == 1 ? path : "\(stem) (\($0))\(fileExtension)" }
    }

    /// Clé qui reconnaît deux chemins identiques sur un disque qui ignore la casse.
    public static func key(_ path: String) -> String { path.composed.lowercased() }
}
