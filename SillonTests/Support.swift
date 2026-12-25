import Foundation
import Synchronization
import TagKit
import Testing
@testable import Sillon

/// Un dossier de musique jetable, avec sa bibliothèque.
@MainActor
final class Shelf {
    let root: URL
    let music: URL
    let library: Library
    let undo = UndoManager()

    init() throws {
        root = URL.temporaryDirectory.appending(path: "sillon-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        music = root.appending(path: "Musique", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
        library = Library(folder: root.appending(path: "Bibliothèque"))
        library.undoManager = undo
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    /// Dépose un MP3 d'essai portant les tags voulus, ou l'extrait du moteur nommé `fixture`.
    @discardableResult
    func file(_ name: String, _ tags: [TagField: String] = [:], from fixture: String? = nil) throws -> URL {
        let fixtures = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "TagKit/Tests/TagKitTests/Fixtures")
        let source = try fixture.map { fixtures.appending(path: $0) } ?? #require(
            FileManager.default.contentsOfDirectory(at: fixtures, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "mp3" }.min { $0.path < $1.path }
        )
        let url = music.appending(path: name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: source, to: url)
        var values = AudioTags()
        for (field, value) in tags { values[field] = value }
        try TagFile.write(values, to: url, options: WriteOptions())
        return url
    }

    func loadMusic() async -> [UUID] {
        await library.load()
        return await library.add([music])
    }

    /// Ferme l'étape d'annulation en cours, comme le ferait la fin d'un clic.
    func endEvent() { while undo.groupingLevel > 0 { undo.endUndoGrouping() } }
}

/// Un faux MusicBrainz : il répond ce qu'on lui a donné, et garde ce qu'on lui a demandé.
nonisolated final class FakeServer: Sendable {
    private let state: Mutex<(answers: [(match: String, status: Int, body: Data)], urls: [URL])>

    init(_ answers: [(match: String, status: Int, body: Data)]) { state = Mutex((answers, [])) }

    var urls: [URL] { state.withLock { $0.urls } }

    /// Chaque réponse sert une fois, sauf la dernière de son genre.
    func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
        let url = try #require(request.url)
        let found = state.withLock { state -> (status: Int, body: Data) in
            state.urls.append(url)
            let matches = state.answers.indices.filter { url.absoluteString.contains(state.answers[$0].match) }
            guard let first = matches.first else { return (404, Data()) }
            let answer = state.answers[first]
            if matches.count > 1 { state.answers.remove(at: first) }
            return (answer.status, answer.body)
        }
        return (found.body, try #require(HTTPURLResponse(url: url, statusCode: found.status, httpVersion: nil, headerFields: nil)))
    }

    var catalog: AlbumCatalog { AlbumCatalog(pause: .zero) { [self] in try answer($0) } }

    static let search = Data("""
        {"count": 2, "releases": [
          {"id": "reedition", "title": "Marée haute", "date": "2015", "country": "FR", "track-count": 3, "artist-credit": [{"name": "Nina Orsel"}], \
        "media": [{"format": "CD", "track-count": 3}], "disambiguation": "réédition"},
          {"id": "origine", "title": "Marée haute", "date": "1998-03-02", "track-count": 3, "label-info": [{"label": null, "catalog-number": null}], \
        "artist-credit": [{"name": "Nina Orsel"}], "media": [{"format": null, "track-count": 3}]},
          {"id": "coffret", "title": "Marée haute", "date": "1990", "track-count": 9, "media": [{"format": "CD"}, {"format": "CD"}]}
        ]}
        """.utf8)

    static let release = Data("""
        {"id": "origine", "title": "Marée haute", "date": "2015", "barcode": "", "artist-credit": [{"name": "Nina Orsel"}],
         "label-info": [{"label": {"name": "Grand Large"}, "catalog-number": "GL 12"}],
         "release-group": {"id": "groupe", "first-release-date": "1998-03-02", "genres": [{"name": "pop", "count": 2}, {"name": "chanson française", "count": 7}]},
         "media": [{"position": 1, "format": "CD", "track-count": 3, "tracks": [
           {"id": "t1", "position": 1, "title": "Le Phare", "length": 180000, "artist-credit": [{"name": "Nina Orsel"}], "recording": {"isrcs": ["FR123"]}},
           {"id": "t2", "position": 2, "title": "Écume", "length": 200000, "artist-credit": [{"name": "Nina Orsel", "joinphrase": " & "}, {"name": "Paul Vidal"}]},
           {"id": "t3", "position": 3, "title": "Les Volets", "length": null}
         ]}]}
        """.utf8)
}
