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

    private static let settingsTitle = Bundle.main.preferredLocalizations.first == "en" ? "Settings" : "Réglages", guideTitle = String(localized: "Guide de Sillon")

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
        try? await Task.sleep(for: .seconds(scenario.hasSuffix("-vrai") ? 40 : 2.5))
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
        if scenario == "epreuve" { return await stress(app) }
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

    /// Le parcours de `scripts/test-ui.sh` : reconnaît, applique et enregistre, puis modifie, enregistre et fait défiler chaque rubrique.
    private static func stress(_ app: AppModel) async {
        let library = app.library, browser = app.browser
        // Sans tampon, le journal dit encore où l'app s'est arrêtée.
        setvbuf(stdout, nil, _IONBF, 0)
        app.showRecognition(ids(library) { $0.fileName.contains("Paul Verneuil") })
        try? await Task.sleep(for: .seconds(2))
        pressReturn()
        try? await Task.sleep(for: .seconds(1))
        print("Épreuve : \(library.dirtyCount) morceaux reconnus à enregistrer")
        await library.save()
        guard let first = library.tracks.first?.row, let list = library.playlists.first, let smart = library.smartPlaylists.first else { return }
        let sections: [Browser.Section] = [
            .tracks, .unsaved, .incomplete, .recent, .duplicates, .album(first.albumKey), .artist(first.artist),
            .playlist(list.id), .smartPlaylist(smart.id), .albums, .artists, .genres, .statistics,
        ]
        for (step, section) in (sections + sections).enumerated() {
            // Un seul morceau, puis tous.
            for count in [1, library.tracks.count] {
                print("Étape \(step) : \(section), \(count) au plus")
                browser.section = section
                try? await Task.sleep(for: .milliseconds(150))
                let targets = Array((browser.rowIDs.isEmpty ? library.tracks.map(\.id) : browser.rowIDs).prefix(count))
                browser.selection = Set(targets)
                library.edit(targets, named: "Essai") { $0[.title] += "x"; $0[.album] = "Album \(step)" }
                try? await Task.sleep(for: .milliseconds(200))
                await library.save()
                try? await Task.sleep(for: .milliseconds(200))
                await scrollEverything()
            }
        }
        print("Épreuve : \(library.dirtyCount) morceaux en attente, \(library.report?.failures.count ?? 0) échecs")
    }

    /// Fait défiler les listes de bout en bout, pour que leurs cellules se dessinent et disparaissent.
    private static func scrollEverything() async {
        func scrollViews(in view: NSView) -> [NSScrollView] { (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews) }
        for step in 0..<8 {
            for view in NSApp.windows.compactMap(\.contentView).flatMap(scrollViews) {
                let bottom = max(0, (view.documentView?.frame.height ?? 0) - view.contentSize.height)
                view.contentView.scroll(to: CGPoint(x: 0, y: step.isMultiple(of: 2) ? bottom : 0))
                view.reflectScrolledClipView(view.contentView)
            }
            try? await Task.sleep(for: .milliseconds(50))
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

    // swiftlint:disable:next cyclomatic_complexity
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
        case "statistiques": browser.section = .statistics
        case "decennie":
            browser.section = .statistics
            browser.open(.facet(.decade(2010)))
        case "doublons": browser.section = .duplicates
        case "plusieurs":
            browser.selection = Set(ids(library) { $0.album == "Marée haute" })
        case "lot", "lot-aide":
            browser.section = .incomplete
            app.showBatch([
                .readFileName(pattern: NamePattern.standard),
                .cleanup(CleanupOptions()),
                .changeCase(fields: [.title, .artist], .title),
            ])
        case "export": app.exportPlaylists(library.playlists.map(\.id))
        case "regles": if let list = library.smartPlaylists.first { app.sheet = .smartPlaylist(list) }
        case "modifie":
            let album = ids(library) { $0.album == "Signal perdu" }
            library.edit(album, named: "Essai") { $0[.genre] = "Post-Rock" }
            browser.selection = Set(album.prefix(1))
        case "internet":
            let album = ids(library) { $0.fileName.contains("Paul Verneuil") }
            library.edit(album, named: "Essai") { $0[.album] = "Contre-jour" }
            app.showCompletion(album)
        case "shazam":
            let tracks = ids(library) { $0.fileName.contains("Paul Verneuil") }
            library.edit(tracks, named: "Essai") { $0 = AudioTags() }
            app.showRecognition(tracks)
        // Les vrais services, pour les fichiers donnés par `-demo`.
        case "internet-vrai": app.showCompletion(library.tracks.map(\.id))
        case "shazam-vrai": app.showRecognition(library.tracks.map(\.id))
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

    /// Répond à la place de Shazam : un morceau par fichier, d'après son nom, et un inconnu.
    nonisolated static var demoSongs: TrackRecognition.Listen? {
        guard ["shazam", "epreuve"].contains(UserDefaults.standard.string(forKey: "scenario")) else { return nil }
        return { file in
            let title = demoTitles.first { file.lastPathComponent.localizedStandardContains($0) } ?? ""
            guard title != "Aux abris" else { return nil }
            var song = OnlineSong(title: title, artist: "Paul Verneuil", album: "Contre-jour", genre: "Chanson", date: "2012-10-05")
            song.number = (demoTitles.firstIndex(of: title) ?? 0) + 1
            song.link = URL(string: "https://music.apple.com")
            song.coverURL = song.link
            return song
        }
    }

    private nonisolated static let demoTitles = ["Demain matin", "La Gare", "Rien ne presse", "Aux abris", "Contre-jour"]

    private nonisolated static func accepted(_ request: URLRequest) -> URLResponse {
        HTTPURLResponse(url: request.url ?? URL(filePath: "/"), statusCode: 200, httpVersion: nil, headerFields: nil) ?? URLResponse()
    }

    /// Répond à la place de MusicBrainz pour l'album inventé de la discothèque de démonstration.
    nonisolated static var demoCatalog: AlbumCatalog? {
        guard UserDefaults.standard.string(forKey: "scenario") == "internet" else { return nil }
        let artist = #""artist-credit": [{"name": "Paul Verneuil"}]"#
        let tracks = demoTitles.enumerated().map { index, title in
            #"{"id": "t\#(index)", "position": \#(index + 1), "title": "\#(title)", \#(artist)}"#
        }.joined(separator: ", ")
        let release = """
            {"id": "1", "title": "Contre-jour", "date": "2012-10-05", \(artist), "label-info": [{"label": {"name": "Atelier 12"}}], \
            "release-group": {"id": "g", "first-release-date": "2012-10-05", "genres": [{"name": "chanson", "count": 3}]}, \
            "media": [{"position": 1, "format": "CD", "track-count": 5, "tracks": [\(tracks)]}]}
            """
        func edition(_ id: Int, _ date: String, _ format: String, _ count: Int, _ country: String) -> String {
            #"{"id": "\#(id)", "title": "Contre-jour", "date": "\#(date)", "country": "\#(country)", "track-count": \#(count), \#(artist), "media": [{"format": "\#(format)"}]}"#
        }
        let editions = [edition(1, "2012-10-05", "CD", 5, "FR"), edition(2, "2013", "12\\\" Vinyl", 5, "FR"), edition(3, "2019-02-01", "Digital Media", 8, "XW")]
        return AlbumCatalog(pause: .zero) { request in
            let url = request.url?.absoluteString ?? ""
            let body = url.contains("front-") ? demoCover : Data((url.contains("release?") ? #"{"releases": [\#(editions.joined(separator: ", "))]}"# : release).utf8)
            return (body, accepted(request))
        }
    }

    /// Une pochette inventée : un soleil bas sur un fond orangé.
    nonisolated static var demoCover: Data {
        let side = 600, space = CGColorSpaceCreateDeviceRGB(), alpha = CGImageAlphaInfo.premultipliedLast.rawValue
        let orange = CGColor(red: 0.95, green: 0.55, blue: 0.25, alpha: 1), violet = CGColor(red: 0.25, green: 0.1, blue: 0.3, alpha: 1)
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: alpha),
              let sky = CGGradient(colorsSpace: space, colors: [orange, violet] as CFArray, locations: nil)
        else { return Data() }
        context.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: side), options: [])
        context.setFillColor(CGColor(red: 1, green: 0.9, blue: 0.7, alpha: 1))
        context.fillEllipse(in: CGRect(x: 190, y: 120, width: 220, height: 220))
        context.setFillColor(CGColor(red: 0.12, green: 0.05, blue: 0.15, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: side, height: 190))
        return context.makeImage().flatMap { ArtworkLoader.encode($0, as: .jpeg) } ?? Data()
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
