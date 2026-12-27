import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var app
    @State private var playlistToDelete: Playlist?

    var body: some View {
        @Bindable var browser = app.browser
        List(selection: Binding(get: { selected }, set: { if let section = $0 { browser.section = section } })) {
            Section("Bibliothèque") {
                item(.tracks, "Morceaux", "music.note")
                item(.albums, "Albums", "square.stack")
                item(.artists, "Artistes", "music.microphone")
                item(.genres, "Genres", "guitars")
                item(.recent, "Ajouts récents", "clock")
                item(.statistics, "Statistiques", "chart.bar.xaxis")
            }
            Section("À ranger") {
                item(.unsaved, "Non enregistrés", "pencil.circle", count: app.library.dirtyCount)
                item(.incomplete, "À compléter", "questionmark.circle", count: browser.incompleteCount)
                item(.duplicates, "Doublons", "square.on.square", count: browser.duplicateCount)
            }
            Section("Playlists") {
                ForEach(app.library.playlists) { list in
                    PlaylistItem(app: app, list: list)
                        .tag(Browser.Section.playlist(list.id))
                        .contextMenu { playlistMenu(list) }
                }
                .onMove { app.library.movePlaylists(from: $0, to: $1) }
                ForEach(app.library.smartPlaylists) { list in
                    Label(list.name, systemImage: "gearshape")
                        .tag(Browser.Section.smartPlaylist(list.id))
                        .contextMenu {
                            Button("Modifier les règles…") { app.sheet = .smartPlaylist(list) }
                            Button("Supprimer", role: .destructive) { app.library.deleteSmartPlaylist(list.id) }
                        }
                }
            }
            if !app.library.folders.isEmpty {
                Section("Dossiers suivis") {
                    ForEach(app.library.folders, id: \.self) { url in
                        Label(url.lastPathComponent, systemImage: "folder")
                            .tag(Browser.Section.folder(url))
                            .contextMenu {
                                Button("Ranger ce dossier…") { app.showOrganize(url) }
                                Button("Afficher dans le Finder") { NSWorkspace.shared.open(url) }
                                Button("Ne plus suivre ce dossier") { app.library.removeFolder(url, withTracks: false) }
                                Button("Retirer le dossier et ses morceaux", role: .destructive) { app.library.removeFolder(url, withTracks: true) }
                            }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            Menu {
                Button("Playlist") { app.createPlaylist(with: []) }
                Button("Playlist intelligente…") { app.sheet = .smartPlaylist(SmartPlaylist(name: String(localized: "Playlist intelligente"))) }
            } label: {
                Label("Nouvelle playlist", systemImage: "plus")
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        }
        .confirmationDialog(
            "Supprimer « \(playlistToDelete?.name ?? "") » ?",
            isPresented: Binding(get: { playlistToDelete != nil }, set: { if !$0 { playlistToDelete = nil } }),
            presenting: playlistToDelete
        ) { list in
            Button("Supprimer", role: .destructive) {
                if browser.section == .playlist(list.id) { browser.section = .tracks }
                app.library.deletePlaylist(list.id)
            }
        } message: { _ in
            Text("Les morceaux restent dans la bibliothèque.")
        }
    }

    /// Dans un album ouvert depuis les vignettes, « Albums » reste sélectionné.
    private var selected: Browser.Section? { app.browser.parent ?? app.browser.section }

    /// `badge` avant `tag` : dans l'autre ordre, la liste ne voit plus l'étiquette, et la ligne ne se laisse pas choisir.
    private func item(_ section: Browser.Section, _ title: LocalizedStringKey, _ symbol: String, count: Int = 0) -> some View {
        Label(title, systemImage: symbol).badge(count).tag(section)
    }

    @ViewBuilder private func playlistMenu(_ list: Playlist) -> some View {
        Button("Renommer") { app.renamedPlaylist = list.id }
        Button("Dupliquer") { app.library.createPlaylist(named: list.name, with: list.trackIDs) }
        Button("Exporter en M3U…") { app.exportPlaylists([list.id]) }
        Divider()
        Button("Supprimer…", role: .destructive) { playlistToDelete = list }
    }
}

/// Une playlist : on y dépose des morceaux, et son nom se change sur place.
private struct PlaylistItem: View {
    // En paramètre, comme dans les cellules du tableau : voir `TitleCell`.
    let app: AppModel
    let list: Playlist
    @State private var name = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        Label {
            if app.renamedPlaylist == list.id {
                TextField("Nom", text: $name)
                    .focused($isFocused)
                    .onSubmit(commit)
                    .onExitCommand { app.renamedPlaylist = nil }
                    .onChange(of: isFocused) { if !isFocused { commit() } }
                    .onAppear {
                        name = list.name
                        isFocused = true
                    }
            } else {
                Text(list.name)
            }
        } icon: {
            Image(systemName: "music.note.list")
        }
        .badge(list.trackIDs.count)
        .dropDestination(for: URL.self) { urls, _ in
            Task { await app.library.addFiles(urls, toPlaylist: list.id) }
            return true
        }
    }

    private func commit() {
        guard app.renamedPlaylist == list.id else { return }
        app.renamedPlaylist = nil
        let name = name.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty, name != list.name { app.library.updatePlaylist(list.id, named: String(localized: "Renommer la playlist")) { $0.name = name } }
    }
}
