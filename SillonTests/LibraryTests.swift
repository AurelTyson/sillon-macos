import Foundation
import TagKit
import Testing
@testable import Sillon

@MainActor
@Suite("Bibliothèque")
struct LibraryTests {
    @Test("Une modification attend l'enregistrement, puis se retrouve dans le fichier")
    func editThenSave() async throws {
        let shelf = try Shelf()
        let url = try shelf.file("a.mp3", [.title: "Avant"])
        let ids = await shelf.loadMusic()
        shelf.library.edit(ids, named: "Essai") { $0[.title] = "Après" }
        #expect(shelf.library.dirtyCount == 1)
        #expect(try TagFile.read(url).tags[.title] == "Avant")

        await shelf.library.save()
        #expect(shelf.library.dirtyCount == 0)
        #expect(try TagFile.read(url).tags[.title] == "Après")
    }

    @Test("Annuler puis rétablir une modification de plusieurs morceaux")
    func undoAndRedo() async throws {
        let shelf = try Shelf()
        try shelf.file("a.mp3", [.genre: "Rock"])
        try shelf.file("b.mp3", [.genre: "Jazz"])
        let ids = await shelf.loadMusic()
        shelf.library.edit(ids, named: "Genre") { $0[.genre] = "Pop" }
        shelf.endEvent()
        shelf.undo.undo()
        #expect(ids.map { shelf.library[$0]?.tags[.genre] } == ["Rock", "Jazz"])
        #expect(shelf.library.dirtyCount == 0)
        shelf.undo.redo()
        #expect(ids.map { shelf.library[$0]?.tags[.genre] } == ["Pop", "Pop"])
    }

    @Test("Toute une saisie s'annule en une fois")
    func typingIsOneStep() async throws {
        let shelf = try Shelf()
        try shelf.file("a.mp3", [.title: "Début"])
        let ids = await shelf.loadMusic()
        let revision = shelf.library.revision
        for text in ["F", "Fi", "Fin"] { shelf.library.type(ids, key: "title") { $0.tags[.title] = text } }
        #expect(shelf.library.revision == revision, "le tableau ne se retrie pas pendant la frappe")
        shelf.library.endTyping()
        shelf.endEvent()
        #expect(shelf.library[ids[0]]?.tags[.title] == "Fin")
        shelf.undo.undo()
        #expect(shelf.library[ids[0]]?.tags[.title] == "Début")
    }

    @Test("Annuler après l'enregistrement remet une modification en attente")
    func undoAfterSave() async throws {
        let shelf = try Shelf()
        let url = try shelf.file("a.mp3", [.title: "Avant"])
        let ids = await shelf.loadMusic()
        shelf.library.edit(ids, named: "Essai") { $0[.title] = "Après" }
        shelf.endEvent()
        await shelf.library.save()
        shelf.undo.undo()
        #expect(shelf.library.dirtyCount == 1)
        await shelf.library.save()
        #expect(try TagFile.read(url).tags[.title] == "Avant")
    }

    @Test("Deux fichiers renommés pareil gardent chacun leur nom")
    func renameCollision() async throws {
        let shelf = try Shelf()
        try shelf.file("a.mp3", [.title: "Même"])
        try shelf.file("b.mp3", [.title: "Même"])
        let ids = await shelf.loadMusic()
        let snapshots = shelf.library.tracks(ids).map { ($0.id, $0.edited) }
        shelf.library.apply(await BatchRunner.run([.rename(pattern: "{titre}")], on: snapshots, files: [:]), named: "Renommer")
        await shelf.library.save()
        let names = try FileManager.default.contentsOfDirectory(atPath: shelf.music.path).sorted()
        #expect(names == ["Même (2).mp3", "Même.mp3"].map(\.precomposedStringWithCanonicalMapping).sorted()
            || names.map(\.precomposedStringWithCanonicalMapping).sorted() == ["Même (2).mp3", "Même.mp3"].sorted())
        #expect(shelf.library.report == nil)
        #expect(Set(shelf.library.tracks(ids).map(\.url)).count == 2)
    }

    @Test("Changer seulement la casse d'un nom de fichier")
    func renameCase() async throws {
        let shelf = try Shelf()
        try shelf.file("titre.mp3")
        let ids = await shelf.loadMusic()
        var snapshot = try #require(shelf.library[ids[0]]?.edited)
        snapshot.url = shelf.music.appending(path: "Titre.mp3").standardizedFileURL
        shelf.library.apply([ids[0]: snapshot], named: "Renommer")
        await shelf.library.save()
        #expect(try FileManager.default.contentsOfDirectory(atPath: shelf.music.path) == ["Titre.mp3"])
    }

    @Test("La bibliothèque se retrouve au lancement suivant")
    func persistence() async throws {
        let shelf = try Shelf()
        try shelf.file("a.mp3", [.title: "Un"])
        try shelf.file("b.mp3", [.title: "Deux"])
        let ids = await shelf.loadMusic()
        shelf.library.createPlaylist(named: "Ma liste", with: ids.reversed())
        shelf.library.saveRecipe(named: "Propre", [.cleanup(CleanupOptions())])
        await shelf.library.archiveNow()

        let next = Library(folder: shelf.root.appending(path: "Bibliothèque"))
        await next.load()
        #expect(next.tracks.map(\.id) == ids)
        #expect(next.playlists.first?.trackIDs == ids.reversed())
        #expect(next.recipes.first?.operations == [.cleanup(CleanupOptions())])
        #expect(next.folders == [shelf.music])
    }

    @Test("Un morceau retiré ne revient pas à l'actualisation, un nouveau fichier arrive")
    func refresh() async throws {
        let shelf = try Shelf()
        try shelf.file("a.mp3")
        try shelf.file("b.mp3")
        let ids = await shelf.loadMusic()
        shelf.library.remove([ids[0]])
        try shelf.file("c.mp3")
        await shelf.library.refresh()
        #expect(shelf.library.tracks.map(\.row.fileName) == ["b.mp3", "c.mp3"])
    }

    @Test("Un changement extérieur est relu, un fichier effacé est signalé puis retrouvé")
    func externalChanges() async throws {
        let shelf = try Shelf()
        let changed = try shelf.file("a.mp3", [.title: "Avant"])
        let moved = try shelf.file("b.mp3", [.title: "Ailleurs"])
        let ids = await shelf.loadMusic()
        try TagFile.write(AudioTags(values: [.title: ["Un titre venu d'ailleurs"]]), to: changed, options: WriteOptions())
        let elsewhere = shelf.root.appending(path: "Rangé", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: moved, to: elsewhere.appending(path: "b.mp3"))
        // La date du fichier ne se compare qu'à la seconde près.
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: changed.path)

        await shelf.library.refresh()
        #expect(shelf.library[ids[0]]?.tags[.title] == "Un titre venu d'ailleurs")
        #expect(shelf.library[ids[1]]?.problem != nil)

        await shelf.library.relocate([ids[1]], in: elsewhere)
        #expect(shelf.library[ids[1]]?.problem == nil)
        #expect(shelf.library[ids[1]]?.tags[.title] == "Ailleurs")
    }

    @Test("Enregistrer en quittant écrit les fichiers et la bibliothèque")
    func finishing() async throws {
        let shelf = try Shelf()
        let url = try shelf.file("a.mp3", [.title: "Avant"])
        let ids = await shelf.loadMusic()
        shelf.library.type(ids, key: "title") { $0.tags[.title] = "Après" }
        #expect(shelf.library.finish(saving: true))
        #expect(try TagFile.read(url).tags[.title] == "Après")
        let next = Library(folder: shelf.root.appending(path: "Bibliothèque"))
        await next.load()
        #expect(next.tracks.map(\.row.title) == ["Après"])
    }

    @Test("Un fichier absent n'empêche pas d'enregistrer les autres")
    func partialFailure() async throws {
        let shelf = try Shelf()
        let lost = try shelf.file("a.mp3")
        let kept = try shelf.file("b.mp3")
        let ids = await shelf.loadMusic()
        shelf.library.edit(ids, named: "Essai") { $0[.album] = "Album" }
        try FileManager.default.removeItem(at: lost)
        await shelf.library.save()
        #expect(shelf.library.report?.failures.map(\.name) == ["a.mp3"])
        #expect(shelf.library.dirtyCount == 1)
        #expect(try TagFile.read(kept).tags[.album] == "Album")
    }

    @Test("Une playlist M3U importée ajoute ses morceaux et garde son ordre")
    func importPlaylist() async throws {
        let shelf = try Shelf()
        try shelf.file("a.mp3")
        try shelf.file("b.mp3")
        let file = shelf.music.appending(path: "Ma liste.m3u8")
        try Data("#EXTM3U\nb.mp3\na.mp3\nabsent.mp3\n".utf8).write(to: file)
        await shelf.library.load()
        await shelf.library.add([file])
        let list = try #require(shelf.library.playlists.first)
        #expect(list.name == "Ma liste")
        #expect(shelf.library.tracks(list.trackIDs).map(\.row.fileName) == ["b.mp3", "a.mp3"])
        #expect(shelf.library.report?.failures.map(\.name) == ["absent.mp3"])
    }
}
