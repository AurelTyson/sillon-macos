import Foundation
import TagKit
import Testing
@testable import Sillon

@MainActor
@Suite("Ranger la bibliothèque")
struct OrganizerTests {
    private let layout = FileLayout(pattern: NamePattern(FileLayout.presets[0].pattern))

    private func plan(_ shelf: Shelf, incomplete: Bool = false) async throws -> FolderOrganizer.Plan {
        let root = try #require(shelf.library.folders.first)
        let items = shelf.library.tracks.map { FolderOrganizer.Item(id: $0.id, file: $0.saved.url, tags: $0.tags) }
        return try await FolderOrganizer(root: root, layout: layout, movesIncomplete: incomplete).plan(items)
    }

    private func files(_ shelf: Shelf) throws -> [String] {
        let all = try FileManager.default.subpathsOfDirectory(atPath: shelf.music.path(percentEncoded: false))
        return all.filter { !$0.contains(".DS_Store") }.sorted()
    }

    @Test("Des morceaux éparpillés rejoignent le bon dossier, et les dossiers vidés disparaissent")
    func organizing() async throws {
        let shelf = try Shelf()
        try shelf.file("vrac/x.mp3", [.title: "Écume", .artist: "Nina", .album: "Marée", .trackNumber: "1"])
        try shelf.file("vrac/profond/y.mp3", [.title: "Phare", .artist: "Nina", .album: "Marée", .trackNumber: "2"])
        try shelf.file("notes/z.mp3", [.title: "Seul", .artist: "Paul", .album: "Un"])
        try Data("à garder".utf8).write(to: shelf.music.appending(path: "notes/lisez-moi.txt"))
        try Data().write(to: shelf.music.appending(path: "vrac/.DS_Store"))
        try shelf.file("Nina/Marée/03 - Vent.mp3", [.title: "Vent", .artist: "Nina", .album: "Marée", .trackNumber: "3"])
        _ = await shelf.loadMusic()

        let plan = try await plan(shelf)
        #expect(plan.moves.count == 3 && plan.inPlace == 1 && plan.incomplete == 0)
        await shelf.library.organize(plan, in: shelf.library.folders[0])
        #expect(try files(shelf) == [
            "Nina", "Nina/Marée", "Nina/Marée/01 - Écume.mp3", "Nina/Marée/02 - Phare.mp3", "Nina/Marée/03 - Vent.mp3",
            "Paul", "Paul/Un", "Paul/Un/Seul.mp3", "notes", "notes/lisez-moi.txt",
        ])
        #expect(shelf.library.dirtyCount == 0 && shelf.library.report == nil)

        // Une seconde fois, plus rien ne bouge, et l'actualisation ne voit aucun nouveau morceau.
        #expect(try await self.plan(shelf).moves.isEmpty)
        await shelf.library.refresh()
        #expect(shelf.library.tracks.count == 4 && shelf.library.tracks.allSatisfy { $0.problem == nil })
    }

    @Test("⌘Z puis ⌘S remettent les fichiers à leur place")
    func undoing() async throws {
        let shelf = try Shelf()
        let url = try shelf.file("vrac/x.mp3", [.title: "Écume", .artist: "Nina", .album: "Marée"])
        _ = await shelf.loadMusic()
        await shelf.library.organize(try await plan(shelf), in: shelf.library.folders[0])
        #expect(!TrackFiles.exists(url))
        shelf.endEvent()
        shelf.undo.undo()
        await shelf.library.save()
        #expect(TrackFiles.exists(url))
    }

    @Test("Un morceau incomplet ne bouge que si on le demande")
    func incomplete() async throws {
        let shelf = try Shelf()
        try shelf.file("prise 2.mp3", [.artist: "Nina"])
        _ = await shelf.loadMusic()
        let careful = try await plan(shelf)
        #expect(careful.moves.isEmpty && careful.incomplete == 1)
        #expect(try await plan(shelf, incomplete: true).moves.map(\.to) == ["Nina/Album inconnu/prise 2.mp3"])
    }

    @Test("Deux morceaux identiques gardent chacun leur fichier, même en recommençant")
    func duplicates() async throws {
        let shelf = try Shelf()
        let tags: [TagField: String] = [.title: "Écume", .artist: "Nina", .album: "Marée"]
        try shelf.file("a.mp3", tags)
        try shelf.file("b.mp3", tags)
        // Un fichier que la bibliothèque ne connaît pas occupe déjà le nom voulu.
        _ = await shelf.loadMusic()
        try FileManager.default.createDirectory(at: shelf.music.appending(path: "Nina/Marée"), withIntermediateDirectories: true)
        try Data("autre".utf8).write(to: shelf.music.appending(path: "Nina/Marée/Écume.mp3"))
        await shelf.library.organize(try await plan(shelf), in: shelf.library.folders[0])
        #expect(try files(shelf).filter { $0.hasSuffix(".mp3") } == [
            "Nina/Marée/Écume (2).mp3", "Nina/Marée/Écume (3).mp3", "Nina/Marée/Écume.mp3",
        ])
        #expect(try Data(contentsOf: shelf.music.appending(path: "Nina/Marée/Écume.mp3")) == Data("autre".utf8))
        #expect(try await plan(shelf).moves.isEmpty)
    }

    @Test("Deux morceaux qui échangent leurs noms, et une casse différente, ne perdent rien")
    func swapping() async throws {
        let shelf = try Shelf()
        try shelf.file("Nina/Marée/A.mp3", [.title: "B", .artist: "Nina", .album: "Marée", .comment: "était A"])
        try shelf.file("Nina/Marée/B.mp3", [.title: "A", .artist: "Nina", .album: "Marée", .comment: "était B"])
        try shelf.file("c.mp3", [.title: "C", .artist: "NINA", .album: "marée"])
        try shelf.file("Nina/Marée/phare.mp3", [.title: "Phare", .artist: "Nina", .album: "Marée"])
        _ = await shelf.loadMusic()
        for _ in 0..<2 { await shelf.library.organize(try await plan(shelf), in: shelf.library.folders[0]) }
        let sounds = try files(shelf).filter { $0.hasSuffix(".mp3") }
        #expect(sounds.count == 4 && sounds.contains("Nina/Marée/C.mp3") && sounds.contains("Nina/Marée/Phare.mp3"))
        #expect(Set(shelf.library.tracks.map { $0.tags[.comment] }) == ["était A", "était B", ""])
        await shelf.library.refresh()
        #expect(shelf.library.tracks.count == 4)
    }

    @Test("Des tags faits de points ne font pas sortir du dossier")
    func dots() async throws {
        let shelf = try Shelf()
        try shelf.file("a.mp3", [.title: "..", .artist: "..", .album: "."])
        try shelf.file("b.mp3", [.title: "B", .artist: "../..", .album: "..."])
        _ = await shelf.loadMusic()
        let plan = try await plan(shelf, incomplete: true)
        #expect(!plan.moves.contains { $0.to.split(separator: "/").contains { $0 == ".." || $0 == "." } })
        await shelf.library.organize(plan, in: shelf.library.folders[0])
        #expect(try files(shelf).filter { $0.hasSuffix(".mp3") }.count == 2)
    }

    @Test("Les modèles rangent vite une grande bibliothèque")
    func scale() async throws {
        let shelf = try Shelf()
        let items = (0..<20_000).map { index in
            var tags = AudioTags()
            tags[.title] = "Titre \(index % 500)"
            tags[.artist] = "Artiste \(index / 40)"
            tags[.album] = "Album \(index / 12)"
            return FolderOrganizer.Item(id: UUID(), file: shelf.music.appending(path: "\(index).mp3"), tags: tags)
        }
        let organizer = FolderOrganizer(root: shelf.music, layout: layout)
        var count = 0
        let time = try await ContinuousClock().measure { count = try await organizer.plan(items).moves.count }
        #expect(count == 20_000 && time < .seconds(5))
    }
}
