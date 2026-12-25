import SwiftUI
import UniformTypeIdentifiers

struct MainView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.undoManager) private var undoManager
    @State private var isDropTargeted = false

    var body: some View {
        @Bindable var app = app
        @Bindable var library = app.library
        @Bindable var browser = app.browser

        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 320)
        } detail: {
            ContentArea()
                .navigationTitle(app.currentTitle)
                .navigationSubtitle(subtitle)
                .toolbar { MainToolbar(app: app) }
                .searchable(text: $browser.search, placement: .toolbar, prompt: "Titre, artiste, album, fichier…")
                .inspector(isPresented: $app.showsInspector) {
                    InspectorView()
                        .inspectorColumnWidth(min: 280, ideal: 320, max: 440)
                }
        }
        .dropDestination(for: URL.self) { urls, _ in
            Task { await library.add(urls) }
            return true
        } isTargeted: { isDropTargeted = $0 && dragBringsNewFiles }
        .overlay { if isDropTargeted { DropOverlay() } }
        .task {
            guard !ProcessInfo.processInfo.isTesting else { return }
            #if DEBUG
            if CaptureScenario.isRequested {
                await CaptureScenario.run(app)
                return
            }
            #endif
            await app.start()
        }
        .onChange(of: library.revision, initial: true) { browser.update() }
        .onChange(of: undoManager, initial: true) { library.undoManager = undoManager }
        .sheet(item: $app.sheet, onDismiss: sheetDismissed) { sheet in
            switch sheet {
            case .batch(let ids, let operations): BatchView(ids: ids, operations: operations).environment(app)
            case .export(let items): ExportView(items: items).environment(app)
            case .smartPlaylist(let list): SmartPlaylistEditor(list: list).environment(app)
            case .organize(let folder): OrganizeView(folder: folder).environment(app)
            case .device: DeviceView().environment(app)
            case .complete(let tracks): CompletionView(tracks: tracks).environment(app)
            case .recognize(let tracks): RecognitionView(tracks: tracks).environment(app)
            case .tutorial: TutorialView().environment(app)
            }
        }
        .sheet(item: $library.report) { ReportView(report: $0) }
    }

    /// La feuille est encore à l'écran à ce moment : un panneau ouvert tout de suite la figerait là.
    /// On attend le tour suivant de la boucle d'événements. Une `Task` bloquerait le fil principal tant que le panneau est ouvert.
    private func sheetDismissed() {
        RunLoop.main.perform { [app] in MainActor.assumeIsolated { app.sheetClosed() } }
    }

    /// Glisser un morceau du tableau vers une playlist ne doit pas proposer de l'ajouter.
    private var dragBringsNewFiles: Bool {
        let urls = NSPasteboard(name: .drag).readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let known = Set(app.library.tracks.lazy.map(\.saved.url.path))
        return urls.contains { !known.contains($0.standardizedFileURL.path) }
    }

    private var subtitle: String {
        let browser = app.browser
        if browser.section == .statistics { return Formats.tracks(browser.statistics.trackCount) }
        if browser.section.grouping != nil { return String(localized: "\(browser.groups.count) éléments") }
        if browser.selection.count > 1 { return String(localized: "\(browser.selection.count) sur \(Formats.tracks(browser.rowIDs.count))") }
        return Formats.tracks(browser.rowIDs.count)
    }
}

/// La partie centrale : tableau ou vignettes, avec le lecteur posé dessus.
private struct ContentArea: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if app.library.isLoaded, app.library.tracks.isEmpty {
                WelcomeView()
            } else if app.browser.section.grouping != nil {
                GroupGrid()
            } else if app.browser.section == .statistics {
                StatisticsView()
            } else {
                TrackListView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                if let activity = app.library.activity { ActivityView(activity: activity) }
                if app.player.current != nil { PlayerBar() }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, app.player.current != nil || app.library.activity != nil ? 12 : 0)
            .animation(.snappy, value: app.player.current != nil)
            .animation(.snappy, value: app.library.activity != nil)
        }
    }
}

private struct MainToolbar: ToolbarContent {
    let app: AppModel

    var body: some ToolbarContent {
        if app.browser.parent != nil {
            ToolbarItem(placement: .navigation) {
                Button("Retour", systemImage: "chevron.left") { app.browser.goBack() }
            }
        }
        ToolbarItem {
            Button("Ajouter", systemImage: "plus") { app.chooseFiles() }
                .help("Ajouter des morceaux, des dossiers ou des playlists (⌘O)")
        }
        ToolbarItemGroup {
            Button("Traitement par lot", systemImage: "wand.and.stars") { app.showBatch() }
                .help("Modifier plusieurs morceaux d’un coup (⌘B)")
                .disabled(app.browser.targetIDs.isEmpty)
            Button("Compléter depuis Internet", systemImage: "sparkle.magnifyingglass") { app.showCompletion() }
                .help("Chercher en ligne les titres, l’année et la pochette d’un album (⇧⌘I)")
                .disabled(app.browser.targetIDs.isEmpty)
            Button("Exporter en M3U", systemImage: "square.and.arrow.up") { app.showExport() }
                .help("Exporter en M3U (⌘E)")
                .disabled(app.browser.targetIDs.isEmpty)
            Button("Copier sur un baladeur", systemImage: "sdcard") { app.showDevice() }
                .help("Copier la bibliothèque sur une carte SD, une clé ou un baladeur (⇧⌘D)")
                .disabled(app.library.tracks.isEmpty)
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            Button {
                Task { await app.library.save() }
            } label: {
                Label(app.library.dirtyCount > 0 ? "Enregistrer (\(app.library.dirtyCount))" : "Enregistrer", systemImage: "square.and.arrow.down")
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(.glassProminent)
            .help("Écrire les modifications dans les fichiers (⌘S)")
            .disabled(app.library.dirtyCount == 0 || app.library.activity != nil)
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            Button("Inspecteur", systemImage: "sidebar.trailing") { app.showsInspector.toggle() }
                .help("Afficher ou masquer l’éditeur (⌥⌘I)")
        }
    }
}

private struct ActivityView: View {
    let activity: Library.Activity

    var body: some View {
        HStack(spacing: 12) {
            Text(activity.label)
            ProgressView(value: Double(activity.done), total: Double(max(1, activity.total)))
            Text("\(activity.done) / \(activity.total)").monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.callout)
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .frame(maxWidth: 520)
        .glassEffect(.regular, in: .capsule)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

private struct DropOverlay: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 16)
            .strokeBorder(.tint, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
            .background(.tint.opacity(0.08), in: .rect(cornerRadius: 16))
            .overlay { Label("Déposer pour ajouter", systemImage: "plus.circle.fill").font(.title2.bold()).foregroundStyle(.tint) }
            .padding(12)
            .allowsHitTesting(false)
    }
}

private struct WelcomeView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ContentUnavailableView {
            Label("Ta musique, bien rangée", systemImage: "opticaldisc")
        } description: {
            Text("Dépose ici des morceaux, des dossiers ou des playlists M3U.\nMP3, M4A, FLAC, WAV et AIFF.")
        } actions: {
            Button("Choisir des fichiers…") { app.chooseFiles() }.buttonStyle(.glassProminent).controlSize(.large)
            Button("Voir le didacticiel") { app.sheet = .tutorial }.buttonStyle(.glass).controlSize(.large)
        }
    }
}

/// Liste des fichiers qui ont posé problème, avec la raison de chacun.
private struct ReportView: View {
    @Environment(\.dismiss) private var dismiss
    let report: Library.Report

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(report.title, systemImage: "exclamationmark.triangle.fill").font(.headline).symbolRenderingMode(.multicolor)
            List(report.failures) { failure in
                VStack(alignment: .leading, spacing: 2) {
                    Text(failure.name)
                    Text(failure.reason).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            .listStyle(.bordered)
            HStack {
                Spacer()
                Button("OK") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520, height: 340)
    }
}
