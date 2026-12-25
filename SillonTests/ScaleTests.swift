import Foundation
import TagKit
import Testing
@testable import Sillon

@MainActor
@Suite("Grande bibliothèque")
struct ScaleTests {
    static func tracks(_ count: Int) -> [Track] {
        (0..<count).map { index in
            var tags = AudioTags()
            tags[.title] = "Morceau n° \(index) d’été"
            tags[.artist] = "Artiste \(index / 40)"
            tags[.album] = "Album \(index / 12)"
            tags[.trackNumber] = "\(index % 12 + 1)"
            tags[.genre] = ["Rock", "Jazz", "Pop"][index % 3]
            let url = URL(filePath: "/Musique/Artiste \(index / 40)/\(index).mp3")
            var info = AudioInfo(format: .mp3)
            info.duration = 200
            return Track(snapshot: Snapshot(url: url, tags: tags), info: info, fileSize: 1, modified: .now, added: .now)
        }
    }

    @Test("Vingt mille morceaux se trient, se cherchent et se regroupent vite")
    func browsing() async throws {
        let folder = URL.temporaryDirectory.appending(path: "sillon-echelle-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = LibraryArchive(tracks: Self.tracks(20_000).map {
            .init(id: $0.id, snapshot: $0.saved, info: $0.info, fileSize: 1, modified: $0.modified, added: $0.added)
        })
        try await LibraryStorage(folder: folder).save(archive, version: 1)
        let clock = ContinuousClock()
        let library = Library(folder: folder)
        let loading = await clock.measure { await library.load() }
        let browser = Browser(library: library)
        let sorting = clock.measure { browser.update() }
        let searching = clock.measure { browser.search = "ete 1999" }
        let clearing = clock.measure { browser.search = "" }
        let grouping = clock.measure { browser.section = .albums }
        let ids = [library.tracks[0].id]
        let typing = clock.measure { for text in 0..<20 { library.type(ids, key: "t") { $0.tags[.title] = "\(text)" } } }
        print("ÉCHELLE lecture \(loading) tri \(sorting) recherche \(searching) retour \(clearing) albums \(grouping) 20 frappes \(typing)")
        #expect(browser.groups.count == Set(library.tracks.map(\.row.albumKey)).count)
        // Large, pour ne pas dépendre de la machine : il s'agit d'attraper un algorithme quadratique.
        #expect(sorting < .seconds(3))
        #expect(typing < .seconds(1))
    }
}
