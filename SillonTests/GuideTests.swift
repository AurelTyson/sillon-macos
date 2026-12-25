import AppKit
import Foundation
import TagKit
import Testing
@testable import Sillon

@MainActor
@Suite("Guide")
struct GuideTests {
    @Test("Le fichier contient tous les chapitres, dans l'ordre, et aucun n'est vide")
    func chaptersMatchTopics() {
        #expect(Guide.shared.chapters.map(\.topic) == GuideTopic.allCases)
        #expect(Guide.shared.chapters.allSatisfy { !$0.blocks.isEmpty })
    }

    @Test("Chaque lien du guide mène à un chapitre")
    func linksLeadSomewhere() {
        let links = Guide.shared.chapters.flatMap(\.blocks).flatMap(texts).flatMap { text in text.runs.compactMap(\.link) }
        #expect(links.count >= 5)
        for link in links { #expect(GuideTopic(link: link) != nil, "\(link)") }
        #expect(GuideTopic(link: URL(filePath: "/tmp")) == nil)
    }

    @Test("Aucune mise en forme ne s'affiche telle quelle")
    func markdownIsUnderstood() {
        for chapter in Guide.shared.chapters {
            for sign in ["**", "](", "###", "---", "`"] { #expect(!chapter.text.contains(sign), "\(sign) dans « \(chapter.topic.rawValue) »") }
        }
    }

    @Test("La recherche ignore les accents, et demande tous les mots")
    func search() {
        #expect(Guide.shared.chapters(matching: "").count == GuideTopic.allCases.count)
        #expect(Guide.shared.chapters(matching: "EJECTER zzz").isEmpty)
        #expect(Guide.shared.chapters(matching: "accents abimes").map(\.topic).contains(.batch))
        #expect(Guide.shared.chapters(matching: "d'un coup").map(\.topic).contains(.batch))
    }

    @Test("Les raccourcis annoncés existent dans les menus")
    func shortcutsExist() throws {
        let menu = try #require(NSApp.mainMenu)
        let known = Set(items(of: menu).map(keys))
        let table = Guide.shared.chapters.last?.blocks.compactMap { if case .table(let rows) = $0 { rows.dropFirst() } else { nil } }.first
        let announced = try #require(table).flatMap { row in
            String(row[0].characters).replacing(" à ", with: ", ").split(separator: ", ").map(String.init)
        }
        #expect(announced.count > 20)
        // La barre d'espace n'est pas un raccourci de menu : le tableau la prend lui-même.
        // Les chiffres dépendent du clavier : sur un AZERTY, macOS écrit « ⌃⌘& » pour la touche 1.
        for shortcut in announced where shortcut != "Espace" && shortcut.last?.isNumber == false { #expect(known.contains(shortcut), "\(shortcut)") }
        let ratings = items(of: menu).first { $0.title == "Note" }?.submenu?.items ?? []
        #expect(ratings.map(\.keyEquivalentModifierMask) == Array(repeating: [.control, .command], count: 6))
    }

    private func texts(in block: Guide.Block) -> [AttributedString] {
        switch block {
        case .heading(let text), .paragraph(let text): [text]
        case .bullets(let items), .steps(let items): items
        case .table(let rows): rows.flatMap(\.self)
        }
    }

    private func items(of menu: NSMenu) -> [NSMenuItem] {
        menu.delegate?.menuNeedsUpdate?(menu)
        menu.update()
        return menu.items.flatMap { item in [item] + (item.submenu.map(items) ?? []) }
    }

    /// Écrit un raccourci comme le guide : ⌃⌥⇧⌘ puis la touche.
    private func keys(_ item: NSMenuItem) -> String {
        let arrows = [NSRightArrowFunctionKey: "→", NSLeftArrowFunctionKey: "←"]
        let key = item.keyEquivalent.unicodeScalars.first.flatMap { arrows[Int($0.value)] } ?? item.keyEquivalent
        let isShifted = item.keyEquivalentModifierMask.contains(.shift) || key != key.lowercased()
        let signs: [(Bool, String)] = [
            (item.keyEquivalentModifierMask.contains(.control), "⌃"), (item.keyEquivalentModifierMask.contains(.option), "⌥"),
            (isShifted, "⇧"), (item.keyEquivalentModifierMask.contains(.command), "⌘"),
        ]
        return signs.filter(\.0).map(\.1).joined() + key.uppercased()
    }
}

@MainActor
@Suite("Didacticiel")
struct TutorialTests {
    private func isTutorial(_ sheet: AppModel.Sheet?) -> Bool { if case .tutorial = sheet { true } else { false } }

    @Test("Il s'ouvre au premier lancement, et plus jamais ensuite")
    func showsOnce() async throws {
        let shelf = try Shelf()
        let folder = shelf.root.appending(path: "Neuve")
        let app = AppModel(folder: folder)
        await app.start()
        #expect(isTutorial(app.sheet))

        // Fermer puis rouvrir la fenêtre ne le ramène pas.
        app.sheet = nil
        await app.start()
        #expect(app.sheet == nil)

        // Même sans avoir ajouté de musique, le lancement suivant est tranquille.
        _ = app.library.finish(saving: false)
        let next = AppModel(folder: folder)
        await next.start()
        #expect(next.library.isLoaded)
        #expect(next.sheet == nil)
    }

    @Test("Une bibliothèque illisible n'est pas un premier lancement")
    func brokenLibraryIsNotNew() async throws {
        let shelf = try Shelf()
        let folder = shelf.root.appending(path: "Abîmée")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("rien de bon".utf8).write(to: folder.appending(path: "library.json"))
        let app = AppModel(folder: folder)
        await app.start()
        #expect(app.sheet == nil)
        #expect(app.library.report != nil)
    }

    @Test("Ouvrir un fichier au lancement ne lit la bibliothèque qu'une fois")
    func loadsOnce() async throws {
        let shelf = try Shelf()
        let url = try shelf.file("a.mp3", [.title: "Ouvert"])
        async let first: Void = shelf.library.load()
        async let second: Void = shelf.library.load()
        _ = await (first, second)
        let ids = await shelf.library.add([url])
        await shelf.library.load()
        #expect(shelf.library.tracks.map(\.id) == ids)
    }

    @Test("L'action demandée part une seule fois, après la fermeture")
    func runsAfterSheet() throws {
        let app = AppModel(folder: try Shelf().root)
        var count = 0
        app.afterSheet = { count += 1 }
        app.sheetClosed()
        app.sheetClosed()
        #expect(count == 1)
    }

    @Test("L'essai se comporte comme l'éditeur : trois morceaux modifiés, enregistrés, annulés")
    func editing() {
        var trial = TutorialTrial()
        #expect(trial.dirtyCount == 0)
        trial.album = "Marée haute"
        #expect(trial.edited.map(\.tags[.album]) == ["Marée haute", "Marée haute", "Marée haute"])
        #expect(trial.dirtyCount == 3)
        trial.save()
        #expect(trial.dirtyCount == 0)
        trial.album = "Autre"
        trial.revert()
        #expect(trial.album == "Marée haute")
    }

    @Test("Chaque étape du lot change quelque chose de visible")
    func batchSteps() {
        var trial = TutorialTrial()
        func result() -> [String] { trial.processed.map { "\($0.tags[.trackNumber])|\($0.tags[.artist])|\($0.tags[.title])" } }
        #expect(result().first == "1|les_marées|le_phare")
        trial.steps = [.readName, .clean]
        #expect(result().first == "1|les marées|le phare")
        trial.steps = [.readName, .clean, .letterCase]
        #expect(result() == ["1|Les Marées|Le Phare", "2|Les Marées|Grand Large", "3|Les Marées|Vent De Face"])
        trial.steps = []
        #expect(result().first == "||")
    }
}
