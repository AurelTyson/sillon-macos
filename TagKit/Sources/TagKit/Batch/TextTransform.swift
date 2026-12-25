import Foundation

public enum LetterCase: String, Codable, CaseIterable, Sendable {
    case title, sentence, upper, lower

    public var label: String {
        switch self {
        case .title: String(localized: "Majuscule À Chaque Mot")
        case .sentence: String(localized: "Majuscule au début")
        case .upper: String(localized: "TOUT EN MAJUSCULES")
        case .lower: String(localized: "tout en minuscules")
        }
    }

    public func apply(_ text: String) -> String {
        switch self {
        case .upper: return text.uppercased()
        case .lower: return text.lowercased()
        case .sentence:
            let lower = text.lowercased()
            guard let first = lower.firstIndex(where: \.isLetter) else { return lower }
            return lower[..<first] + lower[first].uppercased() + lower[lower.index(after: first)...]
        case .title:
            var result = ""
            var startsWord = true
            for (index, character) in zip(text.indices, text) {
                if character.isLetter {
                    result += startsWord ? character.uppercased() : character.lowercased()
                    startsWord = false
                } else {
                    result.append(character)
                    // « l’été » prend deux capitales, « don't » une seule.
                    let isApostrophe = character == "'" || character == "’"
                    startsWord = isApostrophe ? Self.isElision(text, before: index) : !character.isNumber
                }
            }
            return result
        }
    }

    private static func isElision(_ text: String, before index: String.Index) -> Bool {
        let word = text[..<index].reversed().prefix { $0.isLetter }
        return word.count == 1 || String(word.reversed()).lowercased() == "qu"
    }
}

public struct CleanupOptions: Codable, Equatable, Sendable {
    /// Espaces en trop au début, à la fin et au milieu.
    public var trimsSpaces = true
    public var replacesUnderscores = false
    /// « Ã© » redevient « é » : de l'UTF-8 lu comme du Latin-1.
    public var repairsAccents = true
    /// « feat. X » passe de l'artiste au titre.
    public var movesFeaturing = false
    /// « 03 » devient « 3 ».
    public var stripsLeadingZeros = false
    public var removesComments = false
    /// Champs vides, réglages iTunes, données privées : ce que les logiciels laissent derrière eux.
    public var removesLeftovers = false

    public init() {}
}

enum TextCleaner {
    static func collapseSpaces(_ text: String) -> String {
        text.replacing(/[ \t\u{00A0}]{2,}/, with: " ").trimmed
    }

    static func repairAccents(_ text: String) -> String {
        guard text.contains(where: { "ÃÂâÅ".contains($0) }) else { return text }
        for encoding in [String.Encoding.windowsCP1252, .isoLatin1] {
            guard let data = text.data(using: encoding), let repaired = String(data: data, encoding: .utf8) else { continue }
            return repaired
        }
        return text
    }

    /// Sépare « Artiste feat. Invité » en (« Artiste », « Invité »).
    static func splitFeaturing(_ artist: String) -> (artist: String, guest: String)? {
        guard let match = artist.firstMatch(of: /(?i)^(.+?)\s*[\(\[]?\s*\b(?:feat|ft|featuring)\b\.?\s+(.+?)[\)\]]?$/) else { return nil }
        return (String(match.output.1).trimmed, String(match.output.2).trimmed)
    }
}
