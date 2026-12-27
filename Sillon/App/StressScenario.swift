#if DEBUG
import AppKit
import TagKit

/// Les deux parcours de `scripts/test-ui.sh`. Ils attrapent une vue qui arrête l'app en se dessinant, ce que les tests ne voient pas.
extension CaptureScenario {
    /// Reconnaît, applique et enregistre, puis modifie, enregistre et fait défiler chaque rubrique.
    static func stressLists(_ app: AppModel) async {
        guard startStress() else { return }
        let library = app.library, browser = app.browser
        app.showRecognition(ids(library) { $0.fileName.contains("Paul Verneuil") })
        await pause(2)
        pressReturn()
        await pause(1)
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
                await pause(0.15)
                let targets = Array((browser.rowIDs.isEmpty ? library.tracks.map(\.id) : browser.rowIDs).prefix(count))
                browser.selection = Set(targets)
                library.edit(targets, named: "Essai") { $0[.title] += "x"; $0[.album] = "Album \(step)" }
                await pause(0.2)
                await library.save()
                await pause(0.2)
                await scrollEverything()
            }
        }
        endStress(library)
    }

    /// Ouvre chaque feuille et chaque fenêtre, et enregistre pendant qu'elles sont affichées. L'onglet de l'éditeur et celui des réglages viennent du script.
    static func stressWindows(_ app: AppModel) async {
        guard startStress() else { return }
        let library = app.library
        let some = ids(library) { $0.fileName.contains("Paul Verneuil") }
        let card = AppModel.libraryFolder.appending(path: "Carte", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: card, withIntermediateDirectories: true)
        let sheets: [(name: String, open: () -> Void)] = [
            ("lot", { app.showBatch([.readFileName(pattern: NamePattern.standard), .cleanup(CleanupOptions()), .changeCase(fields: [.title], .title)]) }),
            ("export", { app.exportPlaylists(library.playlists.map(\.id)) }),
            ("règles", { app.sheet = library.smartPlaylists.first.map { .smartPlaylist($0) } }),
            ("ranger", { app.showOrganize() }),
            ("baladeur", {
                app.showDevice()
                app.device.destination = card
            }),
            ("internet", { app.showCompletion(some) }),
            ("shazam", { app.showRecognition(some) }),
            ("didacticiel", { app.sheet = .tutorial }),
            ("échecs", { library.report = .init(title: "Essai", failures: [.init(name: "Un morceau", reason: "Un essai")]) }),
        ]
        for round in 1...2 {
            for sheet in sheets {
                print("Étape : feuille \(sheet.name), tour \(round)")
                sheet.open()
                await pause(0.7)
                if NSApp.windows.allSatisfy({ $0.attachedSheet == nil }) { print("Épreuve : la feuille \(sheet.name) ne s’est pas ouverte") }
                await editAndSave(library, some)
                (app.sheet, library.report) = (nil, nil)
                for _ in 0..<50 where NSApp.windows.contains(where: { $0.attachedSheet != nil }) { await pause(0.1) }
            }
            await stressOtherWindows(app, some)
            await stressMainWindow(app, some)
        }
        library.revert(library.tracks.map(\.id))
        endStress(library)
    }

    /// Chaque ligne de la barre latérale doit pouvoir se choisir, et ouvrir une rubrique à elle.
    static func stressSidebar(_ app: AppModel) async {
        func outlines(in view: NSView) -> [NSOutlineView] { (view as? NSOutlineView).map { [$0] } ?? view.subviews.flatMap(outlines) }
        // Le tableau des morceaux en est un aussi : seule la barre latérale a ce style.
        let lists = NSApp.windows.filter(\.isVisible).compactMap(\.contentView).flatMap(outlines)
        guard let list = lists.first(where: { $0.effectiveStyle == .sourceList }), let delegate = list.delegate else {
            return print("Épreuve : la barre latérale ne s’est pas ouverte")
        }
        var opened: Set<Browser.Section> = []
        for row in 0..<list.numberOfRows {
            print("Étape : ligne \(row) de la barre latérale")
            guard let item = list.item(atRow: row), delegate.outlineView?(list, isGroupItem: item) != true else { continue }
            // Un clic simulé ne fait rien dans une app en arrière-plan : on pose à la liste la question qu'il lui poserait.
            if delegate.outlineView?(list, shouldSelectItem: item) != false { list.selectRowIndexes([row], byExtendingSelection: false) }
            await pause(0.1)
            if !opened.insert(app.browser.section).inserted { print("Épreuve : la ligne \(row) de la barre latérale ne s’est pas ouverte") }
        }
        endStress(app.library)
    }

    /// Le guide et les réglages, ouverts par leurs vraies commandes.
    private static func stressOtherWindows(_ app: AppModel, _ some: [UUID]) async {
        let before = NSApp.windows.filter(\.isVisible)
        print("Étape : guide")
        openGuide()
        for topic in GuideTopic.allCases {
            app.guideTopic = topic
            await pause(0.15)
        }
        print("Étape : réglages")
        if let menu = NSApp.mainMenu?.items.first?.submenu, let index = menu.items.firstIndex(where: { $0.title.hasPrefix(settingsTitle) }) {
            menu.performActionForItem(at: index)
        }
        await pause(0.7)
        let opened = NSApp.windows.filter { $0.isVisible && !before.contains($0) }
        if opened.count < 2 { print("Épreuve : \(opened.count) fenêtre ouverte au lieu de deux") }
        await editAndSave(app.library, some)
        opened.forEach { $0.close() }
    }

    /// Sélection, tris, recherche, playlists, annulation et lecture dans la fenêtre principale.
    private static func stressMainWindow(_ app: AppModel, _ some: [UUID]) async {
        let library = app.library, browser = app.browser
        print("Étape : sélections")
        browser.section = .tracks
        for count in [1, 0, 3, library.tracks.count, 1] {
            browser.selection = Set(browser.rowIDs.prefix(count))
            await pause(0.2)
        }
        print("Étape : tris et recherche")
        for order in [KeyPathComparator(\TrackRow.title), KeyPathComparator(\.stars, order: .reverse), KeyPathComparator(\.albumOrder)] {
            browser.sortOrder = [order]
            await editAndSave(library, some)
        }
        for text in ["a", "introuvable", ""] {
            browser.search = text
            await pause(0.2)
        }
        print("Étape : filtre « À compléter »")
        browser.section = .incomplete
        for filter in MissingInfo.allCases {
            browser.missingFilter = [filter]
            await pause(0.1)
        }
        browser.missingFilter = []
        print("Étape : playlists")
        app.createPlaylist(with: some)
        await pause(0.3)
        app.renamedPlaylist = nil
        if case .playlist(let id) = browser.section {
            library.updatePlaylist(id, named: "Essai") { $0.trackIDs.reverse() }
            await editAndSave(library, some)
            browser.section = .tracks
            library.deletePlaylist(id)
        }
        await pause(0.2)
        print("Étape : retrait et annulation")
        library.remove(Set(some))
        await pause(0.3)
        library.undoManager?.undo()
        await pause(0.3)
        library.edit(some, named: "Essai") { $0[.genre] = "Essai" }
        library.undoManager?.undo()
        await pause(0.3)
        print("Étape : lecteur")
        browser.section = .tracks
        for id in browser.rowIDs.prefix(3) {
            app.player.play(id, in: browser.rowIDs)
            await editAndSave(library, some)
        }
        app.player.stop()
        await pause(0.2)
    }

    // MARK: - Outils

    /// L'épreuve réécrit des fichiers : jamais dans la vraie bibliothèque.
    private static func startStress() -> Bool {
        // Sans tampon, le journal dit encore où l'app s'est arrêtée.
        setvbuf(stdout, nil, _IONBF, 0)
        guard defaults.string(forKey: "libraryFolder") != nil else {
            print("Épreuve : refusée sans -libraryFolder")
            return false
        }
        return true
    }

    private static func endStress(_ library: Library) {
        print("Épreuve : \(library.dirtyCount) morceaux en attente, \(library.report?.failures.count ?? 0) échecs")
    }

    private static func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    private static func editAndSave(_ library: Library, _ ids: [UUID]) async {
        library.edit(ids, named: "Essai") { $0[.comment] += "x" }
        await pause(0.15)
        await library.save()
        await pause(0.15)
        await scrollEverything(steps: 4)
    }

    /// Fait défiler les listes de bout en bout, pour que leurs cellules se dessinent et disparaissent.
    private static func scrollEverything(steps: Int = 8) async {
        func scrollViews(in view: NSView) -> [NSScrollView] { (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews) }
        for step in 0..<steps {
            for view in NSApp.windows.compactMap(\.contentView).flatMap(scrollViews) {
                let bottom = max(0, (view.documentView?.frame.height ?? 0) - view.contentSize.height)
                view.contentView.scroll(to: CGPoint(x: 0, y: step.isMultiple(of: 2) ? bottom : 0))
                view.reflectScrolledClipView(view.contentView)
            }
            await pause(0.05)
        }
    }
}
#endif
