import Foundation

/// Les chapitres du guide, dans l'ordre. Leur nom est celui du titre « ## » dans `Guide.md`.
nonisolated enum GuideTopic: String, CaseIterable, Identifiable, Sendable {
    case start = "Premiers pas"
    case browsing = "Parcourir la bibliothèque"
    case editing = "Modifier les tags"
    case saving = "Enregistrer et annuler"
    case batch = "Traiter par lot"
    case online = "Compléter depuis Internet"
    case patterns = "Modèles de noms"
    case playlists = "Playlists"
    case export = "Exporter en M3U"
    case organize = "Ranger les dossiers"
    case device = "Copier sur un baladeur"
    case assistant = "Avec un assistant IA"
    case settings = "Réglages et mises à jour"
    case trouble = "En cas de souci"
    case shortcuts = "Raccourcis"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .start: "flag"
        case .browsing: "music.note.house"
        case .editing: "tag"
        case .saving: "square.and.arrow.down"
        case .batch: "wand.and.stars"
        case .online: "sparkle.magnifyingglass"
        case .patterns: "curlybraces"
        case .playlists: "music.note.list"
        case .export: "square.and.arrow.up"
        case .organize: "folder"
        case .device: "sdcard"
        case .assistant: "sparkles"
        case .settings: "gearshape"
        case .trouble: "lifepreserver"
        case .shortcuts: "command"
        }
    }

    /// L'ancre du chapitre, telle que GitHub la fabrique : les mêmes liens marchent dans l'app et sur le site.
    var anchor: String { rawValue.lowercased().replacing(" ", with: "-") }

    init?(link: URL) {
        guard link.scheme == nil, let anchor = link.fragment(percentEncoded: false),
              let topic = Self.allCases.first(where: { $0.anchor == anchor }) else { return nil }
        self = topic
    }
}

/// Le guide, lu dans `Guide.md`. Il comprend la partie de Markdown dont le fichier se sert :
/// titres, paragraphes, listes, tableaux et blocs de code sans ligne vide, avec le gras, le code et les liens.
nonisolated struct Guide: Sendable {
    enum Block: Equatable, Sendable {
        case heading(AttributedString)
        case paragraph(AttributedString)
        case bullets([AttributedString])
        case steps([AttributedString])
        case code(String)
        /// La première ligne porte les titres des colonnes.
        case table([[AttributedString]])
    }

    struct Chapter: Identifiable, Sendable {
        let topic: GuideTopic
        var blocks: [Block] = []

        var id: GuideTopic { topic }

        /// Tout le texte du chapitre, pour la recherche.
        var text: String {
            ([AttributedString(topic.rawValue)] + blocks.flatMap { block in
                switch block {
                case .heading(let text), .paragraph(let text): [text]
                case .bullets(let items), .steps(let items): items
                case .code(let text): [AttributedString(text)]
                case .table(let rows): rows.flatMap(\.self)
                }
            })
            .map { String($0.characters) }.joined(separator: "\n")
        }
    }

    static let shared = Guide(markdown: Bundle.main.url(forResource: "Guide", withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "")

    private(set) var chapters: [Chapter] = []

    init(markdown: String) {
        var isInChapter = false
        for paragraph in markdown.components(separatedBy: "\n\n") {
            let lines = paragraph.split(separator: "\n").map(String.init)
            guard let first = lines.first else { continue }
            if first.hasPrefix("## ") {
                let topic = GuideTopic(rawValue: String(first.dropFirst(3)))
                isInChapter = topic != nil
                if let topic { chapters.append(Chapter(topic: topic)) }
            } else if isInChapter {
                chapters[chapters.count - 1].blocks.append(Self.block(lines))
            }
        }
    }

    /// Les chapitres qui contiennent tous les mots cherchés, sans tenir compte des accents ni des majuscules.
    func chapters(matching search: String) -> [Chapter] {
        // Le clavier donne une apostrophe droite, le guide en écrit des courbes.
        let words = search.replacing("'", with: "’").split(separator: " ")
        guard !words.isEmpty else { return chapters }
        return chapters.filter { chapter in
            let text = chapter.text
            return words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }

    private static func block(_ lines: [String]) -> Block {
        let first = lines[0]
        if first.hasPrefix("### ") { return .heading(inline(String(first.dropFirst(4)))) }
        if first.hasPrefix("```") { return .code(lines.dropFirst().dropLast().joined(separator: "\n")) }
        if first.hasPrefix("- ") { return .bullets(lines.map { inline(String($0.dropFirst(2))) }) }
        if first.hasPrefix("1. ") { return .steps(lines.map { inline($0.replacing(#/^\d+\. /#, with: "")) }) }
        if first.hasPrefix("|") {
            return .table(lines.filter { !$0.hasPrefix("| ---") }.map { line in
                line.split(separator: "|").map { inline($0.trimmingCharacters(in: .whitespaces)) }
            })
        }
        return .paragraph(inline(lines.joined(separator: " ")))
    }

    private static func inline(_ markdown: String) -> AttributedString {
        (try? AttributedString(markdown: markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(markdown)
    }
}
