import Foundation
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

    /// Dépose un MP3 d'essai portant les tags voulus.
    @discardableResult
    func file(_ name: String, _ tags: [TagField: String] = [:]) throws -> URL {
        let fixtures = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "TagKit/Tests/TagKitTests/Fixtures")
        let source = try #require(FileManager.default.contentsOfDirectory(at: fixtures, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "mp3" }.min { $0.path < $1.path })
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
