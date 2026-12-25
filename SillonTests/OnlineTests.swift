import CoreGraphics
import Foundation
import TagKit
import Testing
@testable import Sillon

@MainActor
@Suite("Compléter depuis Internet")
struct OnlineTests {
    /// Une image de 2 × 2 pixels.
    static var cover: Data {
        get throws {
            let context = try #require(CGContext(
                data: nil, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 8, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            let image = try #require(context.makeImage())
            return try #require(ArtworkLoader.encode(image, as: .png))
        }
    }

    private func server(cover: Data? = nil) -> FakeServer {
        FakeServer([("ws/2/release?", 200, FakeServer.search), ("ws/2/release/", 200, FakeServer.release)] + (cover.map { [("release-group/groupe/front", 200, $0)] } ?? []))
    }

    @Test("La recherche protège les caractères spéciaux et range les éditions")
    func searching() async throws {
        let server = server()
        let albums = try await server.catalog.search(artist: "AC/DC", album: "Back + NOT (live)", trackCount: 3)
        // Le bon nombre de pistes, puis la plus ancienne.
        #expect(albums.map(\.id) == ["origine", "reedition", "coffret"])
        #expect(albums.map(\.summary) == ["1998-03-02", "2015 · FR · CD · réédition", "1990 · 2 × CD"])
        let query = try #require(server.urls.first.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems?.first?.value })
        #expect(query == #"+release:(back \+ not \(live\)) +artist:(ac\/dc) tracks:3 status:official"#)
        #expect(server.urls.first?.absoluteString.contains("+") == false)
        await #expect(throws: AlbumCatalog.Failure.emptySearch) { try await server.catalog.search(artist: " ", album: "", trackCount: 1) }
    }

    @Test("Un refus passager est réessayé, un refus durable se dit")
    func retrying() async throws {
        let patient = FakeServer([("release?", 503, Data()), ("release?", 503, Data()), ("release?", 200, FakeServer.search)])
        #expect(try await patient.catalog.search(artist: "Nina", album: "", trackCount: 3).count == 3)
        #expect(patient.urls.count == 3)
        await #expect(throws: AlbumCatalog.Failure.busy) {
            try await FakeServer([("release?", 503, Data())]).catalog.search(artist: "Nina", album: "", trackCount: 3)
        }
        await #expect(throws: AlbumCatalog.Failure.unexpected(400)) {
            try await FakeServer([("release?", 400, Data())]).catalog.search(artist: "Nina", album: "", trackCount: 3)
        }
        let offline = AlbumCatalog(pause: .zero) { _ in throw URLError(.notConnectedToInternet) }
        await #expect(throws: AlbumCatalog.Failure.offline) { try await offline.search(artist: "Nina", album: "", trackCount: 3) }
    }

    @Test("Les requêtes restent espacées, même lancées ensemble")
    func pacing() async throws {
        let server = server()
        let catalog = AlbumCatalog(pause: .milliseconds(120)) { try server.answer($0) }
        let start = ContinuousClock.now
        async let first = catalog.search(artist: "a", album: "", trackCount: 1)
        async let second = catalog.search(artist: "b", album: "", trackCount: 1)
        async let third = catalog.search(artist: "c", album: "", trackCount: 1)
        _ = try await (first, second, third)
        #expect(ContinuousClock.now - start >= .milliseconds(240))
    }

    @Test("Des fichiers sans tags sont reconnus et remplis, sans rien écrire")
    func untagged() async throws {
        let shelf = try Shelf()
        for name in ["Piste 03", "Piste 01", "Piste 02"] { try shelf.file("1998 - Marée haute/\(name).mp3") }
        _ = await shelf.loadMusic()
        let completion = AlbumCompletion(tracks: shelf.library.tracks, catalog: server(cover: try Self.cover).catalog)
        #expect(completion.album == "Marée haute" && completion.artist.isEmpty)
        // Les fichiers d'essai durent une seconde : on ne garde que les numéros.
        completion.search()
        await completion.work?.value
        #expect(completion.choice == "origine" && completion.failure == nil && completion.cover?.width == 2)
        completion.pairs = Dictionary(uniqueKeysWithValues: shelf.library.tracks.map { ($0.id, "t\($0.row.fileName.dropLast(4).suffix(1))") })
        // Ce qui vaut pour tout l'album ne se répète pas morceau par morceau.
        #expect(completion.preview.shared.map(\.after).contains("Marée haute"))
        #expect(completion.preview.own.values.allSatisfy { lines in !lines.contains { $0.after == "Marée haute" } })
        shelf.library.apply(completion.result, named: "Compléter")
        let tags = shelf.library.tracks.map(\.tags).sorted { $0[.trackNumber] < $1[.trackNumber] }
        #expect(tags.map { $0[.title] } == ["Le Phare", "Écume", "Les Volets"])
        #expect(tags.map { $0[.artist] } == ["Nina Orsel", "Nina Orsel & Paul Vidal", ""])
        #expect(tags.allSatisfy { $0[.album] == "Marée haute" && $0[.date] == "1998-03-02" && $0[.genre] == "Chanson Française" && $0[.trackTotal] == "3" })
        #expect(tags.allSatisfy { $0[.albumArtist] == "Nina Orsel" && $0[.publisher] == "Grand Large" && $0[.discNumber].isEmpty && $0.cover != nil })
        #expect(tags[0][.isrc] == "FR123")
        let file = try #require(shelf.library.tracks.first).saved.url
        #expect(try TagFile.read(file).tags.isEmpty)
        shelf.endEvent()
        shelf.undo.undo()
        #expect(shelf.library.dirtyCount == 0)
    }

    @Test("Choisir une édition pendant une nouvelle recherche arrête la recherche")
    func choosingWhileSearching() async throws {
        let shelf = try Shelf()
        try shelf.file("1998 - Marée haute/Piste 01.mp3")
        _ = await shelf.loadMusic()
        let completion = AlbumCompletion(tracks: shelf.library.tracks, catalog: server().catalog)
        completion.search()
        await completion.work?.value
        completion.search()
        completion.choose("reedition")
        await completion.work?.value
        #expect(!completion.isSearching && completion.choice == "reedition" && completion.release != nil)
    }

    @Test("Ce qui est rempli reste, sauf si on demande de remplacer")
    func keeping() async throws {
        let shelf = try Shelf()
        try shelf.file("a.mp3", [.title: "Ecume", .artist: "Unknown Artist", .album: "Maree haute", .genre: "Rock", .trackNumber: "2"])
        _ = await shelf.loadMusic()
        let track = try #require(shelf.library.tracks.first)
        let completion = AlbumCompletion(tracks: [track], catalog: server().catalog)
        #expect(completion.artist.isEmpty)
        completion.search()
        await completion.work?.value
        #expect(completion.pairs == [track.id: "t2"] && completion.cover == nil && completion.coverFailure == nil)
        let filled = try #require(completion.completed(track)).tags
        #expect(filled[.title] == "Ecume" && filled[.genre] == "Rock" && filled[.artist] == "Nina Orsel & Paul Vidal" && filled[.date] == "1998-03-02")
        completion.replaces = true
        completion.parts = [.titles, .album]
        let replaced = try #require(completion.completed(track)).tags
        #expect(replaced[.title] == "Écume" && replaced[.album] == "Marée haute" && replaced[.genre] == "Rock" && replaced[.artist] == "Unknown Artist")
        completion.pairs = [:]
        #expect(completion.result.isEmpty)
    }

    @Test("Les pistes se reconnaissent au titre, au numéro et à la durée")
    func matching() {
        func online(_ id: String, _ disc: Int, _ number: Int, _ title: String, _ duration: Double) -> OnlineRelease.Track {
            .init(id: id, disc: disc, number: number, total: 9, title: title, artist: "", duration: duration, isrc: "")
        }
        let album = [
            online("a", 1, 1, "So Long", 300), online("b", 1, 2, "Blue", 240), online("c", 1, 3, "Blue (live)", 420),
            online("d", 2, 1, "Été", 200), online("e", 2, 2, "Coda", 90),
        ]
        func file(_ title: String, named name: String = "x", disc: Int = 0, number: Int = 0, lasting duration: Double) -> TrackMatcher.Candidate {
            .init(id: UUID(), title: title, fileName: name, disc: disc, number: number, duration: duration)
        }
        let files = [
            file("Blue", lasting: 421), file("Blue (Remastered 2011)", lasting: 241), file("", named: "03_nina_-_so_long", lasting: 301),
            file("", named: "Piste 01", disc: 2, lasting: 199), file("Tout autre chose", number: 2, lasting: 500),
        ]
        let found = TrackMatcher.match(files, with: album)
        #expect(files.map { found[$0.id] } == ["c", "b", "a", "d", nil])
    }

    @Test("Une sélection se découpe en albums, et le dossier donne une piste")
    func grouping() async throws {
        let shelf = try Shelf()
        try shelf.file("A/1.mp3", [.album: "Best of", .artist: "Nina", .trackNumber: "2"])
        try shelf.file("A/2.mp3", [.album: "Best of", .artist: "Paul", .trackNumber: "1"])
        try shelf.file("B/1.mp3", [.album: "Best of", .artist: "Léo"])
        try shelf.file("Nina Orsel - Marée haute (1998)/1.mp3")
        for name in ["01 - Paul Verneuil - La Gare", "02 - Paul Verneuil - Aux abris"] { try shelf.file("Vrac/\(name).mp3") }
        _ = await shelf.loadMusic()
        let albums = AlbumCompletion.albums(in: shelf.library.tracks)
        #expect(albums.map(\.count) == [2, 1, 1, 2])
        #expect(albums[0].map(\.row.trackNumber) == [1, 2])
        #expect(AlbumCompletion.guess(for: albums[2]) == ("Nina Orsel", "Marée haute"))
        #expect(AlbumCompletion.guess(for: albums[3]) == ("Paul Verneuil", "Vrac"))
        #expect(["Piste 01", "track 3", "AudioTrack 12", "Unknown Album"].allSatisfy(Placeholder.matches))
        #expect(!["Track", "Titre 5", "Piste noire"].contains(where: Placeholder.matches))
    }
}
