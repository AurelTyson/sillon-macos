import AppKit
import SwiftUI
import TagKit
import Testing
@testable import Sillon

/// L'éditeur posé dans une vraie fenêtre, et rempli comme au clavier.
@MainActor
@Suite("Éditeur", .serialized)
struct EditorTests {
    private final class Bench {
        let shelf: Shelf
        let app: AppModel
        let window: NSWindow

        init(_ shelf: Shelf) async throws {
            self.shelf = shelf
            app = AppModel(folder: shelf.root.appending(path: "Bibliothèque"))
            await app.library.load()
            await app.library.add([shelf.music])
            app.library.undoManager = shelf.undo
            app.browser.update()
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 1200), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: InspectorView().environment(app))
        }

        func settle() async throws {
            window.contentView?.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(80))
        }

        var fields: [NSTextField] {
            func search(_ view: NSView) -> [NSTextField] {
                ((view as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? []) + view.subviews.flatMap(search)
            }
            // De haut en bas, comme on les lit : titre, artiste, album…
            return search(window.contentView ?? NSView()).sorted { top($0) < top($1) }
        }

        private func top(_ view: NSView) -> CGFloat {
            let y = view.convert(view.bounds, to: nil).midY
            return -y
        }

        func type(_ text: String, in field: NSTextField) async throws {
            window.makeFirstResponder(field)
            let editor = try #require(field.currentEditor() as? NSTextView)
            editor.selectAll(nil)
            for character in text {
                editor.insertText(String(character), replacementRange: editor.selectedRange())
                try await Task.sleep(for: .milliseconds(5))
            }
        }
    }

    @Test("Deux artistes séparés par un point-virgule se tapent sans que le texte saute")
    func typingSeveralValues() async throws {
        let shelf = try Shelf()
        try shelf.file("a.mp3", [.title: "Titre", .artist: "Avant"])
        let bench = try await Bench(shelf)
        let id = try #require(bench.app.browser.rowIDs.first)
        bench.app.browser.selection = [id]
        try await bench.settle()
        #expect(bench.fields.prefix(2).map(\.stringValue) == ["Titre", "Avant"])

        let artist = bench.fields[1]
        try await bench.type("Nina ;Paul", in: artist)
        #expect(artist.stringValue == "Nina ;Paul")
        #expect(bench.app.library[id]?.tags.list(.artist) == ["Nina", "Paul"])

        bench.window.makeFirstResponder(nil)
        try await bench.settle()
        #expect(bench.fields[1].stringValue == "Nina; Paul")
        #expect(bench.app.library.dirtyCount == 1)
    }

    @Test("Une saisie sur deux morceaux ne touche que le champ modifié, et change avec la sélection")
    func typingOnSelection() async throws {
        let shelf = try Shelf()
        try shelf.file("a.mp3", [.title: "Un", .artist: "Nina"])
        try shelf.file("b.mp3", [.title: "Deux", .artist: "Paul"])
        let bench = try await Bench(shelf)
        let ids = bench.app.library.tracks.map(\.id)
        bench.app.browser.selection = Set(ids)
        try await bench.settle()
        #expect(bench.fields[0].stringValue.isEmpty)
        #expect(bench.fields[0].placeholderAttributedString?.string ?? bench.fields[0].placeholderString == "Valeurs multiples")
        try await bench.type("Duo", in: bench.fields[1])
        #expect(bench.app.library.tracks.map { $0.tags[.artist] } == ["Duo", "Duo"])
        #expect(bench.app.library.tracks.map { $0.tags[.title] } == ["Un", "Deux"])

        bench.app.browser.selection = [ids[0]]
        try await bench.settle()
        #expect(bench.fields.prefix(2).map(\.stringValue) == ["Un", "Duo"])
    }
}
