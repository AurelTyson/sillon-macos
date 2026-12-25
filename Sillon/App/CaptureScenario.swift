#if DEBUG
import AppKit
import ScreenCaptureKit
import SwiftUI
import TagKit
import UniformTypeIdentifiers

/// Met l'app dans un état donné, photographie sa fenêtre, puis quitte.
/// `Sillon -capture /chemin/image.png -scenario albums -libraryFolder /tmp/x -demo /chemin/musique`
enum CaptureScenario {
    private static var defaults: UserDefaults { .standard }

    private static let settingsTitle = "Réglages", guideTitle = "Guide de Sillon"

    static var isRequested: Bool { defaults.string(forKey: "capture") != nil }

    static func run(_ app: AppModel) async {
        guard let output = defaults.string(forKey: "capture") else { return }
        let library = app.library, browser = app.browser
        NSApp.appearance = NSAppearance(named: defaults.string(forKey: "style") == "Dark" ? .darkAqua : .aqua)
        drawAsActive()
        let scenario = defaults.string(forKey: "scenario") ?? "morceaux"
        // Le didacticiel doit s'ouvrir de lui-même, comme au premier lancement.
        if scenario.hasPrefix("didacticiel") { await app.start() } else { await library.load() }
        if let demo = defaults.string(forKey: "demo"), library.tracks.isEmpty {
            await library.add([URL(filePath: demo, directoryHint: .isDirectory)])
            seedPlaylists(library)
        }
        browser.update()
        prepare(scenario, app)
        try? await Task.sleep(for: .seconds(2.5))
        await visit(scenario, app)
        if scenario.hasSuffix("-fini") {
            pressReturn()
            try? await Task.sleep(for: .seconds(4))
        }
        await capture(to: URL(filePath: output))
        // Quitter pour de vrai essaie aussi la fermeture, sauf quand elle poserait une question.
        app.sheet = nil
        if library.dirtyCount > 0 { exit(0) }
        // macOS ignore la demande tant qu'une feuille est affichée, même en train de se refermer.
        for _ in 0..<50 where NSApp.windows.contains(where: { $0.attachedSheet != nil }) { try? await Task.sleep(for: .milliseconds(100)) }
        NSApp.terminate(nil)
    }

    /// Dessine la fenêtre comme si l'app était au premier plan, sans voler le clavier à celui qui travaille à côté.
    private static func drawAsActive() {
        let always: @convention(block) (AnyObject) -> Bool = { _ in true }
        for name in ["_hasActiveAppearance", "_hasActiveControls", "hasKeyAppearance", "hasMainAppearance"] {
            guard let method = class_getInstanceMethod(NSWindow.self, NSSelectorFromString(name)) else { continue }
            method_setImplementation(method, imp_implementationWithBlock(always))
        }
    }

    /// Valide la feuille ouverte, comme le ferait la touche Retour.
    private static func pressReturn() {
        guard let sheet = NSApp.windows.compactMap(\.attachedSheet).first, let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: sheet.windowNumber,
            context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36
        ) else { return print("Capture : aucune feuille à valider") }
        if !sheet.performKeyEquivalent(with: event) { print("Capture : la feuille n’a pas pris la touche Retour") }
    }

    /// Ce qui se parcourt au lieu de se préparer : les pages du didacticiel, et le guide ouvert par ses vraies commandes.
    private static func visit(_ scenario: String, _ app: AppModel) async {
        if scenario.hasPrefix("didacticiel-"), let page = Int(scenario.dropFirst("didacticiel-".count)) {
            for number in 2..<max(3, page + 1) {
                pressReturn()
                try? await Task.sleep(for: .seconds(1))
                // Le champ doit avoir pris le curseur tout seul.
                if number == 3 { (NSApp.windows.compactMap(\.attachedSheet).first?.firstResponder as? NSTextView)?.insertText("Marée haute", replacementRange: .init()) }
            }
            try? await Task.sleep(for: .seconds(1))
        } else if scenario.hasPrefix("guide") {
            guard let help = NSApp.mainMenu?.items.last?.submenu else { return print("Capture : menu Aide introuvable") }
            print("Capture : menu \(help.title) : \(help.items.map(\.title))")
            help.performActionForItem(at: help.indexOfItem(withTitle: guideTitle))
            if let topic = GuideTopic.allCases.first(where: { scenario == "guide-\($0)" }) { app.guideTopic = topic }
            try? await Task.sleep(for: .seconds(2))
        } else if scenario.hasSuffix("-aide") {
            func helpButton(in view: NSView?) -> NSButton? {
                guard let view else { return nil }
                if let button = view as? NSButton, button.bezelStyle == .helpButton { return button }
                return view.subviews.lazy.compactMap { helpButton(in: $0) }.first
            }
            guard let button = helpButton(in: NSApp.windows.compactMap(\.attachedSheet).first?.contentView) else { return print("Capture : bouton d’aide introuvable") }
            button.performClick(nil)
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private static func ids(_ library: Library, _ matches: (TrackRow) -> Bool) -> [UUID] {
        library.tracks.map(\.row).filter(matches).sorted { $0.albumOrder < $1.albumOrder }.map(\.id)
    }

    private static func seedPlaylists(_ library: Library) {
        library.createPlaylist(named: "Route de nuit", with: ids(library) { $0.genre == "Electronic" || $0.genre == "Jazz" })
        library.createPlaylist(named: "Dimanche matin", with: ids(library) { $0.genre == "Folk" || $0.genre == "Chanson" })
        library.saveSmartPlaylist(SmartPlaylist(name: "Les mieux notés", rules: [.init(subject: .rating, comparison: .atLeast, value: "4")]))
    }

    private static func prepare(_ scenario: String, _ app: AppModel) {
        let library = app.library, browser = app.browser
        switch scenario {
        case "albums": browser.section = .albums
        case "artistes": browser.section = .artists
        case "album":
            browser.section = .albums
            browser.open(.album(AlbumKey(title: "Night Circuit", artist: "Kōbō Station")))
            browser.selection = Set(browser.rowIDs.prefix(1))
            browser.rowIDs.first.map { app.player.play($0, in: browser.rowIDs) }
        case "playlist":
            if let list = library.playlists.first { browser.section = .playlist(list.id) }
        case "completer": browser.section = .incomplete
        case "doublons": browser.section = .duplicates
        case "plusieurs":
            browser.selection = Set(ids(library) { $0.album == "Marée haute" })
        case "lot", "lot-aide":
            browser.section = .incomplete
            app.showBatch([
                .readFileName(pattern: "{piste} - {artiste} - {titre}"),
                .cleanup(CleanupOptions()),
                .changeCase(fields: [.title, .artist], .title),
            ])
        case "export": app.exportPlaylists(library.playlists.map(\.id))
        case "regles": if let list = library.smartPlaylists.first { app.sheet = .smartPlaylist(list) }
        case "modifie":
            let album = ids(library) { $0.album == "Signal perdu" }
            library.edit(album, named: "Essai") { $0[.genre] = "Post-Rock" }
            browser.selection = Set(album.prefix(1))
        case "ranger", "ranger-fini": app.showOrganize()
        case "baladeur", "baladeur-fini":
            app.showDevice()
            if let card = defaults.string(forKey: "carte") { app.device.destination = URL(filePath: card, directoryHint: .isDirectory) }
        case "vide": break
        case _ where scenario.hasPrefix("didacticiel") || scenario.hasPrefix("guide"): break
        case "reglages":
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView().environment(app)))
            window.title = settingsTitle
            window.orderFront(nil)
        default: browser.selection = Set(ids(library) { $0.title == "Le Phare" })
        }
    }

    /// Une app peut photographier ses propres fenêtres sans autorisation d'enregistrer l'écran.
    private static func capture(to url: URL) async {
        do {
            let content = try await SCShareableContent.currentProcess
            let other = NSApp.windows.first { $0.isVisible && [settingsTitle, guideTitle].contains($0.title) }
            let main = other ?? NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.titled) && $0.sheetParent == nil }
            guard let main, let window = content.windows.first(where: { $0.windowID == CGWindowID(main.windowNumber) }) else {
                return print("Capture : fenêtre introuvable, vues : \(NSApp.windows.map(\.title)), \(content.windows.map(\.windowID))")
            }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let configuration = SCStreamConfiguration()
            configuration.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
            configuration.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
            configuration.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
            try ArtworkLoader.encode(image, as: .png)?.write(to: url)
            print("Capture : \(url.path) \(image.width)×\(image.height)")
        } catch {
            print("Capture impossible : \(error)")
        }
    }
}
#endif
