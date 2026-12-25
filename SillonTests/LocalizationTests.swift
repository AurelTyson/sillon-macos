import Foundation
@testable import TagKit
import Testing
@testable import Sillon

/// Le français est la langue du code ; l'anglais vient du catalogue.
@Suite("Traduction")
struct LocalizationTests {
    private struct Catalog: Decodable {
        struct Entry: Decodable {
            let shouldTranslate: Bool?
            let extractionState: String?
            let localizations: [String: Localization]?
        }

        struct Localization: Decodable {
            struct Unit: Decodable { let state: String }
            let stringUnit: Unit?
        }

        let strings: [String: Entry]

        init(_ name: String) throws {
            let sources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            let file = sources.appending(path: "Sillon/Resources/\(name).xcstrings")
            self = try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
        }
    }

    private func english() throws -> Bundle {
        try #require(Bundle.main.path(forResource: "en", ofType: "lproj").flatMap(Bundle.init(path:)))
    }

    @Test("Chaque texte a sa traduction, et aucun n'a disparu du code", arguments: ["Localizable", "InfoPlist"])
    func everythingIsTranslated(catalog: String) throws {
        let entries = try Catalog(catalog).strings.filter { $0.value.shouldTranslate != false }
        #expect(!entries.isEmpty)
        for (key, entry) in entries {
            #expect(entry.extractionState != "stale", "« \(key) » ne sert plus")
            let translation = entry.localizations?["en"]
            #expect(translation != nil && [nil, "translated"].contains(translation?.stringUnit?.state), "« \(key) » n'est pas traduit")
        }
    }

    @Test("Un compteur s'accorde, dans les deux langues")
    func plurals() throws {
        #expect([0, 1, 2].map(Formats.tracks) == ["0 morceau", "1 morceau", "2 morceaux"])
        func english(_ count: Int) throws -> String { String(localized: "\(count) morceaux", bundle: try self.english(), locale: Locale(identifier: "en_US")) }
        #expect(try [0, 1, 2, 1234].map(english) == ["0 tracks", "1 track", "2 tracks", "1,234 tracks"])
        let changes = String(localized: "\(1) sur \("9 tracks") changent", bundle: try self.english(), locale: Locale(identifier: "en_US"))
        #expect(changes == "1 of 9 tracks changes")
    }

    @Test("Un jeton désigne le même champ dans les deux langues, et jamais deux champs")
    func tokens() {
        for field in TagField.allCases {
            #expect(TagField.named(field.frenchToken) == field)
            #expect(TagField.named(field.englishToken) == field)
        }
        #expect(Set(TagField.allCases.map(\.frenchToken)).count == TagField.allCases.count)
        #expect(Set(TagField.allCases.map(\.englishToken)).count == TagField.allCases.count)
        #expect(NamePattern("{annee} {fichier} {ignorer}") == NamePattern("{year} {filename} {skip}"))
    }

    @Test("Les modèles proposés en anglais sont les mêmes qu'en français")
    func presets() throws {
        let bundle = try english()
        for preset in FileLayout.presets {
            let translation = bundle.localizedString(forKey: preset.pattern, value: nil, table: nil)
            #expect(translation != preset.pattern)
            #expect(NamePattern(translation) == NamePattern(preset.pattern))
            #expect(bundle.localizedString(forKey: preset.label, value: nil, table: nil) != preset.label)
        }
    }

    @Test("Les noms de champs anglais sont tous différents")
    func labels() throws {
        let bundle = try english()
        let labels = TagField.allCases.map { bundle.localizedString(forKey: $0.label, value: nil, table: nil) }
        #expect(Set(labels).count == labels.count)
    }
}
