import Foundation
import TagKit
import Testing
@testable import Sillon

@MainActor
@Suite("Statistiques")
struct StatisticsTests {
    private func browser() async throws -> Browser {
        let shelf = try Shelf()
        try shelf.file("1.mp3", [.title: "Écume", .artist: "Nina", .album: "Marée", .genre: "Pop; Folk", .date: "1987", .rating: "5"])
        try shelf.file("2.mp3", [.title: "Phare", .artist: "Nina", .album: "Marée", .genre: "Pop", .date: "2004-05-01"])
        try shelf.file("3.flac", [.title: "Digue", .artist: "Omar", .album: "Quai"], from: "son.flac")
        _ = await shelf.loadMusic()
        let browser = Browser(library: shelf.library)
        browser.section = .statistics
        return browser
    }

    private func counts(_ bars: [Statistics.Bar]) -> [String] { bars.map { "\($0.label) \($0.count)" } }

    @Test("Chaque morceau est compté là où il faut")
    func counting() async throws {
        let statistics = try await browser().statistics
        #expect(statistics.trackCount == 3 && statistics.albumCount == 2 && statistics.artistCount == 2)
        #expect(statistics.duration > 0 && statistics.fileSize > 0)
        #expect(counts(statistics.genres) == ["Pop 2", "Folk 1", "Sans genre 1"])
        #expect(counts(statistics.artists) == ["Nina 2", "Omar 1"])
        // Les années 1990, vides, gardent leur place sur l'axe du temps.
        #expect(counts(statistics.decades) == ["1980 1", "1990 0", "2000 1", "Sans année 1"])
        #expect(counts(statistics.formats) == ["MP3 2", "FLAC 1"])
        #expect(counts(statistics.ratings) == ["★★★★★ 1", "Jamais notés 2"])
        #expect(statistics.qualities.first?.label == "Sans perte" && statistics.qualities.reduce(0) { $0 + $1.count } == 3)
    }

    @Test("Une barre ouvre exactement les morceaux qu'elle compte, puis on revient")
    func opening() async throws {
        let browser = try await browser()
        let statistics = browser.statistics
        for bar in statistics.decades + statistics.formats + statistics.ratings + statistics.qualities + statistics.genres {
            guard case .facet(let facet) = bar.target else { continue }
            browser.open(.facet(facet))
            #expect(browser.rowIDs.count == bar.count, "\(bar.label)")
            #expect(browser.parent == .statistics)
            browser.goBack()
            #expect(browser.section == .statistics && browser.parent == nil)
        }
        for bar in statistics.missing {
            guard case .missing(let info) = bar.target else { continue }
            browser.missingFilter = [info]
            browser.section = .incomplete
            #expect(browser.rowIDs.count == bar.count, "\(bar.label)")
        }
    }

    @Test("Les chiffres suivent la recherche et les modifications")
    func following() async throws {
        let browser = try await browser()
        browser.search = "nina"
        #expect(browser.statistics.trackCount == 2)
        browser.search = ""
        browser.library.edit(browser.library.tracks.map(\.id), named: "Genre") { $0[.genre] = "Jazz" }
        browser.update()
        #expect(counts(browser.statistics.genres) == ["Jazz 3"])
    }

    @Test("Au-delà de dix noms, le reste se regroupe")
    func grouping() async throws {
        let shelf = try Shelf()
        for index in 1...12 { try shelf.file("\(index).mp3", [.title: "T\(index)", .artist: "Artiste \(index)", .genre: "Genre \(index)"]) }
        _ = await shelf.loadMusic()
        let statistics = Statistics(shelf.library.tracks.map(\.row))
        #expect(statistics.genres.count == 10 && statistics.genres.last?.label == "3 autres genres" && statistics.genres.last?.count == 3)
        #expect(statistics.artists.last?.target == .artists)
    }
}
