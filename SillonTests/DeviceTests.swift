import AVFoundation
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

    var root: URL { folder.deletingLastPathComponent() }
    var copier: DeviceCopier { DeviceCopier(folder: folder, options: options, root: root) }
    /// Ce que voit un baladeur sous HiBy OS, fichiers cachés compris.
    var hibyPlaylists: [String] {
        (FileStream.names(in: root.appending(path: "playlist_data")) ?? []).map(\.precomposedStringWithCanonicalMapping).sorted()
    }

    func items(_ keeps: (Track) -> Bool = { _ in true }) -> [DeviceCopier.Item] {
        shelf.library.tracks.filter(keeps).map {
            .init(id: $0.id, file: $0.saved.url, tags: $0.saved.tags, size: $0.fileSize, modified: $0.modified, duration: $0.info.duration, isLossless: $0.info.format.isLossless)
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

    @Test("Pour un baladeur HiBy, les playlists vont dans son dossier, à sa façon")
    func hibyPlaylists() async throws {
        let shelf = try await shelf(), card = Card(shelf)
        let folder = card.root.appending(path: "playlist_data")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let mine = folder.appending(path: "Nina.m3u")
        try Data("à moi".utf8).write(to: mine)
        let lists = [
            DeviceCopier.List(name: "Été / hiver", trackIDs: [try id(shelf, "Écume"), try id(shelf, "Où ?")]),
            DeviceCopier.List(name: "Nina", trackIDs: [try id(shelf, "Phare")]),
        ]
        card.options.playlists = .hiby
        for _ in 1...2 {
            #expect(try await card.sync(lists: lists).playlists == 2)
            #expect(card.hibyPlaylists == ["Nina (2).m3u", "Nina.m3u", "Été - hiver.m3u"] && !card.files.contains { $0.contains(".m3u") })
        }
        let list = folder.appending(path: "Été - hiver.m3u"), data = try Data(contentsOf: list)
        let lines = ["#EXTM3U", "..\\Music\\Nina\\Marée\\02 - Écume.mp3", "..\\Music\\AC-DC\\Fin\\01 - Où.mp3", ""]
        #expect(data == Data([0xEF, 0xBB, 0xBF] + lines.joined(separator: "\r\n").precomposedStringWithCanonicalMapping.utf8))
        #expect(try M3U(contentsOf: list).entries.allSatisfy { TrackFiles.exists($0.url) })

        // Revenir au M3U8 en faisant le ménage : seules nos playlists quittent le dossier.
        (card.options.playlists, card.options.removesOthers) = (.m3u8, true)
        try await card.sync(lists: lists)
        #expect(card.hibyPlaylists == ["Nina.m3u"] && card.files.count { $0.hasSuffix(".m3u8") } == 2)
        #expect(try Data(contentsOf: mine) == Data("à moi".utf8))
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
        let precious = shelf.root.appending(path: "précieux.txt"), list = shelf.root.appending(path: "liste.m3u")
        for file in [precious, list] { try Data("à moi".utf8).write(to: file) }
        // Le carnet désigne un vrai morceau de la carte, mais son chemin mène ailleurs.
        let real = "Nina/Marée/02 - Écume.mp3"
        let size = try Data(contentsOf: card.folder.appending(path: real)).count
        var forged = DeviceCopier.Manifest()
        forged.files[FileLayout.key(real)] = .init(
            id: UUID(), path: "../../précieux.txt", sourceSize: size, sourceModified: .now, usesOldTags: false, size: size
        )
        forged.playlists = ["../../liste.m3u", "playlist_data/../../liste.m3u", "../liste.m3u"]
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

    @Test("Le sans perte part en AAC avec ses tags, le reste tel quel, et les originaux ne bougent pas")
    func converting() async throws {
        let shelf = try Shelf()
        let sources = ["son.flac", "son.wav", "son.aiff", "sans-perte.m4a"]
        for (index, fixture) in sources.enumerated() {
            let tags: [TagField: String] = [.title: "Écume \(index)", .artist: "Nina", .album: "Marée", .trackNumber: "\(index + 1)", .rating: "4"]
            try shelf.file(fixture, tags, from: fixture)
        }
        try shelf.file("a.m4a", [.title: "Déjà", .artist: "Nina", .album: "Marée"], from: "son.m4a")
        try shelf.file("b.mp3", [.title: "Ancien", .artist: "Nina", .album: "Marée"])
        _ = await shelf.loadMusic()
        let cover = ArtworkVault.shared.store(try OnlineTests.cover)
        shelf.library.edit(shelf.library.tracks.map(\.id), named: "Pochette") { $0.artworks = [cover] }
        await shelf.library.save()
        let before = try sources.map { try Data(contentsOf: shelf.music.appending(path: $0)) }

        let card = Card(shelf)
        card.options.bitrate = 128
        let plan = try await card.copier.plan(card.items())
        #expect(plan.copies.count { $0.isConverted } == 4 && plan.copies.allSatisfy { $0.size > 0 })
        let list = DeviceCopier.List(name: "Toutes", trackIDs: shelf.library.tracks.map(\.id))
        let outcome = try await card.sync(lists: [list])
        #expect(outcome.copied == 6 && outcome.failures.isEmpty && outcome.interruption == nil)
        #expect(card.files == [
            "Nina/Marée/01 - Écume 0.m4a", "Nina/Marée/02 - Écume 1.m4a", "Nina/Marée/03 - Écume 2.m4a", "Nina/Marée/04 - Écume 3.m4a",
            "Nina/Marée/Ancien.mp3", "Nina/Marée/Déjà.m4a", "Toutes.m3u8",
        ])
        for index in sources.indices {
            let source = try TagFile.read(shelf.music.appending(path: sources[index]))
            let copy = try TagFile.read(card.folder.appending(path: "Nina/Marée/0\(index + 1) - Écume \(index).m4a"))
            #expect(copy.info.format == .aac && abs(copy.info.duration - source.info.duration) < 0.15)
            #expect(copy.tags[.title] == "Écume \(index)" && copy.tags.stars == 4 && copy.tags.cover?.hash == cover.hash)
        }
        #expect(try sources.map { try Data(contentsOf: shelf.music.appending(path: $0)) } == before)
        #expect(try M3U(contentsOf: card.folder.appending(path: "Toutes.m3u8")).entries.count == 6)
        #expect(try await card.copier.plan(card.items()).isEmpty)

        // Une autre qualité refait les conversions ; sans conversion, les originaux prennent leur place.
        card.options.bitrate = 256
        #expect(try await card.copier.plan(card.items()).copies.count == 4)
        card.options.bitrate = nil
        let back = try await card.copier.plan(card.items())
        #expect(back.copies.count == 4 && back.removals.count == 3)
        try await card.sync()
        #expect(card.files.count { $0.hasSuffix(".flac") || $0.hasSuffix(".wav") || $0.hasSuffix(".aiff") } == 3)
        #expect(try TagFile.read(card.folder.appending(path: "Nina/Marée/04 - Écume 3.m4a")).info.format == .alac)
    }

    @Test("Un morceau impossible à convertir est signalé, les autres passent")
    func failedConversion() async throws {
        let shelf = try Shelf(), card = Card(shelf)
        try shelf.file("a.flac", [.title: "Bon", .artist: "Nina", .album: "Marée"], from: "son.flac")
        let broken = try shelf.file("b.flac", [.title: "Abîmé", .artist: "Nina", .album: "Marée"], from: "son.flac")
        // Les tags se lisent encore, l'audio non.
        let data = try Data(contentsOf: broken)
        try data.prefix(data.count / 3).write(to: broken)
        _ = await shelf.loadMusic()
        card.options.bitrate = 192
        let outcome = try await card.sync()
        #expect(outcome.copied + outcome.failures.count == 2 && outcome.copied >= 1 && outcome.interruption == nil)
        #expect(card.files.contains("Nina/Marée/Bon.m4a"))
    }

    @Test("La haute définition redescend à une fréquence que tout lit")
    func sampleRates() {
        let expected: [Double: Double] = [22_050: 44_100, 44_100: 44_100, 88_200: 44_100, 176_400: 44_100, 32_000: 48_000, 48_000: 48_000, 96_000: 48_000, 192_000: 48_000]
        for (source, target) in expected { #expect(AACEncoder.sampleRate(for: source) == target) }
    }

    @Test("Le son converti est le même : hauteur, volume et durée", arguments: [(96_000.0, 2), (22_050, 1), (48_000, 6)])
    func convertedSound(rate: Double, channels: UInt32) throws {
        let shelf = try Shelf()
        let source = shelf.root.appending(path: "son.wav"), result = shelf.root.appending(path: "son.m4a")
        let tags: [UInt32: AudioChannelLayoutTag] = [1: kAudioChannelLayoutTag_Mono, 2: kAudioChannelLayoutTag_Stereo, 6: kAudioChannelLayoutTag_MPEG_5_1_A]
        let layout = try #require(tags[channels].flatMap(AVAudioChannelLayout.init(layoutTag:)))
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, interleaved: false, channelLayout: layout)
        do {
            // Trois secondes d'un la à 440 Hz sur les deux premières voies.
            let file = try AVAudioFile(forWriting: source, settings: format.settings)
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate * 3)))
            buffer.frameLength = buffer.frameCapacity
            let samples = try #require(buffer.floatChannelData)
            for channel in 0..<Int(channels) {
                for frame in 0..<Int(buffer.frameLength) { samples[channel][frame] = channel < 2 ? 0.5 * sin(2 * .pi * 440 * Float(frame) / Float(rate)) : 0 }
            }
            try file.write(from: buffer)
            file.close()
        }
        try AACEncoder.convert(source, tags: AudioTags(values: [.title: ["La"]]), bitrate: 320, to: result)

        let file = try AVAudioFile(forReading: result), output = file.processingFormat
        #expect(output.channelCount == min(2, channels) && output.sampleRate == AACEncoder.sampleRate(for: rate))
        #expect(abs(Double(file.length) / output.sampleRate - 3) < 0.05)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: output, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let samples = UnsafeBufferPointer(start: try #require(buffer.floatChannelData)[0], count: Int(buffer.frameLength))
        // Au milieu, loin des bords de l'encodeur.
        let middle = samples[samples.count / 3..<samples.count * 2 / 3]
        let crossings = zip(middle, middle.dropFirst()).count { $0 < 0 && $1 >= 0 }
        #expect(abs(Double(crossings) / (Double(middle.count) / output.sampleRate) - 440) < 3)
        let peak = middle.max() ?? 0
        #expect(channels == 6 ? peak > 0.15 : abs(peak - 0.5) < 0.03)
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
        card.options.playlists = .hiby
        try await card.sync(lists: lists)
        #expect(card.hibyPlaylists == ["Toutes.m3u"] && FileStream.names(in: volume)?.contains("._playlist_data") == false)
        #expect(try M3U(contentsOf: volume.appending(path: "playlist_data/Toutes.m3u")).entries.count { TrackFiles.exists($0.url) } == 3)
        card.options.removesOthers = true
        card.options.bitrate = 128
        try shelf.file("e.flac", [.title: "Volets", .artist: "Nina", .album: "Marée", .trackNumber: "4"], from: "son.flac")
        await shelf.library.refresh()
        try await card.sync { $0.tags[.artist] == "Nina" }
        #expect(card.files == ["Nina/Marée/02 - Écume.mp3", "Nina/Marée/03 - Phare.mp3", "Nina/Marée/04 - Volets.m4a"])
        #expect(try TagFile.read(card.folder.appending(path: "Nina/Marée/04 - Volets.m4a")).info.format == .aac)
        #expect(FileStream.names(in: card.folder).map(Set.init) == [".sillon.json", "Nina"])
    }
}
