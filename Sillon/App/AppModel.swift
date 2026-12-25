import AppKit
import Observation
import TagKit
import UniformTypeIdentifiers

/// Assemble les morceaux de l'app et porte les actions partagées par les menus, la barre d'outils et les raccourcis.
@Observable
final class AppModel {
    static let shared = AppModel()

    enum Sheet: Identifiable {
        case batch([UUID], [BatchOperation])
        case export([ExportItem])
        case smartPlaylist(SmartPlaylist)
        case organize(URL)
        case device
        case complete([Track])
        case recognize([Track])
        case tutorial

        var id: String {
            switch self {
            case .batch: "batch"
            case .export: "export"
            case .smartPlaylist(let list): list.id.uuidString
            case .organize: "organize"
            case .device: "device"
            case .complete: "complete"
            case .recognize: "recognize"
            case .tutorial: "tutorial"
            }
        }
    }

    let library: Library
    let browser: Browser
    let player: Player
    let updater = Updater()
    let device = DeviceSync()

    var sheet: Sheet?
    /// À faire une fois la feuille refermée, comme ouvrir un panneau.
    @ObservationIgnored var afterSheet: (() -> Void)?
    /// Chapitre affiché dans la fenêtre du guide.
    var guideTopic = GuideTopic.start
    var showsInspector = UserDefaults.standard.object(forKey: "showsInspector") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showsInspector, forKey: "showsInspector") }
    }
    /// Playlist dont le nom est en cours de saisie dans la barre latérale.
    var renamedPlaylist: UUID?
    private(set) var clipboard: AudioTags?
    @ObservationIgnored private var hasStarted = false

    var isTutorialOpen: Bool { if case .tutorial = sheet { true } else { false } }

    /// Le dossier de la bibliothèque. L'argument `-libraryFolder` en essaie une autre.
    static var libraryFolder: URL {
        UserDefaults.standard.string(forKey: "libraryFolder").map { URL(filePath: $0) } ?? LibraryStorage.defaultFolder
    }

    init(folder: URL = AppModel.libraryFolder) {
        library = Library(folder: folder)
        browser = Browser(library: library)
        player = Player(library: library)
        library.writeOptions = { Preferences.writeOptions }
    }

    /// Au lancement : lit la bibliothèque et, la toute première fois, montre le didacticiel.
    func start() async {
        await library.load()
        // Fermer puis rouvrir la fenêtre repasse par ici.
        guard !hasStarted else { return }
        hasStarted = true
        if library.isNew, sheet == nil { sheet = .tutorial }
    }

    func sheetClosed() {
        let action = afterSheet
        afterSheet = nil
        action?()
    }

    // MARK: - Fichiers

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.message = String(localized: "Choisis des morceaux, des dossiers ou des playlists M3U.")
        panel.prompt = String(localized: "Ajouter")
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.audio, .folder, .m3uPlaylist]
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        Task { await library.add(urls) }
    }

    func open(_ urls: [URL]) {
        Task {
            await library.load()
            let ids = await library.add(urls)
            guard !ids.isEmpty else { return }
            browser.section = .tracks
            browser.selection = Set(ids)
        }
    }

    func reveal(_ ids: some Sequence<UUID>) {
        NSWorkspace.shared.activateFileViewerSelecting(library.tracks(ids).map(\.saved.url))
    }

    func relocate(_ ids: Set<UUID>) {
        let panel = NSOpenPanel()
        panel.message = String(localized: "Dans quel dossier chercher ces fichiers ?")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        Task { await library.relocate(ids, in: folder) }
    }

    // MARK: - Tags

    func copyTags() {
        guard let track = browser.selectedTracks.first else { return }
        ArtworkLoader.keep(track.tags.artworks, from: track.saved.url)
        clipboard = track.tags
    }

    /// Colle tout sauf ce qui est propre à chaque morceau.
    func pasteTags() {
        guard let clipboard else { return }
        let personal: Set<TagField> = [.title, .trackNumber, .titleSort, .isrc, .lyrics, .rating]
        library.edit(browser.selectedIDs, named: String(localized: "Coller les tags")) { tags in
            for field in TagField.allCases where !personal.contains(field) && !clipboard[field].isEmpty {
                tags[field] = clipboard[field]
            }
            if !clipboard.artworks.isEmpty { tags.artworks = clipboard.artworks }
        }
    }

    func rate(_ stars: Int) {
        library.edit(browser.selectedIDs, named: String(localized: "Noter")) { $0.stars = stars }
    }

    // MARK: - Lot et export

    func showBatch(_ operations: [BatchOperation] = []) {
        library.endTyping()
        let ids = browser.targetIDs
        if !ids.isEmpty { sheet = .batch(ids, operations) }
    }

    /// Cherche en ligne ce qui manque aux morceaux donnés, ou à la sélection.
    func showCompletion(_ ids: [UUID]? = nil) {
        let tracks = presentTracks(ids)
        if !tracks.isEmpty { sheet = .complete(tracks) }
    }

    /// Fait reconnaître à Shazam les morceaux donnés, ou la sélection.
    func showRecognition(_ ids: [UUID]? = nil) {
        let tracks = presentTracks(ids)
        if !tracks.isEmpty { sheet = .recognize(tracks) }
    }

    /// Les morceaux donnés, ou la sélection, sans ceux dont le fichier est absent : ils n'ont plus de tags à compléter.
    private func presentTracks(_ ids: [UUID]?) -> [Track] {
        library.endTyping()
        return library.tracks(ids ?? browser.targetIDs).filter { $0.problem == nil }
    }

    func showOrganize(_ folder: URL? = nil) {
        library.endTyping()
        if let folder = folder ?? library.folders.first { sheet = .organize(folder) }
    }

    func showDevice() {
        library.endTyping()
        if !library.tracks.isEmpty { sheet = .device }
    }

    func showExport() {
        switch browser.section {
        case .playlist(let id) where browser.selection.isEmpty:
            exportPlaylists([id])
        default:
            let ids = browser.targetIDs
            if !ids.isEmpty { sheet = .export([ExportItem(name: currentTitle, trackIDs: ids)]) }
        }
    }

    func exportPlaylists(_ ids: [UUID]) {
        let items = ids.compactMap(library.playlist).map { ExportItem(name: $0.name, trackIDs: $0.trackIDs) }
        if !items.isEmpty { sheet = .export(items) }
    }

    func createPlaylist(with ids: [UUID]) {
        let id = library.createPlaylist(with: ids)
        browser.section = .playlist(id)
        renamedPlaylist = id
    }

    var currentTitle: String {
        switch browser.section {
        case .tracks: String(localized: "Morceaux")
        case .recent: String(localized: "Ajouts récents")
        case .unsaved: String(localized: "Non enregistrés")
        case .incomplete: String(localized: "À compléter")
        case .duplicates: String(localized: "Doublons")
        case .albums: String(localized: "Albums")
        case .artists: String(localized: "Artistes")
        case .genres: String(localized: "Genres")
        case .statistics: String(localized: "Statistiques")
        case .facet(let facet): facet.label
        case .album(let key): key.title
        case .artist(let name), .genre(let name): name
        case .folder(let url): url.lastPathComponent
        case .playlist(let id): library.playlist(id)?.name ?? String(localized: "Playlist")
        case .smartPlaylist(let id): library.smartPlaylist(id)?.name ?? String(localized: "Playlist")
        }
    }
}

extension UTType {
    static var m3uPlaylist: UTType { UTType("public.m3u-playlist") ?? .playlist }
}

/// Une liste à exporter : une playlist, une sélection ou la vue en cours.
struct ExportItem: Identifiable {
    let id = UUID()
    var name: String
    var trackIDs: [UUID]
}
