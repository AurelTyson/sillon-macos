import Foundation
import MCP
import TagKit
import Testing
@testable import Sillon

@MainActor
@Suite("Assistant (MCP)")
struct AssistantTests {
    /// Une bibliothèque enregistrée par l'app, et un assistant connecté au serveur.
    private final class Session {
        let shelf: Shelf
        let client = Client(name: "essai", version: "1.0.0")
        private let server: Server

        init(_ files: [(String, [TagField: String])], online: FakeServer = FakeServer([]), prepare: (Library) -> Void = { _ in }) async throws {
            shelf = try Shelf()
            for (name, tags) in files {
                let url = try shelf.file(name, tags)
                // Une musique posée là depuis longtemps.
                try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: url.path)
            }
            _ = await shelf.loadMusic()
            prepare(shelf.library)
            await shelf.library.archiveNow()
            server = await AssistantServer.make(AssistantCatalog(folder: shelf.root.appending(path: "Bibliothèque")), online: online.catalog)
            let (near, far) = InMemoryTransport.makePair()
            try await server.start(transport: far)
            try await client.connect(transport: near)
        }

        func path(_ name: String) -> String { shelf.music.appending(path: name).standardizedFileURL.path }

        /// Le résultat structuré, ou le message d'erreur rendu à l'assistant.
        func call(_ tool: String, _ arguments: [String: Value] = [:]) async throws -> (json: [String: Value], error: String?) {
            let result = try await client.callTool(name: tool, arguments: arguments)
            return (result.structuredContent?.objectValue ?? [:], result.isError ? result.content.first?.textValue ?? "" : nil)
        }

        func search(_ arguments: [String: Value]) async throws -> [String] {
            try await call("search_library", arguments).json["tracks"]?.arrayValue?.compactMap { $0.objectValue?["path"]?.stringValue }
                .map { URL(filePath: $0).lastPathComponent } ?? []
        }

        func tags(_ name: String) throws -> AudioTags { try TagFile.read(shelf.music.appending(path: name)).tags }
        func bytes(_ name: String) throws -> Data { try Data(contentsOf: shelf.music.appending(path: name)) }
    }

    private static let album: [(String, [TagField: String])] = [
        ("b.mp3", [.title: "Écume", .artist: "Nina Orsel", .album: "Marée haute", .trackNumber: "2", .genre: "Pop"]),
        ("a.mp3", [.title: "Le Phare", .artist: "Nina Orsel", .album: "Marée haute", .trackNumber: "1", .genre: "Pop"]),
        ("03 - les_volets - la_gare.mp3", [:]),
    ]

    @Test("Les outils sont annoncés, et seuls ceux qui écrivent le disent")
    func tools() async throws {
        let session = try await Session([])
        let tools = try await session.client.listTools().tools
        #expect(Set(tools.map(\.name)) == [
            "search_library", "read_tags", "list_playlists", "find_album_online", "edit_tags", "run_batch", "create_playlist",
        ])
        let reading = tools.filter { $0.annotations.readOnlyHint == true }.map(\.name)
        #expect(Set(reading) == ["search_library", "read_tags", "list_playlists", "find_album_online"])
    }

    @Test("Un album se cherche en ligne, puis se lit en entier")
    func online() async throws {
        let session = try await Session([], online: FakeServer([("release?", 200, FakeServer.search), ("release/", 200, FakeServer.release)]))
        let found = try await session.call("find_album_online", ["artist": "Nina Orsel", "album": "Marée haute", "trackCount": 3]).json
        #expect(found["albums"]?.arrayValue?.compactMap { $0.objectValue?["releaseID"]?.stringValue } == ["origine", "reedition", "coffret"])
        let release = try await session.call("find_album_online", ["releaseID": .string(UUID().uuidString)]).json["release"]?.objectValue
        #expect(release?["date"]?.stringValue == "1998-03-02" && release?["tracks"]?.arrayValue?.count == 3)
        #expect(try await session.call("find_album_online", ["releaseID": "../artist/1"]).error?.contains("identifiant") == true)
        #expect(try await session.call("find_album_online").error?.contains("artiste") == true)
    }

    @Test("La recherche suit l'ordre des albums, ignore les accents et se lit page par page")
    func search() async throws {
        let session = try await Session(Self.album)
        #expect(try await session.search(["query": "maree"]) == ["a.mp3", "b.mp3"])
        #expect(try await session.search(["query": "ecume", "artist": "nina"]) == ["b.mp3"])
        #expect(try await session.search(["missing": ["title", "album"]]) == ["03 - les_volets - la_gare.mp3"])
        let page = try await session.call("search_library", ["limit": 2]).json
        #expect(page["total"]?.intValue == 3)
        #expect(page["nextOffset"]?.intValue == 2)
        #expect(try await session.search(["limit": 2, "offset": 2]).count == 1)
        #expect(try await session.search(["offset": 99]).isEmpty)
    }

    @Test("Sans « apply », rien n'est écrit ; avec, le fichier change et l'avant est rendu")
    func previewThenApply() async throws {
        let session = try await Session(Self.album)
        let before = try session.bytes("a.mp3")
        var arguments: [String: Value] = ["changes": [["paths": [.string(session.path("a.mp3"))], "fields": ["genre": "Folk", "rating": 4, "trackNumber": nil]]]]

        let preview = try await session.call("edit_tags", arguments)
        #expect(preview.error == nil)
        #expect(preview.json["applied"]?.boolValue == false)
        #expect(try session.bytes("a.mp3") == before)

        arguments["apply"] = true
        let applied = try await session.call("edit_tags", arguments).json
        #expect(applied["changes"] == preview.json["changes"])
        let fields = applied["changes"]?.arrayValue?.first?.objectValue?["fields"]?.objectValue
        #expect(fields?["genre"] == ["before": "Pop", "after": "Folk"])
        let tags = try session.tags("a.mp3")
        #expect(tags[.genre] == "Folk" && tags.stars == 4 && tags[.trackNumber].isEmpty && tags[.title] == "Le Phare")
        #expect(try session.tags("b.mp3")[.genre] == "Pop")

        // La suite voit le nouveau tag, alors que l'app n'a pas encore relu ses fichiers.
        #expect(try await session.search(["genre": "folk"]) == ["a.mp3"])
        await session.shelf.library.refresh()
        #expect(session.shelf.library.tracks.contains { $0.tags[.genre] == "Folk" })
    }

    @Test("L'app voit ce que l'assistant écrit, même si elle garde la date des fichiers")
    func appNoticesEdits() async throws {
        let session = try await Session(Self.album)
        let catalog = AssistantCatalog(folder: session.shelf.root.appending(path: "Bibliothèque"))
        for genre in ["Rock", "Jazz"] {
            _ = try await catalog.edit([session.path("a.mp3")], applies: true, options: WriteOptions(keepModificationDate: true)) { tracks in
                tracks.map { track in
                    var tags = track.saved.tags
                    tags[.genre] = genre
                    return tags
                }
            }
            // Deux écritures de même taille dans la même seconde se distinguent quand même.
            #expect(try await catalog.contents().tracks(at: [session.path("a.mp3")]).map(\.tags[.genre]) == [genre])
        }
        await session.shelf.library.refresh()
        #expect(session.shelf.library.tracks.contains { $0.tags[.genre] == "Jazz" })
    }

    @Test("Le traitement par lot tire les tags du nom, sans renommer")
    func batch() async throws {
        let session = try await Session(Self.album)
        let name = "03 - les_volets - la_gare.mp3"
        let result = try await session.call("run_batch", [
            "paths": [.string(session.path(name))], "apply": true,
            "steps": [
                ["action": "readFileName", "pattern": "{piste} - {artiste} - {titre}"],
                ["action": "cleanUp", "cleaning": ["underscores", "leadingZeros"]],
                ["action": "changeCase", "letterCase": "title", "fields": ["artist", "title"]],
            ],
        ])
        #expect(result.error == nil)
        let tags = try session.tags(name)
        #expect([tags[.trackNumber], tags[.artist], tags[.title]] == ["3", "Les Volets", "La Gare"])
    }

    private nonisolated static let mistakes: [(fields: Value, message: String)] = [
        (["titel": "X"], "Champ inconnu"),
        (["rating": 9], "de 0 à 5"),
        (["trackNumber": "3/12"], "nombre entier"),
    ]

    @Test("Une demande fautive est expliquée, et n'écrit rien", arguments: mistakes)
    func mistake(fields: Value, message: String) async throws {
        let session = try await Session(Self.album)
        let before = try session.bytes("a.mp3")
        let wrong: Value = ["paths": [.string(session.path("a.mp3"))], "fields": fields]
        // La première demande est bonne : elle ne doit pas passer sans la seconde.
        let right: Value = ["paths": [.string(session.path("a.mp3"))], "fields": ["title": "Bon"]]
        let result = try await session.call("edit_tags", ["changes": [right, wrong], "apply": true])
        #expect(try #require(result.error).contains(message))
        #expect(try session.bytes("a.mp3") == before)
    }

    @Test("Un lot qui calcule un nombre impossible n'écrit rien", arguments: [
        ["action": "set", "field": "rating", "value": "9"],
        ["action": "set", "field": "trackNumber", "value": "{titre}"],
        ["action": "copy", "field": "title", "to": "bpm"],
    ] as [Value])
    func impossibleBatch(step: Value) async throws {
        let session = try await Session(Self.album)
        let names = ["a.mp3", "b.mp3"]
        let before = try names.map(session.bytes)
        let result = try await session.call("run_batch", [
            "paths": .array(names.map { .string(session.path($0)) }), "steps": [["action": "set", "field": "genre", "value": "Rock"], step], "apply": true,
        ])
        #expect(try #require(result.error).contains("nombre entier"))
        #expect(try names.map(session.bytes) == before)
    }

    @Test("Un fichier hors de la bibliothèque n'est ni lu ni modifié")
    func outsideIsRefused() async throws {
        let session = try await Session(Self.album)
        let outside = session.shelf.root.appending(path: "dehors.mp3")
        try FileManager.default.copyItem(at: session.shelf.music.appending(path: "a.mp3"), to: outside)
        let before = try Data(contentsOf: outside)
        for path in [outside.path, session.path("a.mp3") + "/../../dehors.mp3", "/etc/passwd"] {
            #expect(try #require(try await session.call("read_tags", ["paths": [.string(path)]]).error).contains("Pas dans la bibliothèque"))
            let edit: Value = ["paths": [.string(path)], "fields": ["title": "X"]]
            #expect(try await session.call("edit_tags", ["changes": [edit], "apply": true]).error != nil)
        }
        #expect(try Data(contentsOf: outside) == before)
    }

    @Test("Une playlist se pose dans un dossier suivi, sans rien remplacer")
    func playlists() async throws {
        let session = try await Session(Self.album) { library in
            library.createPlaylist(named: "Bord de mer", with: library.tracks.filter { $0.tags[.genre] == "Pop" }.map(\.id))
        }
        let list = try await session.call("list_playlists").json["playlists"]?.arrayValue?.first?.objectValue
        #expect(list?["name"] == "Bord de mer" && list?["trackCount"] == 2)
        #expect(try await session.search(["playlist": "bord de mer"]).count == 2)

        let order: Value = [.string(session.path("b.mp3")), .string(session.path("a.mp3"))]
        let first = try await session.call("create_playlist", ["name": "Départ", "paths": order]).json["path"]?.stringValue
        let second = try await session.call("create_playlist", ["name": "Départ", "paths": order]).json["path"]?.stringValue
        #expect(first != second)
        let playlist = try M3U(contentsOf: URL(filePath: #require(first)))
        #expect(playlist.name == "Départ")
        #expect(playlist.entries.map(\.url.lastPathComponent) == ["b.mp3", "a.mp3"])

        let outside: Value = .string(session.shelf.root.path)
        #expect(try await session.call("create_playlist", ["name": "Ailleurs", "paths": order, "folder": outside]).error != nil)
    }

    @Test("Sans bibliothèque, l'assistant sait quoi dire ; illisible, elle reste en place")
    func noLibrary() async throws {
        let shelf = try Shelf()
        await #expect(throws: AssistantError.self) { try await AssistantCatalog(folder: shelf.root).contents() }
        let file = shelf.root.appending(path: "library.json")
        try Data("rien de bon".utf8).write(to: file)
        await #expect(throws: (any Error).self) { try await AssistantCatalog(folder: shelf.root).contents() }
        #expect(TrackFiles.exists(file))
    }
}

@MainActor
@Suite("Brancher un assistant")
struct AssistantSetupTests {
    @Test("Le guide donne la même configuration que les réglages")
    func guideMatchesSettings() throws {
        let setup = AssistantSetup(program: "/Applications/Sillon.app/Contents/MacOS/Sillon")
        let chapter = try #require(Guide.shared.chapters.first { $0.topic == .assistant })
        let codes = chapter.blocks.compactMap { if case .code(let text) = $0 { text } else { nil } }
        #expect(codes.first == setup.claudeCodeCommand.replacing("'", with: ""))
        let shown = try JSONDecoder().decode(Value.self, from: Data(#require(codes.last).utf8))
        #expect(try JSONDecoder().decode(Value.self, from: Data(setup.configuration.utf8)) == shown)
    }

    @Test("Un chemin avec espace ou apostrophe reste entier dans le Terminal")
    func quotesPath() throws {
        let path = "/Volumes/Disque d'Aurel/Sillon.app/Contents/MacOS/Sillon"
        let command = AssistantSetup(program: path).claudeCodeCommand
        let shell = Process(), output = Pipe()
        shell.executableURL = URL(filePath: "/bin/sh")
        shell.arguments = ["-c", "claude() { for last; do printf '%s\\n' \"$last\"; done; }; \(command)"]
        shell.standardOutput = output
        try shell.run()
        shell.waitUntilExit()
        let words = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").map(String.init)
        #expect(words.suffix(3) == ["--", path, "--mcp"])
    }

    @Test("Un emplacement provisoire est reconnu")
    func temporaryPath() {
        #expect(AssistantSetup(program: "/private/var/folders/x/AppTranslocation/1/d/Sillon.app/Contents/MacOS/Sillon").isTemporary)
        #expect(!AssistantSetup(program: "/Applications/Sillon.app/Contents/MacOS/Sillon").isTemporary)
    }
}
