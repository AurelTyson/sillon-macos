import AVFAudio
import Foundation
import ShazamKit
import Synchronization
import TagKit
import Testing
@testable import Sillon

@MainActor
@Suite("Reconnaître avec Shazam")
struct RecognitionTests {
    private nonisolated static let recording = Data("""
        {"recordings": [{"title": "Le Phare", "length": 180000, "first-release-date": "1998-01-05", "isrcs": ["FR123"],
          "artist-credit": [{"name": "Nina Orsel"}], "releases": [
            {"title": "Été 98", "status": "Official", "date": "1997", "track-count": 40, "artist-credit": [{"name": "Various Artists"}],
             "release-group": {"primary-type": "Album", "secondary-types": ["Compilation"]}, "media": [{"position": 2, "track-count": 20, "track-offset": 6}]},
            {"title": "Le Phare", "status": "Official", "date": "1998-01-05", "track-count": 2, "release-group": {"primary-type": "Single"},
             "media": [{"position": 1, "track-count": 2, "track-offset": 0}]},
            {"title": "Marée haute", "status": "Official", "date": "2015", "track-count": 3, "release-group": {"primary-type": "Album"}},
            {"title": "Marée haute", "status": "Official", "date": "1998-03-02", "track-count": 3, "release-group": {"primary-type": "Album"},
             "media": [{"position": 1, "track-count": 3, "track-offset": 0}]}
          ]}]}
        """.utf8)
    private nonisolated static let nothing = Data(#"{"recordings": []}"#.utf8)
    private nonisolated static let heard = OnlineSong(title: "Le Phare", artist: "Nina Orsel", isrc: "FR-12-3")

    private func song(knownAlbum: String) async throws -> OnlineSong? {
        try await FakeServer([("recording?", 200, Self.recording)]).catalog.song(Self.heard, duration: 180, knownAlbum: knownAlbum)
    }

    private func run(_ recognition: TrackRecognition) async {
        recognition.start()
        await recognition.work?.value
    }

    @Test("Un morceau reconnu va dans son album d'origine, ou dans celui qu'on lui connaît")
    func choosingAlbum() async throws {
        #expect(try await song(knownAlbum: "") == OnlineSong(
            title: "Le Phare", artist: "Nina Orsel", isrc: "FR123", album: "Marée haute", albumArtist: "Nina Orsel", date: "1998-03-02", number: 1, total: 3
        ))
        // La date est celle de l'enregistrement, pas de la compilation.
        #expect(try await song(knownAlbum: "Ete 98") == OnlineSong(
            title: "Le Phare", artist: "Nina Orsel", isrc: "FR123", album: "Été 98", albumArtist: "Various Artists", date: "1998-01-05", number: 7, total: 20, disc: 2
        ))
    }

    @Test("Sans code ISRC connu, le titre, l'artiste et la durée retrouvent le morceau")
    func searchingByName() async throws {
        let recordings = Data("""
            {"recordings": [
              {"title": "Autre chose", "length": 200000, "artist-credit": [{"name": "Nina Orsel"}]},
              {"title": "Le Phare", "length": 200000, "artist-credit": [{"name": "Les Imitateurs"}]},
              {"title": "Le Phare (live)", "length": 320000, "artist-credit": [{"name": "Nina Orsel"}]},
              {"title": "Le Phare", "length": 201000, "first-release-date": "1998", "artist-credit": [{"name": "Nina Orsel"}]}
            ]}
            """.utf8)
        let server = FakeServer([("isrc", 200, Self.nothing), ("artist", 200, recordings)])
        let found = try await server.catalog.song(Self.heard, duration: 200, knownAlbum: "")
        #expect(found == OnlineSong(title: "Le Phare", artist: "Nina Orsel", date: "1998"))
        #expect(server.urls.count == 2 && server.urls[0].absoluteString.contains("isrc:FR123"))
        let unlisted = FakeServer([("recording?", 200, Self.nothing)])
        #expect(try await unlisted.catalog.song(Self.heard, duration: 200, knownAlbum: "") == nil)
    }

    @Test("Chaque morceau dit ce que l'écoute a donné, et un échec se rejoue")
    func listening() async throws {
        let shelf = try Shelf()
        for name in ["connu", "inconnu", "coupure"] { try shelf.file("\(name).mp3") }
        _ = await shelf.loadMusic()
        let isOnline = Mutex(false)
        let recognition = TrackRecognition(tracks: shelf.library.tracks, catalog: FakeServer([("recording?", 200, Self.recording)]).catalog) { file in
            switch file.deletingPathExtension().lastPathComponent {
            case "connu": return Self.heard
            case "coupure" where !isOnline.withLock(\.self): throw SongListener.Failure.offline
            default: return nil
            }
        }
        func status(_ name: String) throws -> TrackRecognition.Status? {
            recognition.statuses[try #require(recognition.tracks.first { $0.row.fileName == "\(name).mp3" }).id]
        }
        await run(recognition)
        #expect(!recognition.isRunning && recognition.listenedCount == 3 && recognition.recognizedCount == 1 && recognition.hasFailures)
        #expect(try status("inconnu") == .unknown)
        #expect(try status("coupure") == .failed("Pas de connexion à Internet."))
        isOnline.withLock { $0 = true }
        await run(recognition)
        #expect(!recognition.hasFailures)
        #expect(try status("coupure") == .unknown)

        #expect(recognition.result.count == 1)
        shelf.library.apply(recognition.result, named: "Reconnaître")
        let tags = try #require(shelf.library.tracks.first { $0.row.fileName == "connu.mp3" }).tags
        #expect(tags[.title] == "Le Phare" && tags[.album] == "Marée haute" && tags[.trackNumber] == "1" && tags[.date] == "1998-03-02" && tags[.isrc] == "FR-12-3")
        #expect(tags[.discNumber].isEmpty)
        recognition.excluded = Set(recognition.tracks.map(\.id))
        #expect(recognition.result.isEmpty)
    }

    @Test("Shazam suffit à remplir les tags, et une pochette ne se télécharge qu'une fois")
    func fillingFromShazam() async throws {
        let shelf = try Shelf()
        for name in ["a", "b"] { try shelf.file("\(name).mp3") }
        _ = await shelf.loadMusic()
        let server = FakeServer([]), downloads = Mutex(0)
        let link = try #require(URL(string: "https://example.com/pochette.jpg"))
        let recognition = TrackRecognition(tracks: shelf.library.tracks, catalog: server.catalog) { _ in
            var song = OnlineSong(title: "Le Phare", artist: "Nina Orsel", isrc: "FR123", album: "Marée haute", composer: "Paul Vidal", genre: "Pop", date: "1998-03-02")
            (song.number, song.coverURL) = (4, link)
            return song
        } download: { _ in
            downloads.withLock { $0 += 1 }
            return CaptureScenario.demoCover
        }
        await run(recognition)
        #expect(server.urls.isEmpty && downloads.withLock(\.self) == 1)
        #expect(recognition.recognizedCount == 2 && recognition.result.count == 2)
        for track in recognition.tracks {
            let tags = try #require(recognition.completed(track)).tags
            #expect(tags[.title] == "Le Phare" && tags[.artist] == "Nina Orsel" && tags[.album] == "Marée haute" && tags[.trackNumber] == "4")
            #expect(tags[.composer] == "Paul Vidal" && tags[.genre] == "Pop" && tags[.date] == "1998-03-02" && tags[.isrc] == "FR123")
            #expect(tags.artworks.count == 1 && tags.artworks.first?.kind == .frontCover)
        }
        shelf.library.apply(recognition.result, named: "Reconnaître")
        await shelf.library.save()
        let file = shelf.music.appending(path: "a.mp3"), written = try TagFile.read(file).tags
        #expect(written[.title] == "Le Phare" && written[.album] == "Marée haute" && written[.genre] == "Pop" && written[.composer] == "Paul Vidal")
        #expect(try TagFile.artworkData(#require(written.artworks.first), in: file) == CaptureScenario.demoCover)
    }

    @Test("Sans MusicBrainz ni pochette, ce que dit Shazam remplit quand même le reste")
    func fillingWithoutHelp() async throws {
        let shelf = try Shelf()
        try shelf.file("a.mp3")
        _ = await shelf.loadMusic()
        let track = try #require(shelf.library.tracks.first)
        let server = FakeServer([("recording?", 400, Data())])
        let recognition = TrackRecognition(tracks: [track], catalog: server.catalog) { _ in
            var song = Self.heard
            song.coverURL = URL(string: "https://example.com/pochette.jpg")
            return song
        } download: { _ in throw URLError(.timedOut) }
        await run(recognition)
        #expect(!server.urls.isEmpty && !recognition.hasFailures)
        let tags = try #require(recognition.completed(track)).tags
        #expect(tags[.title] == "Le Phare" && tags[.artist] == "Nina Orsel" && tags[.album].isEmpty && tags.artworks.isEmpty)
    }

    @Test("Arrêter laisse à écouter ce qui ne l'a pas été")
    func stopping() async throws {
        let shelf = try Shelf()
        for index in 1...6 { try shelf.file("\(index).mp3") }
        _ = await shelf.loadMusic()
        let recognition = TrackRecognition(tracks: shelf.library.tracks, catalog: FakeServer([]).catalog) { _ in
            try await Task.sleep(for: .seconds(60))
            return nil
        }
        recognition.start()
        recognition.stop()
        await recognition.work?.value
        #expect(!recognition.isRunning && recognition.listenedCount == 0)
        #expect(recognition.statuses.values.allSatisfy { $0 == .waiting })
    }

    @Test("Arrêter n'attend pas la fin d'une pochette qui tarde", .timeLimit(.minutes(1)))
    func stoppingDownload() async throws {
        let shelf = try Shelf()
        try shelf.file("a.mp3")
        _ = await shelf.loadMusic()
        let (started, signal) = AsyncStream.makeStream(of: Void.self)
        let recognition = TrackRecognition(tracks: shelf.library.tracks, catalog: FakeServer([]).catalog) { _ in
            OnlineSong(title: "Le Phare", artist: "Nina Orsel", album: "Marée haute", coverURL: URL(string: "https://example.com/pochette.jpg"))
        } download: { _ in
            signal.yield()
            try await Task.sleep(for: .seconds(300))
            return Data()
        }
        recognition.start()
        for await _ in started { break }
        recognition.stop()
        await recognition.work?.value
        #expect(!recognition.isRunning && recognition.statuses.values.allSatisfy { $0 == .waiting })
    }

    @Test("Avec « Ce qui manque », un album déjà rempli garde ses numéros")
    func keepingAlbum() async throws {
        let shelf = try Shelf()
        try shelf.file("a.mp3", [.title: "Track 01", .album: "Mes préférés"])
        _ = await shelf.loadMusic()
        let track = try #require(shelf.library.tracks.first)
        let recognition = TrackRecognition(tracks: [track], catalog: FakeServer([("recording?", 200, Self.recording)]).catalog) { _ in Self.heard }
        recognition.replaces = false
        await run(recognition)
        let filled = try #require(recognition.completed(track)).tags
        #expect(filled[.title] == "Le Phare" && filled[.artist] == "Nina Orsel" && filled[.album] == "Mes préférés")
        #expect(filled[.trackNumber].isEmpty && filled[.albumArtist].isEmpty)
        recognition.replaces = true
        let replaced = try #require(recognition.completed(track)).tags
        #expect(replaced[.album] == "Marée haute" && replaced[.trackNumber] == "1" && replaced[.albumArtist] == "Nina Orsel")
        recognition.parts = [.titles]
        #expect(recognition.completed(track)?.tags[.album] == "Mes préférés")
    }

    @Test("Shazam remplace ce qui est déjà rempli, et rien ne reste de l'ancien album")
    func replacingEverything() async throws {
        let shelf = try Shelf()
        try shelf.file("a.mp3", [
            .title: "Nina Orsel - Le Phare (Official Video)", .artist: "NinaOrselTV", .album: "Mes préférés", .albumArtist: "Divers", .genre: "Vidéo",
            .trackNumber: "12", .trackTotal: "40", .discNumber: "2", .discTotal: "3", .date: "2020", .comment: "À garder",
        ])
        _ = await shelf.loadMusic()
        let track = try #require(shelf.library.tracks.first)
        let recognition = TrackRecognition(tracks: [track], catalog: FakeServer([]).catalog) { _ in
            OnlineSong(title: "Le Phare", artist: "Nina Orsel", album: "Marée haute", genre: "Pop", date: "1998-03-02", number: 4)
        }
        await run(recognition)
        shelf.library.apply(recognition.result, named: "Reconnaître")
        await shelf.library.save()
        let written = try TagFile.read(shelf.music.appending(path: "a.mp3")).tags
        #expect(written[.title] == "Le Phare" && written[.artist] == "Nina Orsel" && written[.album] == "Marée haute" && written[.trackNumber] == "4")
        #expect(written[.genre] == "Pop" && written[.date] == "1998-03-02" && written[.comment] == "À garder")
        #expect([.albumArtist, .trackTotal, .discNumber, .discTotal].allSatisfy { written[$0].isEmpty })

        recognition.parts = [.titles, .album]
        let partial = try #require(recognition.completed(track)).tags
        #expect(partial[.title] == "Le Phare" && partial[.albumArtist] == "Divers" && partial[.trackTotal] == "40")
    }

    @Test("Le même album garde ce que Shazam n'en dit pas")
    func keepingAlbumDetails() async throws {
        let shelf = try Shelf()
        try shelf.file("a.mp3", [.title: "phare", .album: "maree haute", .albumArtist: "Nina Orsel", .trackNumber: "3", .trackTotal: "11"])
        _ = await shelf.loadMusic()
        let track = try #require(shelf.library.tracks.first)
        let recognition = TrackRecognition(tracks: [track], catalog: FakeServer([]).catalog) { _ in
            OnlineSong(title: "Le Phare", artist: "Nina Orsel", album: "Marée haute", number: 4)
        }
        await run(recognition)
        let tags = try #require(recognition.completed(track)).tags
        #expect(tags[.title] == "Le Phare" && tags[.album] == "Marée haute" && tags[.albumArtist] == "Nina Orsel")
        #expect(tags[.trackNumber] == "4" && tags[.trackTotal] == "11")
    }

    @Test("Un extrait devient une empreinte de douze secondes au plus, quel que soit le format")
    func signatures() throws {
        let folder = URL.temporaryDirectory.appending(path: "sillon-son-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (rate, channels, seconds) in [(44_100.0, 2, 20.0), (96_000, 1, 5)] as [(Double, AVAudioChannelCount, Double)] {
            let file = folder.appending(path: "\(Int(rate)).wav")
            let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels))
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate * seconds)))
            buffer.frameLength = buffer.frameCapacity
            for channel in 0..<Int(channels) {
                guard let samples = buffer.floatChannelData?[channel] else { continue }
                for frame in 0..<Int(buffer.frameLength) { samples[frame] = sin(Float(frame) * 0.05) * 0.4 }
            }
            let output = try AVAudioFile(forWriting: file, settings: format.settings)
            try output.write(from: buffer)
            output.close()
            let signature = try SongListener.signature(of: AVAudioFile(forReading: file), from: seconds > 12 ? 7 : 0)
            #expect(abs(signature.duration - min(seconds, 12)) < 0.2)
        }
    }

    @Test("Un fichier trop court ou illisible se dit, sans rien envoyer")
    func unusable() async throws {
        let shelf = try Shelf()
        let short = try shelf.file("court.mp3")
        await #expect(throws: SongListener.Failure.tooShort) { try await SongListener.listen(to: short) }
        await #expect(throws: SongListener.Failure.unreadable) { try await SongListener.listen(to: shelf.music.appending(path: "absent.mp3")) }
        let buried = NSError(domain: "Shazam", code: 202, userInfo: [NSUnderlyingErrorKey: URLError(.notConnectedToInternet) as NSError])
        #expect(SongListener.isOffline(buried) && !SongListener.isOffline(NSError(domain: "Shazam", code: 202)))
        // Un service trop lent n'est pas une coupure.
        #expect(!SongListener.isOffline(URLError(.timedOut)))
    }

    @Test("Un résultat de Shazam donne de quoi remplir les tags, et rien sans titre")
    func mediaItems() {
        let link = URL(string: "https://music.apple.com/fr/album/1"), cover = URL(string: "https://example.com/800x800.jpg")
        let item = SHMediaItem(properties: [
            .title: "Le Phare", .artist: "Nina Orsel", .ISRC: "FR123", .genres: ["Musique", "Pop"], .appleMusicURL: link as Any, .artworkURL: cover as Any,
        ])
        #expect(OnlineSong(item) == OnlineSong(title: "Le Phare", artist: "Nina Orsel", isrc: "FR123", genre: "Pop", link: link, coverURL: cover))
        #expect(OnlineSong(SHMediaItem(properties: [.artist: "Nina Orsel"])) == nil)
        #expect(OnlineSong.genre(["Music", "Dance"]) == "Dance" && OnlineSong.genre(["Musique"]).isEmpty)
        #expect(OnlineSong.albumTitle("Le Phare - Single") == "Le Phare" && OnlineSong.albumTitle("Marée haute - EP") == "Marée haute")
        #expect(OnlineSong.albumTitle("Single - Le Phare") == "Single - Le Phare")
    }
}
