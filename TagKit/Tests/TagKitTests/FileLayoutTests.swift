import Foundation
import Testing
@testable import TagKit

@Suite("Rangement en dossiers")
struct FileLayoutTests {
    private func tags(_ values: [TagField: String]) -> AudioTags {
        var tags = AudioTags()
        for (field, value) in values { tags[field] = value }
        return tags
    }

    private func path(_ pattern: String, _ values: [TagField: String], file: String = "/M/x.mp3", portable: Bool = false) -> String? {
        FileLayout(pattern: NamePattern(pattern), isPortable: portable).path(for: tags(values), file: URL(filePath: file))
    }

    private let standard = FileLayout.presets[0].pattern

    @Test("Chaque modèle proposé est compris et range un morceau complet")
    func presets() {
        let full: [TagField: String] = [
            .title: "Écume", .artist: "Nina; Paul", .albumArtist: "Nina", .album: "Marée", .genre: "Pop",
            .date: "2021-05", .trackNumber: "3", .discNumber: "1",
        ]
        #expect(FileLayout.presets.allSatisfy { NamePattern($0.pattern).unknownTokens.isEmpty })
        #expect(FileLayout.presets.map { path($0.pattern, full) } == [
            "Nina/Marée/03 - Écume.mp3", "Nina/2021 - Marée/03 - Écume.mp3", "Nina/Marée/1-03 - Écume.mp3",
            "Pop/Nina/Marée/03 - Écume.mp3", "Nina; Paul/Écume.mp3", "Nina; Paul - Écume.mp3",
        ])
    }

    @Test("Ce qui manque a un nom de repli, sans séparateur orphelin")
    func fallbacks() {
        #expect(path(standard, [.title: "Écume", .artist: "Nina; Paul", .album: "Marée"]) == "Nina/Marée/Écume.mp3")
        #expect(path(standard, [.title: "Écume", .album: "Marée", .compilation: "1", .artist: "Nina"]) == "Compilations/Marée/Écume.mp3")
        #expect(path(standard, [.title: "Écume"]) == "Artiste inconnu/Album inconnu/Écume.mp3")
        #expect(path(FileLayout.presets[1].pattern, [.title: "A", .artist: "B", .album: "C"]) == "B/C/A.mp3")
        #expect(path("{album} ({annee}) - {titre}", [.title: "A", .album: "C"]) == "C - A.mp3")
        #expect(path("{annee}", [:]) == nil)
    }

    @Test("Sans titre, le fichier garde son nom, même rangé deux fois")
    func untitled() throws {
        let values: [TagField: String] = [.artist: "Nina", .trackNumber: "3"]
        let first = try #require(path(standard, values, file: "/M/prise 2.mp3"))
        #expect(first == "Nina/Album inconnu/prise 2.mp3")
        #expect(path(standard, values, file: "/M/\(first)") == first)
    }

    @Test("Incomplet : seulement si le modèle a besoin du champ absent")
    func incomplete() {
        let layout = FileLayout(pattern: NamePattern(standard))
        #expect(!layout.isIncomplete(tags([.title: "A", .artist: "B", .album: "C"])))
        #expect(layout.isIncomplete(tags([.title: "A", .artist: "B"])))
        #expect(!FileLayout(pattern: NamePattern("{artiste}/{titre}")).isIncomplete(tags([.title: "A", .artist: "B"])))
    }

    @Test("Noms acceptés par une carte en FAT", arguments: [
        ("Qui ?", "Qui"), ("AC/DC: live", "AC-DC- live"), ("Fin...", "Fin"), ("\"Moi\" <3 | *", "'Moi' -3 - -"), ("???", "_"),
    ])
    func portable(title: String, expected: String) {
        #expect(path("{artiste}/{titre}", [.title: title, .artist: "R.E.M."], portable: true) == "R.E.M/\(expected).mp3")
    }

    @Test("Variantes d'un nom déjà pris")
    func variants() {
        #expect(Array(FileLayout.variants(of: "a.b/c.d.mp3").prefix(3)) == ["a.b/c.d.mp3", "a.b/c.d (2).mp3", "a.b/c.d (3).mp3"])
        #expect(FileLayout.key("E\u{301}T\u{C9}") == FileLayout.key("été"))
    }
}
