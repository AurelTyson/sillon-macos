import SwiftUI
import TagKit

/// Le tableau des morceaux, avec un en-tête pour un album, un artiste ou une playlist.
struct TrackListView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            switch app.browser.section {
            case .album, .artist, .genre, .playlist, .smartPlaylist: CollectionHeader()
            case .incomplete: MissingFilterBar()
            default: EmptyView()
            }
            if app.browser.rowIDs.isEmpty {
                EmptyListView()
            } else {
                TrackTable()
            }
        }
    }
}

private struct TrackTable: View {
    @Environment(AppModel.self) private var app
    @SceneStorage("colonnes") private var columns: TableColumnCustomization<TrackRow>

    var body: some View {
        @Bindable var browser = app.browser
        Table(of: TrackRow.self, selection: $browser.selection, sortOrder: $browser.sortOrder, columnCustomization: $columns) {
            mainColumns
            detailColumns
            fileColumns
        } rows: {
            if case .playlist(let id) = browser.section, browser.isPlaylistOrder {
                ForEach(browser.rows) { row in TableRow(row).draggable(row.fileURL) }
                    .dropDestination(for: URL.self) { index, urls in
                        Task { await app.library.addFiles(urls, toPlaylist: id, at: index) }
                    }
            } else {
                ForEach(browser.rows) { row in TableRow(row).draggable(row.fileURL) }
            }
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            TrackMenu(app: app, ids: ids)
        } primaryAction: { ids in
            if let id = browser.rowIDs.first(where: ids.contains) { app.player.play(id, in: browser.rowIDs) }
        }
        .onKeyPress(.space) {
            if app.player.current == nil, let id = browser.selectedIDs.first { app.player.play(id, in: browser.rowIDs) } else { app.player.toggle() }
            return .handled
        }
        .onDeleteCommand {
            // Les fichiers ne bougent pas, et ⌘Z annule.
            if case .playlist(let id) = browser.section {
                let removed = browser.selection
                app.library.updatePlaylist(id, named: String(localized: "Retirer de la playlist")) { $0.trackIDs.removeAll(where: removed.contains) }
            } else {
                app.library.remove(browser.selection)
            }
        }
    }

    @TableColumnBuilder<TrackRow, KeyPathComparator<TrackRow>>
    private var mainColumns: some TableColumnContent<TrackRow, KeyPathComparator<TrackRow>> {
        TableColumn("Titre", value: \.title, comparator: .localizedStandard) { row in TitleCell(app: app, row: row) }
            .width(min: 230, ideal: 300)
            .customizationID("titre")
            .disabledCustomizationBehavior(.visibility)
        TableColumn("Artiste", value: \.artist, comparator: .localizedStandard) { Text($0.artist) }
            .width(min: 80, ideal: 150).customizationID("artiste")
        TableColumn("Album", value: \.albumOrder) { Text($0.album) }
            .width(min: 80, ideal: 160).customizationID("album")
        TableColumn("Piste", value: \.trackNumber) { row in NumberCell(row.trackNumber, of: row.trackTotal) }
            .width(52).customizationID("piste")
        TableColumn("Année", value: \.year) { NumberCell($0.year) }
            .width(50).customizationID("annee")
        TableColumn("Genre", value: \.genre, comparator: .localizedStandard) { Text($0.genre) }
            .width(min: 60, ideal: 90).customizationID("genre")
        TableColumn("Note", value: \.stars) { row in RatingCell(app: app, row: row) }
            .width(84).customizationID("note")
        TableColumn("Durée", value: \.duration) { NumberText(Formats.time($0.duration)) }
            .width(52).customizationID("duree")
    }

    @TableColumnBuilder<TrackRow, KeyPathComparator<TrackRow>>
    private var detailColumns: some TableColumnContent<TrackRow, KeyPathComparator<TrackRow>> {
        TableColumn("Artiste de l’album", value: \.albumArtist, comparator: .localizedStandard) { Text($0.albumArtist) }
            .customizationID("artisteAlbum").defaultVisibility(.hidden)
        TableColumn("Compositeur", value: \.composer, comparator: .localizedStandard) { Text($0.composer) }
            .customizationID("compositeur").defaultVisibility(.hidden)
        TableColumn("Disque", value: \.discNumber) { NumberCell($0.discNumber) }
            .customizationID("disque").defaultVisibility(.hidden)
        TableColumn("BPM", value: \.bpm) { NumberCell($0.bpm) }
            .customizationID("bpm").defaultVisibility(.hidden)
        TableColumn("Tonalité", value: \.key) { Text($0.key) }
            .customizationID("tonalite").defaultVisibility(.hidden)
        TableColumn("Commentaire", value: \.comment, comparator: .localizedStandard) { Text($0.comment) }
            .customizationID("commentaire").defaultVisibility(.hidden)
        TableColumn("Fichier", value: \.fileName, comparator: .localizedStandard) { Text($0.fileName) }
            .customizationID("fichier").defaultVisibility(.hidden)
    }

    @TableColumnBuilder<TrackRow, KeyPathComparator<TrackRow>>
    private var fileColumns: some TableColumnContent<TrackRow, KeyPathComparator<TrackRow>> {
        TableColumn("Format", value: \.format) { Text($0.format).foregroundStyle(.secondary) }
            .width(min: 40, ideal: 56).customizationID("format").defaultVisibility(.hidden)
        TableColumn("Débit", value: \.bitrate) { NumberText("\($0.bitrate) kbit/s") }
            .customizationID("debit").defaultVisibility(.hidden)
        TableColumn("Taille", value: \.fileSize) { NumberText(Formats.size($0.fileSize)) }
            .customizationID("taille").defaultVisibility(.hidden)
        TableColumn("Ajouté", value: \.added) { Text($0.added, format: .dateTime.day().month().year()).foregroundStyle(.secondary) }
            .customizationID("ajoute").defaultVisibility(.hidden)
    }
}

// MARK: - Cellules

// Une cellule reçoit `AppModel` en paramètre : le tableau la dessine parfois avant de lui transmettre l'environnement,
// et y lire un objet absent arrête l'app. Même règle pour les lignes d'une liste et les menus contextuels.

private struct TitleCell: View {
    let app: AppModel
    let row: TrackRow

    var body: some View {
        HStack(spacing: 8) {
            ArtworkView(row: row, side: 26, radius: 4)
                .overlay {
                    if app.player.current == row.id {
                        RoundedRectangle(cornerRadius: 4).fill(.black.opacity(0.5))
                        Image(systemName: "waveform").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                            .symbolEffect(.variableColor.iterative, isActive: app.player.isPlaying)
                    }
                }
            Text(row.displayTitle)
                .foregroundStyle(row.title.isEmpty || row.isMissing ? .secondary : .primary)
                .italic(row.title.isEmpty)
            Spacer(minLength: 0)
            if row.isMissing {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow).help(app.library[row.id]?.problem ?? "")
            }
            if row.isDirty {
                Circle().fill(.tint).frame(width: 7, height: 7).help("Modifications non enregistrées")
                    .accessibilityLabel("Modifié")
            }
        }
        .padding(.vertical, 1)
    }
}

private struct NumberText: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View { Text(text).monospacedDigit().foregroundStyle(.secondary) }
}

private struct NumberCell: View {
    let number: Int
    let total: Int

    init(_ number: Int, of total: Int = 0) {
        self.number = number
        self.total = total
    }

    var body: some View {
        if number > 0 { NumberText(total > 0 ? "\(number)/\(total)" : String(number)) }
    }
}

private struct RatingCell: View {
    let app: AppModel
    let row: TrackRow

    var body: some View {
        StarsView(stars: row.stars, size: 10) { stars in
            app.library.edit([row.id], named: String(localized: "Noter")) { $0.stars = stars }
        }
    }
}

struct TrackMenu: View {
    let app: AppModel
    let ids: Set<UUID>

    private var ordered: [UUID] { app.browser.selection == ids ? app.browser.selectedIDs : app.library.tracks.map(\.id).filter(ids.contains) }

    var body: some View {
        if !ids.isEmpty {
            Button("Lire") { if let id = ordered.first { app.player.play(id, in: app.browser.rowIDs.isEmpty ? ordered : app.browser.rowIDs) } }
            Menu("Ajouter à une playlist") {
                Button("Nouvelle playlist") { app.createPlaylist(with: ordered) }
                Divider()
                ForEach(app.library.playlists) { list in
                    Button(list.name) { app.library.updatePlaylist(list.id, named: String(localized: "Ajouter à la playlist")) { $0.insert(ordered) } }
                }
            }
            if case .playlist(let id) = app.browser.section {
                Button("Retirer de la playlist") {
                    app.library.updatePlaylist(id, named: String(localized: "Retirer de la playlist")) { $0.trackIDs.removeAll(where: ids.contains) }
                }
            }
            Divider()
            Button("Traitement par lot…") { app.sheet = .batch(ordered, []) }
            Button("Compléter depuis Internet…") { app.showCompletion(ordered) }
            Button("Reconnaître avec Shazam…") { app.showRecognition(ordered) }
            Button("Exporter en M3U…") { app.sheet = .export([ExportItem(name: app.currentTitle, trackIDs: ordered)]) }
            Button("Annuler les modifications") { app.library.revert(ids) }
                .disabled(!app.library.tracks(ids).contains(where: \.isDirty))
            Divider()
            Button("Afficher dans le Finder") { app.reveal(ordered) }
            if app.library.tracks(ids).contains(where: { $0.problem != nil }) {
                Button("Retrouver les fichiers absents…") { app.relocate(ids) }
            }
            Button("Retirer de la bibliothèque", role: .destructive) { app.library.remove(ids) }
        }
    }
}

// MARK: - En-têtes et état vide

private struct CollectionHeader: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let rows = app.browser.rows
        let covers = distinctCovers(rows)
        HStack(alignment: .bottom, spacing: 18) {
            MosaicView(covers: isAlbum ? Array(covers.prefix(1)) : covers, side: 112)
                .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
            VStack(alignment: .leading, spacing: 4) {
                Text(kind).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(app.currentTitle).font(.largeTitle.bold()).lineLimit(2)
                if let details { Text(details).font(.title3).foregroundStyle(.secondary) }
                Text(Formats.summary(rows)).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            HStack(spacing: 8) {
                if case .smartPlaylist(let id) = app.browser.section, let list = app.library.smartPlaylist(id) {
                    Button("Règles…", systemImage: "gearshape") { app.sheet = .smartPlaylist(list) }.buttonStyle(.glass)
                }
                Button("Exporter…", systemImage: "square.and.arrow.up") { app.showExport() }.buttonStyle(.glass)
                Button("Lire", systemImage: "play.fill") {
                    if let id = app.browser.rowIDs.first { app.player.play(id, in: app.browser.rowIDs) }
                }
                .buttonStyle(.glassProminent)
            }
            .controlSize(.large)
            .disabled(rows.isEmpty)
        }
        .padding(20)
        .background { HeaderBackdrop(row: covers.first) }
        .clipped()
    }

    private var isAlbum: Bool { if case .album = app.browser.section { true } else { false } }

    private var kind: String {
        switch app.browser.section {
        case .album: String(localized: "ALBUM")
        case .artist: String(localized: "ARTISTE")
        case .genre: String(localized: "GENRE")
        case .smartPlaylist: String(localized: "PLAYLIST INTELLIGENTE")
        default: String(localized: "PLAYLIST")
        }
    }

    private var details: String? {
        guard case .album(let key) = app.browser.section else { return nil }
        let year = app.browser.rows.map(\.year).max() ?? 0
        return year > 0 ? "\(key.artist) · \(String(year))" : key.artist
    }

    private func distinctCovers(_ rows: [TrackRow]) -> [TrackRow] {
        var seen: Set<String> = []
        return Array(rows.filter { $0.cover.map { seen.insert($0.hash).inserted } ?? false }.prefix(4))
    }
}

/// La pochette, floue, colore le fond de l'en-tête.
private struct HeaderBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    let row: TrackRow?

    var body: some View {
        if let row {
            GeometryReader { geometry in
                ArtworkView(row: row, side: geometry.size.width, radius: 0)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .blur(radius: 60, opaque: true)
                    .saturation(1.5)
                    .opacity(colorScheme == .dark ? 0.45 : 0.22)
            }
            .background(.background)
        }
    }
}

private struct MissingFilterBar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var browser = app.browser
        HStack(spacing: 8) {
            Text("Sans :").foregroundStyle(.secondary)
            ForEach(MissingInfo.allCases) { info in
                Toggle(info.label, isOn: Binding(
                    get: { browser.missingFilter.contains(info) },
                    set: { if $0 { browser.missingFilter.insert(info) } else { browser.missingFilter.remove(info) } }
                ))
                .toggleStyle(.button)
                .buttonBorderShape(.capsule)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

private struct EmptyListView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if !app.browser.search.isEmpty {
            ContentUnavailableView.search(text: app.browser.search)
        } else {
            switch app.browser.section {
            case .unsaved: ContentUnavailableView("Tout est enregistré", systemImage: "checkmark.circle")
            case .incomplete: ContentUnavailableView("Rien à compléter", systemImage: "checkmark.circle")
            case .duplicates: ContentUnavailableView("Aucun doublon", systemImage: "checkmark.circle")
            case .playlist(let id):
                ContentUnavailableView("Playlist vide", systemImage: "music.note.list", description: Text("Dépose des morceaux ici ou sur son nom, à gauche."))
                    .contentShape(.rect)
                    .dropDestination(for: URL.self) { urls, _ in
                        Task { await app.library.addFiles(urls, toPlaylist: id) }
                        return true
                    }
            default: ContentUnavailableView("Aucun morceau", systemImage: "music.note")
            }
        }
    }
}
