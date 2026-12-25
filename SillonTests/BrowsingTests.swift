import Foundation
import TagKit
import Testing
@testable import Sillon

@MainActor
@Suite("Navigation, playlists et export")
struct BrowsingTests {
    private func shelf() async throws -> (Shelf, Browser) {
        let shelf = try Shelf()
        try shelf.file("1.mp3", [.title: "Écume", .artist: "Nina", .album: "Marée", .trackNumber: "2", .genre: "Pop; Folk", .rating: "5"])
        try shelf.file("2.mp3", [.title: "Phare", .artist: "Nina", .album: "Marée", .trackNumber: "10", .genre: "Pop", .date: "2021"])
        try shelf.file("3.mp3", [.title: "ecume", .artist: "nina"])
        _ = await shelf.loadMusic()
        let browser = Browser(library: shelf.library)
        browser.update()
        return (shelf, browser)
    }

    @Test("Les pistes se trient par numéro, pas par texte")
    func albumOrder() async throws {
        let (_, browser) = try await shelf()
        browser.section = .album(AlbumKey(title: "Marée", artist: "Nina"))
        #expect(browser.rows.map(\.title) == ["Écume", "Phare"])
    }

    @Test("La recherche ignore accents, casse et ordre des mots")
    func search() async throws {
        let (_, browser) = try await shelf()
        browser.search = "NINA ecu"
        #expect(Set(browser.rows.map(\.fileName)) == ["1.mp3", "3.mp3"])
    }

    @Test("Les doublons se reconnaissent malgré la casse et les accents")
    func duplicates() async throws {
        let (_, browser) = try await shelf()
        #expect(browser.duplicateCount == 2)
        browser.section = .duplicates
        #expect(Set(browser.rows.map(\.fileName)) == ["1.mp3", "3.mp3"])
    }

    @Test("Un morceau à deux genres apparaît dans les deux")
    func genres() async throws {
        let (_, browser) = try await shelf()
        browser.section = .genres
        #expect(browser.groups.map(\.title) == ["Folk", "Pop"])
        #expect(browser.groups.map(\.trackIDs.count) == [1, 2])
    }

    @Test("Filtrer les morceaux incomplets")
    func incomplete() async throws {
        let (_, browser) = try await shelf()
        browser.section = .incomplete
        browser.missingFilter = [.year]
        #expect(Set(browser.rows.map(\.fileName)) == ["1.mp3", "3.mp3"])
    }

    @Test("Déplacer dans une playlist, sans jamais doubler un morceau")
    func playlistInsert() {
        let ids = (0..<4).map { _ in UUID() }
        var list = Playlist(name: "Liste")
        list.insert(ids)
        list.insert([ids[3]], at: 1)
        #expect(list.trackIDs == [ids[0], ids[3], ids[1], ids[2]])
        list.insert([ids[0], ids[0]], at: 4)
        #expect(list.trackIDs == [ids[3], ids[1], ids[2], ids[0]])
    }

    @Test("Règles d'une playlist intelligente", arguments: [
        (SmartPlaylist.Rule(subject: .genre, comparison: .contains, value: "folk"), ["1.mp3"]),
        (.init(subject: .rating, comparison: .atLeast, value: "4"), ["1.mp3"]),
        (.init(subject: .year, comparison: .equals, value: "2021"), ["2.mp3"]),
        (.init(subject: .album, comparison: .excludes, value: "marée"), ["3.mp3"]),
        (.init(subject: .cover, comparison: .absent), ["1.mp3", "2.mp3", "3.mp3"]),
    ])
    func smartRules(rule: SmartPlaylist.Rule, expected: [String]) async throws {
        let (shelf, _) = try await shelf()
        let list = SmartPlaylist(name: "Essai", rules: [rule])
        #expect(shelf.library.tracks.filter { list.matches($0) }.map(\.row.fileName).sorted() == expected)
    }

    @Test("Exporter avec copie des morceaux donne un dossier autonome")
    func exportWithFiles() async throws {
        let (shelf, _) = try await shelf()
        let target = shelf.root.appending(path: "Clé USB", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let entries = shelf.library.tracks.map { M3U.Entry(url: $0.saved.url, title: $0.row.title, artist: $0.row.artist, duration: 1) }
        let list = PlaylistExporter.List(name: "Route / nuit", entries: entries)
        let exporter = PlaylistExporter()
        // Un second export ne copie rien en double.
        for _ in 0..<2 { #expect(try await exporter.copy(list, to: target).isEmpty) }

        let written = try M3U(contentsOf: target.appending(path: exporter.fileName(for: list)))
        #expect(written.entries.count == 3)
        #expect(written.entries.map(\.url).filter { !TrackFiles.exists($0) } == [])
        #expect(try FileManager.default.contentsOfDirectory(atPath: target.path).sorted() == ["Route - nuit", "Route - nuit.m3u8"])
        let folder = target.appending(path: NamePattern.component("Route / nuit"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 3)
    }

    @Test("L'aperçu du lot ne montre que ce qui change")
    func batchPreview() async throws {
        let (shelf, _) = try await shelf()
        let snapshots = shelf.library.tracks.map { ($0.id, $0.edited) }
        let changes = await BatchRunner.preview([.set(field: .artist, value: "Nina")], on: snapshots)
        #expect(changes.map(\.title) == ["ecume"])
        #expect(changes.first?.lines.map(\.after) == ["Nina"])
    }
}
