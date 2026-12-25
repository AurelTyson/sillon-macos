import Foundation

/// Les chapitres du guide, dans l'ordre des titres « ## » de `Guide.md` et de sa traduction `Guide.en.md`.
nonisolated enum GuideTopic: CaseIterable, Identifiable, Sendable {
    case start, browsing, editing, saving, batch, online, patterns, playlists, export, organize, device, assistant, settings, trouble, shortcuts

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
}

/// Le guide, lu dans `Guide.md`, ou `Guide.en.md` en anglais. Il comprend la partie de Markdown dont le fichier se sert :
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
        let title: String
        var blocks: [Block] = []

        var id: GuideTopic { topic }

        /// L'ancre du chapitre, telle que GitHub la fabrique : les mêmes liens marchent dans l'app et sur le site.
        var anchor: String { title.lowercased().replacing(" ", with: "-") }

        /// Tout le texte du chapitre, pour la recherche.
        var text: String {
            ([AttributedString(title)] + blocks.flatMap { block in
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

    static let shared = Guide(file: String(localized: "Guide", comment: "Fichier du guide, sans extension : « Guide.en » en anglais"))

    private(set) var chapters: [Chapter] = []

    init(file: String) {
        let url = Bundle.main.url(forResource: file, withExtension: "md")
        self.init(markdown: url.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "")
    }

    init(markdown: String) {
        var topics = GuideTopic.allCases[...]
        for paragraph in markdown.components(separatedBy: "\n\n") {
            let lines = paragraph.split(separator: "\n").map(String.init)
            guard let first = lines.first else { continue }
            if first.hasPrefix("## ") {
                guard let topic = topics.popFirst() else { return }
                chapters.append(Chapter(topic: topic, title: String(first.dropFirst(3))))
            } else if !chapters.isEmpty {
                chapters[chapters.count - 1].blocks.append(Self.block(lines))
            }
        }
    }

    func title(of topic: GuideTopic) -> String { chapters.first { $0.topic == topic }?.title ?? "" }

    /// Le chapitre où mène un lien du guide, ou `nil` si le lien va ailleurs.
    func topic(for link: URL) -> GuideTopic? {
        guard link.scheme == nil, let anchor = link.fragment(percentEncoded: false) else { return nil }
        return chapters.first { $0.anchor == anchor }?.topic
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
