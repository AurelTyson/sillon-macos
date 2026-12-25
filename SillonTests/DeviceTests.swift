import Foundation
import TagKit
import Testing
@testable import Sillon

/// Un faux baladeur : un dossier ordinaire, ou la carte FAT32 de `scripts/test-device.sh`.
@MainActor
private final class Card {
    let shelf: Shelf
    let folder: URL
    var options = DeviceCopier.Options(layout: FileLayout(pattern: NamePattern(FileLayout.presets[0].pattern), isPortable: true))

    init(_ shelf: Shelf, on volume: URL? = nil) {
        self.shelf = shelf
        folder = (volume ?? shelf.root.appending(path: "Carte")).appending(path: "Music", directoryHint: .isDirectory)
        if volume == nil { try? FileManager.default.createDirectory(at: folder.deletingLastPathComponent(), withIntermediateDirectories: true) }
    }

    var copier: DeviceCopier { DeviceCopier(folder: folder, options: options) }

    func items(_ keeps: (Track) -> Bool = { _ in true }) -> [DeviceCopier.Item] {
        shelf.library.tracks.filter(keeps).map {
            .init(id: $0.id, file: $0.saved.url, tags: $0.saved.tags, size: $0.fileSize, modified: $0.modified, duration: $0.info.duration)
        }
    }

    @discardableResult
    func sync(_ keeps: (Track) -> Bool = { _ in true }, lists: [DeviceCopier.List] = []) async throws -> DeviceCopier.Outcome {
        let items = items(keeps)
        return await copier.run(try await copier.plan(items), items: items, lists: lists)
    }

    /// Tous les fichiers du support, cachés compris, sauf le carnet de Sillon et ce que macOS pose lui-même à la racine.
    var files: [String] {
        func list(_ url: URL, _ prefix: String) -> [String] {
            (FileStream.names(in: url) ?? []).flatMap { name in
                let item = url.appending(path: name)
                return FileStream.names(in: item) == nil ? [prefix + name] : list(item, "\(prefix)\(name)/")
            }
        }
        return list(folder, "").filter { $0 != ".sillon.json" }.map(\.precomposedStringWithCanonicalMapping).sorted()
    }
}

@MainActor
@Suite("Copie sur un baladeur")
struct DeviceTests {
    private func shelf() async throws -> Shelf {
        let shelf = try Shelf()
        try shelf.file("a.mp3", [.title: "Où ?", .artist: "AC/DC", .album: "Fin...", .trackNumber: "1"])
        try shelf.file("b.mp3", [.title: "Écume", .artist: "Nina", .album: "Marée", .trackNumber: "2"])
        try shelf.file("c.mp3", [.title: "Phare", .artist: "Nina", .album: "Marée", .trackNumber: "3"])
        _ = await shelf.loadMusic()
        return shelf
    }

    private func id(_ shelf: Shelf, _ title: String) throws -> UUID {
        try #require(shelf.library.tracks.first { $0.tags[.title] == title }).id
    }

    @Test("Première copie rangée, playlist relative, puis rien à refaire")
    func firstCopy() async throws {
        let shelf = try await shelf(), card = Card(shelf)
        let list = DeviceCopier.List(name: "Été / hiver", trackIDs: [try id(shelf, "Phare"), try id(shelf, "Où ?")])
        let outcome = try await card.sync(lists: [list])
        #expect(outcome.copied == 3 && outcome.playlists == 1 && outcome.failures.isEmpty && outcome.interruption == nil)
        #expect(card.files == ["AC-DC/Fin/01 - Où.mp3", "Nina/Marée/02 - Écume.mp3", "Nina/Marée/03 - Phare.mp3", "Été - hiver.m3u8"])
        let entries = try M3U(contentsOf: card.folder.appending(path: "Été - hiver.m3u8")).entries
        #expect(entries.map(\.title) == ["Phare", "Où ?"] && entries.allSatisfy { TrackFiles.exists($0.url) })

        let again = try await card.copier.plan(card.items())
        #expect(again.isEmpty && again.upToDate == 3)
    }

    @Test("Un morceau retagué est remplacé, pas doublé")
    func retagging() async throws {
        let shelf = try await shelf(), card = Card(shelf)
        try await card.sync()
        shelf.library.edit([try id(shelf, "Écume")], named: "Essai") { $0[.album] = "Reflux" }
        await shelf.library.save()
        let plan = try await card.copier.plan(card.items())
        #expect(plan.copies.map(\.path) == ["Nina/Reflux/02 - Écume.mp3"] && plan.removals == ["Nina/Marée/02 - Écume.mp3"] && plan.upToDate == 2)
        try await card.sync()
        #expect(card.files == ["AC-DC/Fin/01 - Où.mp3", "Nina/Marée/03 - Phare.mp3", "Nina/Reflux/02 - Écume.mp3"])
    }

    @Test("Ce qui sort de la liste reste, sauf si on demande de le retirer")
    func removing() async throws {
        let shelf = try await shelf(), card = Card(shelf)
        try await card.sync(lists: [.init(name: "Toutes", trackIDs: shelf.library.tracks.map(\.id))])
        let onlyNina = { (track: Track) in track.tags[.artist] == "Nina" }
        let careful = try await card.copier.plan(card.items(onlyNina))
        #expect(careful.isEmpty && careful.others == 1)
        card.options.removesOthers = true
        let outcome = try await card.sync(onlyNina)
        #expect(outcome.removed == 1)
        #expect(card.files == ["Nina/Marée/02 - Écume.mp3", "Nina/Marée/03 - Phare.mp3"])
    }

    @Test("Les fichiers déjà sur le support ne sont ni remplacés ni supprimés")
    func foreignFiles() async throws {
        let shelf = try await shelf(), card = Card(shelf)
        let album = card.folder.appending(path: "Nina/Marée")
        try FileManager.default.createDirectory(at: album, withIntermediateDirectories: true)
        try Data("à moi".utf8).write(to: album.appending(path: "02 - Écume.mp3"))
        try Data("aussi".utf8).write(to: card.folder.appending(path: "Toutes.m3u8"))
        try Data("perso".utf8).write(to: card.folder.appending(path: "perso.mp3"))
        card.options.removesOthers = true
        for _ in 0..<2 { try await card.sync(lists: [.init(name: "Toutes", trackIDs: shelf.library.tracks.map(\.id))]) }
        #expect(card.files == [
            "AC-DC/Fin/01 - Où.mp3", "Nina/Marée/02 - Écume (2).mp3", "Nina/Marée/02 - Écume.mp3", "Nina/Marée/03 - Phare.mp3",
            "Toutes (2).m3u8", "Toutes.m3u8", "perso.mp3",
        ])
        #expect(try Data(contentsOf: album.appending(path: "02 - Écume.mp3")) == Data("à moi".utf8))
        // Un morceau qu'on a modifié sur la carte n'est plus le nôtre : il reste.
        try Data("remixé".utf8).write(to: album.appending(path: "03 - Phare.mp3"))
        try await card.sync { $0.tags[.title] != "Phare" }
        #expect(card.files.contains("Nina/Marée/03 - Phare.mp3"))
    }

    @Test("Un morceau déjà présent sert tel quel, et reste à son propriétaire")
    func alreadyThere() async throws {
        let shelf = try await shelf(), card = Card(shelf)
        let source = try #require(shelf.library.tracks.first { $0.tags[.title] == "Écume" }).saved.url
        let copy = card.folder.appending(path: "Nina/Marée/02 - Écume.mp3")
        try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: source, to: copy)
        card.options.removesOthers = true
        let outcome = try await card.sync(lists: [.init(name: "Toutes", trackIDs: shelf.library.tracks.map(\.id))])
        #expect(outcome.copied == 2)
        #expect(try M3U(contentsOf: card.folder.appending(path: "Toutes.m3u8")).entries.count == 3)
        try await card.sync { $0.tags[.title] == "Phare" }
        #expect(card.files == ["Nina/Marée/02 - Écume.mp3", "Nina/Marée/03 - Phare.mp3"])
    }

    @Test("Un carnet trafiqué ne mène pas hors du support")
    func forgedManifest() async throws {
        let shelf = try await shelf(), card = Card(shelf)
        try await card.sync()
        let precious = shelf.root.appending(path: "précieux.txt"), list = shelf.root.appending(path: "liste.m3u8")
        for file in [precious, list] { try Data("à moi".utf8).write(to: file) }
        // Le carnet désigne un vrai morceau de la carte, mais son chemin mène ailleurs.
        let real = "Nina/Marée/02 - Écume.mp3"
        let size = try Data(contentsOf: card.folder.appending(path: real)).count
        var forged = DeviceCopier.Manifest()
        forged.files[FileLayout.key(real)] = .init(
            id: UUID(), path: "../../précieux.txt", sourceSize: size, sourceModified: .now, usesOldTags: false, size: size
        )
        forged.playlists = ["../../liste.m3u8"]
        try JSONEncoder().encode(forged).write(to: card.folder.appending(path: ".sillon.json"))
        card.options.removesOthers = true
        try await card.sync { _ in false }
        #expect(TrackFiles.exists(precious) && TrackFiles.exists(list))
    }

    @Test("Un support suivi par la bibliothèque n'est pas copié sur lui-même")
    func followedCard() async throws {
        let shelf = try await shelf(), card = Card(shelf)
        try await card.sync()
        let before = card.files
        await shelf.library.add([card.folder])
        #expect(shelf.library.tracks.count == 6)
        card.options.removesOthers = true
        let plan = try await card.copier.plan(card.items())
        #expect(plan.isEmpty && plan.upToDate == 3)
        let fromCard = try await card.copier.plan(card.items { $0.saved.url.path().contains("Carte") })
        #expect(fromCard.isEmpty)
        try await card.sync()
        #expect(card.files == before)
    }

    @Test("Une copie arrêtée se reprend, sans fichier à moitié écrit")
    func interruption() async throws {
        let shelf = try await shelf(), card = Card(shelf)
        let items = card.items(), copier = card.copier, plan = try await copier.plan(items)
        let task = Task { await copier.run(plan, items: items, lists: []) { if $0.files == 1 { withUnsafeCurrentTask { $0?.cancel() } } } }
        let outcome = await task.value
        #expect(outcome.interruption != nil && outcome.copied == 1)
        #expect(card.files == ["AC-DC/Fin/01 - Où.mp3"])
        let rest = try await copier.plan(items)
        #expect(rest.copies.count == 2 && rest.upToDate == 1)
        try await card.sync()
        #expect(card.files.count == 3)
    }

    @Test("Les tags passent en ID3v2.3 sur la carte, pas sur le Mac")
    func oldTags() async throws {
        let shelf = try Shelf()
        let source = try shelf.file("a.mp3", [.title: "Écume", .artist: "Nina", .album: "Marée"])
        try TagFile.write(try TagFile.read(source).tags, to: source, options: WriteOptions(id3Version: .v24))
        _ = await shelf.loadMusic()
        let card = Card(shelf), before = try Data(contentsOf: source)
        try await card.sync()
        let copy = card.folder.appending(path: "Nina/Marée/Écume.mp3")
        #expect(try Data(contentsOf: copy)[3] == 3 && before[3] == 4)
        #expect(try TagFile.read(copy).tags[.title] == "Écume")
        #expect(try Data(contentsOf: source) == before)
    }

    @Test("Sur une vraie carte FAT32", .enabled(if: ProcessInfo.processInfo.environment["SILLON_DEVICE"] != nil))
    func realCard() async throws {
        let volume = URL(filePath: try #require(ProcessInfo.processInfo.environment["SILLON_DEVICE"]), directoryHint: .isDirectory)
        let shelf = try await shelf(), card = Card(shelf, on: volume)
        // Un attribut étendu du Finder ne doit pas devenir un fichier « ._ » sur la carte.
        let source = try #require(shelf.library.tracks.first).saved.url.path(percentEncoded: false)
        #expect(setxattr(source, "com.apple.metadata:kMDItemWhereFroms", "essai", 5, 0, 0) == 0)
        let lists = [DeviceCopier.List(name: "Toutes", trackIDs: shelf.library.tracks.map(\.id))]
        let first = try await card.sync(lists: lists)
        #expect(first.copied == 3 && first.failures.isEmpty && first.interruption == nil)
        #expect(card.files == ["AC-DC/Fin/01 - Où.mp3", "Nina/Marée/02 - Écume.mp3", "Nina/Marée/03 - Phare.mp3", "Toutes.m3u8"])
        #expect(try await card.copier.plan(card.items()).isEmpty)

        // Carte pleine : prévenu avant, arrêté net si on insiste, et rien d'abîmé.
        try shelf.file("d.mp3", [.title: "Trop", .artist: "Paul", .album: "Un"])
        await shelf.library.refresh()
        // Rempli en deux fois : macOS ajoute à chaque fichier un « ._ » de 4 Ko, qui compte aussi.
        let fillers = ["plein.bin", "reste.bin"].map { volume.appending(path: $0) }
        for (filler, margin) in zip(fillers, [16_384, 4_608]) {
            var info = statfs()
            #expect(statfs(volume.path(percentEncoded: false), &info) == 0)
            try Data(count: Int(info.f_bavail) * Int(info.f_bsize) - margin).write(to: filler)
        }
        let plan = try await card.copier.plan(card.items())
        #expect(plan.shortage > 0 && plan.copies.count == 1)
        let full = await card.copier.run(plan, items: card.items(), lists: lists)
        #expect(full.interruption != nil && full.copied == 0)
        #expect(card.files.count == 4)
        for filler in fillers { try FileManager.default.removeItem(at: filler) }
        try await card.sync(lists: lists)
        #expect(card.files.contains("Paul/Un/Trop.mp3") && !card.files.contains { $0.contains("._") || $0.hasSuffix(".tmp") })
        #expect(FileStream.names(in: volume)?.contains("._Music") == false)
        card.options.removesOthers = true
        try await card.sync { $0.tags[.artist] == "Nina" }
        #expect(card.files == ["Nina/Marée/02 - Écume.mp3", "Nina/Marée/03 - Phare.mp3"])
        #expect(FileStream.names(in: card.folder).map(Set.init) == [".sillon.json", "Nina"])
    }
}
