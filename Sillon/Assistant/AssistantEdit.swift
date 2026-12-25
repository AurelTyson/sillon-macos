import Foundation
import TagKit

/// Ce qu'une demande change, ou changerait. L'assistant y lit aussi les anciennes valeurs, pour pouvoir revenir en arrière.
nonisolated struct AssistantEdit: Encodable, Sendable {
    struct Value: Encodable, Equatable, Sendable {
        var before: String
        var after: String
    }

    struct Change: Encodable, Sendable {
        let path: String
        let fields: [String: Value]
        /// Champs propres au format et données privées retirés par un nettoyage. Eux ne se remettent pas d'ici.
        let removed: [String]?

        init(path: String, before: AudioTags, after: AudioTags) {
            self.path = path
            fields = Dictionary(uniqueKeysWithValues: TagField.allCases.filter { before[$0] != after[$0] }.map {
                ($0.rawValue, Value(before: before[$0], after: after[$0]))
            })
            let kept = Set(after.extras.map(\.key) + after.binaries.map(\.key))
            let lost = Set(before.extras.map(\.key) + before.binaries.map(\.key)).subtracting(kept).sorted()
            removed = lost.isEmpty ? nil : lost
        }
    }

    struct Failure: Encodable, Sendable {
        let path: String
        let reason: String
    }

    /// `false` : un simple aperçu, rien n'est écrit.
    let applied: Bool
    var changes: [Change] = []
    var unchanged = 0
    var failures: [Failure] = []

    init(applied: Bool) { self.applied = applied }
}

// MARK: - Demandes

/// Les valeurs à écrire dans des morceaux.
nonisolated struct TagRequest: Decodable, Sendable {
    struct Change: Decodable, Sendable {
        let paths: [String]
        let fields: [String: FieldValue]
    }

    let changes: [Change]
    let apply: Bool?

    var paths: [String] { changes.flatMap(\.paths) }

    /// Vérifie tout avant de rendre quoi que ce soit : une faute de frappe n'écrit pas la moitié des morceaux.
    func edits() throws -> [(paths: Set<String>, values: [TagField: String])] {
        try changes.map { change in
            var values: [TagField: String] = [:]
            for (name, value) in change.fields {
                let field = try TagField(assistantName: name)
                values[field] = try field.checked(value.text)
            }
            return (Set(change.paths.map { URL(filePath: $0).standardizedFileURL.path }), values)
        }
    }

    func apply(to tracks: [Track]) throws -> [AudioTags] {
        let edits = try edits()
        return tracks.map { track in
            var tags = track.saved.tags
            for edit in edits where edit.paths.contains(track.saved.url.path) {
                for (field, value) in edit.values { tags[field] = value }
            }
            return tags
        }
    }
}

/// Un texte, un nombre ou un vrai/faux. `null` et le texte vide effacent le champ.
nonisolated struct FieldValue: Decodable, Sendable {
    let text: String

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            text = ""
        } else if let flag = try? container.decode(Bool.self) {
            text = flag ? "1" : ""
        } else if let number = try? container.decode(Int.self) {
            text = String(number)
        } else {
            text = try container.decode(String.self)
        }
    }
}

nonisolated extension TagField {
    init(assistantName name: String) throws {
        guard let field = TagField(rawValue: name) else {
            throw AssistantError(String(localized: "Champ inconnu : « \(name) ». Champs possibles : \(TagField.allCases.map(\.rawValue).joined(separator: ", "))."))
        }
        self = field
    }

    func checked(_ value: String) throws -> String {
        guard isNumeric, !value.isEmpty else { return value }
        guard let number = Int(value), number >= 0, self != .rating || number <= 5 else {
            throw AssistantError(
                self == .rating
                    ? String(localized: "« \(value) » ne va pas dans \(rawValue) : il faut un nombre entier de 0 à 5.")
                    : String(localized: "« \(value) » ne va pas dans \(rawValue) : il faut un nombre entier.")
            )
        }
        return self == .rating && number == 0 ? "" : value
    }
}

/// Des étapes de traitement par lot, les mêmes que dans l'app.
nonisolated struct BatchRequest: Decodable, Sendable {
    enum Action: String, Decodable, CaseIterable, Sendable {
        case set, clear, replace, changeCase, cleanUp, number, copy, swap, readFileName
    }

    enum Cleaning: String, Decodable, CaseIterable, Sendable {
        case spaces, accents, underscores, featuring, leadingZeros, comments, leftovers
    }

    struct Step: Decodable, Sendable {
        let action: Action
        let field: String?
        let to: String?
        let fields: [String]?
        let value: String?
        let find: String?
        let with: String?
        let regex: Bool?
        let matchCase: Bool?
        let letterCase: LetterCase?
        let cleaning: [Cleaning]?
        let start: Int?
        let digits: Int?
        let setTotal: Bool?
        let restartPerAlbum: Bool?
        let pattern: String?

        func operation() throws -> BatchOperation {
            func need<Value>(_ value: Value?, _ name: String) throws -> Value {
                guard let value else { throw AssistantError(String(localized: "L'étape \(action.rawValue) a besoin de « \(name) ».")) }
                return value
            }
            let fields = try (fields ?? []).map(TagField.init(assistantName:))
            switch action {
            case .set:
                return .set(field: try TagField(assistantName: need(field, "field")), value: try need(value, "value"))
            case .clear:
                guard !fields.isEmpty else { throw AssistantError(String(localized: "L'étape clear a besoin de « fields ».")) }
                return .clear(fields: fields)
            case .replace:
                let find = try need(find, "find")
                guard BatchEngine.expression(find, isRegex: regex ?? false, matchesCase: matchCase ?? false) != nil else {
                    throw AssistantError(String(localized: "« \(find) » n'est pas une recherche valable."))
                }
                return .replace(fields: fields, find: find, with: with ?? "", isRegex: regex ?? false, matchesCase: matchCase ?? false)
            case .changeCase:
                return .changeCase(fields: fields, try need(letterCase, "letterCase"))
            case .cleanUp:
                return .cleanup(options)
            case .number:
                return .number(
                    start: max(0, start ?? 1), digits: min(4, max(1, digits ?? 1)), setsTotal: setTotal ?? false, restartsPerAlbum: restartPerAlbum ?? true
                )
            case .copy:
                return .copy(from: try TagField(assistantName: need(field, "field")), to: try TagField(assistantName: need(to, "to")))
            case .swap:
                return .swap(try TagField(assistantName: need(field, "field")), try TagField(assistantName: need(to, "to")))
            case .readFileName:
                return .readFileName(pattern: try need(pattern, "pattern"))
            }
        }

        /// Sans précision, le nettoyage de l'app : espaces et accents.
        private var options: CleanupOptions {
            guard let cleaning else { return CleanupOptions() }
            var options = CleanupOptions()
            options.trimsSpaces = cleaning.contains(.spaces)
            options.repairsAccents = cleaning.contains(.accents)
            options.replacesUnderscores = cleaning.contains(.underscores)
            options.movesFeaturing = cleaning.contains(.featuring)
            options.stripsLeadingZeros = cleaning.contains(.leadingZeros)
            options.removesComments = cleaning.contains(.comments)
            options.removesLeftovers = cleaning.contains(.leftovers)
            return options
        }
    }

    let paths: [String]
    let steps: [Step]
    let apply: Bool?

    func apply(to tracks: [Track]) throws -> [AudioTags] {
        guard !steps.isEmpty else { throw AssistantError(String(localized: "Il faut au moins une étape.")) }
        let items = tracks.map { BatchItem(id: $0.id, tags: $0.saved.tags, url: $0.saved.url) }
        return BatchEngine().run(try steps.map { try $0.operation() }, on: items).map(\.tags)
    }
}
