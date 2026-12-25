import SwiftUI
import TagKit

/// Complète un ou plusieurs albums depuis Internet, l'un après l'autre.
struct CompletionView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var completions: [AlbumCompletion]
    @State private var position = 0

    init(tracks: [Track]) {
        _completions = State(initialValue: AlbumCompletion.albums(in: tracks).map { AlbumCompletion(tracks: $0) })
    }

    var body: some View {
        let completion = completions[position]
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                EditionPicker(completion: completion).frame(width: 350)
                Divider()
                CompletionPreview(completion: completion)
            }
            Divider()
            footer(completion)
        }
        .frame(width: 1040, height: 680)
        .onChange(of: position, initial: true) {
            let next = completions[position]
            if !next.album.isEmpty, !next.hasSearched { next.search() }
        }
        .onDisappear { completions.forEach { $0.stop() } }
    }

    private func footer(_ completion: AlbumCompletion) -> some View {
        let result = completion.result
        return HStack(spacing: 12) {
            GuideLink(.online)
            Text("Rien n’est écrit dans les fichiers avant ⌘S.").font(.callout).foregroundStyle(.secondary)
            Spacer()
            if completions.count > 1 { Text("Album \(position + 1) sur \(completions.count)").monospacedDigit().foregroundStyle(.secondary) }
            Button("Annuler", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            if position + 1 < completions.count { Button("Passer") { advance() } }
            Button(result.isEmpty ? "Appliquer" : "Appliquer à \(Formats.tracks(result.count))") {
                app.library.apply(result, named: String(localized: "Compléter depuis Internet"))
                advance()
            }
            .keyboardShortcut(.defaultAction)
            // Tant que la pochette arrive, appliquer la laisserait de côté sans le dire.
            .disabled(result.isEmpty || completion.isLoadingCover)
        }
        .padding(16)
    }

    private func advance() {
        completions[position].stop()
        if position + 1 < completions.count { position += 1 } else { dismiss() }
    }
}

// MARK: - Éditions

private struct EditionPicker: View {
    @Bindable var completion: AlbumCompletion

    var body: some View {
        VStack(spacing: 0) {
            search
            Divider()
            editions
        }
    }

    private var search: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Compléter depuis Internet").font(.title3.bold())
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    Text("Artiste").gridColumnAlignment(.trailing)
                    TextField("Artiste", text: $completion.artist)
                }
                GridRow {
                    Text("Album")
                    TextField("Album", text: $completion.album)
                }
            }
            .onSubmit { completion.search() }
            HStack {
                Text("Source : MusicBrainz").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Chercher") { completion.search() }.disabled(completion.artist.isEmpty && completion.album.isEmpty)
            }
        }
        .padding(16)
    }

    private var editions: some View {
        List(selection: Binding(get: { completion.choice }, set: { if let id = $0 { completion.choose(id) } })) {
            ForEach(completion.results) { EditionRow(album: $0, matchesCount: $0.trackCount == completion.tracks.count) }
        }
        .listStyle(.inset)
        .overlay {
            if completion.isSearching {
                ProgressView("Recherche…")
            } else if completion.results.isEmpty {
                if let failure = completion.failure {
                    ContentUnavailableView("Recherche impossible", systemImage: "wifi.exclamationmark", description: Text(failure))
                } else if completion.hasSearched {
                    ContentUnavailableView("Aucun album trouvé", systemImage: "magnifyingglass", description: Text("Essaie avec moins de mots, ou sans l’artiste."))
                } else {
                    ContentUnavailableView("Quel album ?", systemImage: "opticaldisc", description: Text("Écris l’artiste et l’album, puis lance la recherche."))
                }
            }
        }
    }
}

private struct EditionRow: View {
    let album: OnlineAlbum
    let matchesCount: Bool

    var body: some View {
        HStack(spacing: 10) {
            AsyncImage(url: AlbumCatalog.thumbnail(of: album)) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: "opticaldisc").foregroundStyle(.tertiary).frame(maxWidth: .infinity, maxHeight: .infinity).background(.quaternary)
            }
            .frame(width: 44, height: 44)
            .clipShape(.rect(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 1) {
                Text(album.title).lineLimit(1)
                Text(album.artist).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                Text("\(Formats.tracks(album.trackCount)) · \(album.summary)").font(.caption)
                    .foregroundStyle(matchesCount ? .secondary : .tertiary).lineLimit(2)
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Aperçu

private struct CompletionPreview: View {
    @Bindable var completion: AlbumCompletion

    var body: some View {
        VStack(spacing: 0) {
            if let release = completion.release {
                ReleaseHeader(completion: completion, release: release)
                Divider()
                changes(release)
            } else if completion.choice != nil, completion.failure == nil {
                ProgressView("Lecture de l’album…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if completion.choice != nil, let failure = completion.failure {
                ContentUnavailableView("Album illisible", systemImage: "wifi.exclamationmark", description: Text(failure))
            } else {
                ContentUnavailableView(
                    "Aperçu", systemImage: "eye", description: Text("Choisis une édition : ce qu’elle change s’affiche ici avant d’être appliqué.")
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func changes(_ release: OnlineRelease) -> some View {
        let preview = completion.preview
        return List {
            if !preview.shared.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Pour tous les morceaux").font(.headline)
                    ChangeLines(lines: preview.shared)
                }
                .padding(.vertical, 5)
            }
            ForEach(completion.tracks) { track in
                CompletionRow(completion: completion, release: release, track: track, lines: preview.own[track.id])
            }
        }
        .listStyle(.inset)
        .alternatingRowBackgrounds()
    }
}

private struct ReleaseHeader: View {
    @Bindable var completion: AlbumCompletion
    let release: OnlineRelease

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            covers
            VStack(alignment: .leading, spacing: 4) {
                Text(release.album.title).font(.title2.bold()).lineLimit(2)
                Text([release.album.artist, release.originalDate, release.genre].filter { !$0.isEmpty }.joined(separator: " · ")).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                HStack {
                    Picker("Remplir", selection: $completion.replaces) {
                        Text("Ce qui manque").tag(false)
                        Text("Tout, en remplaçant").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    Menu("Champs") {
                        ForEach(AlbumCompletion.Part.allCases) { part in
                            Toggle(part.label, isOn: Binding(
                                get: { completion.parts.contains(part) },
                                set: { if $0 { completion.parts.insert(part) } else { completion.parts.remove(part) } }
                            ))
                        }
                    }
                    .fixedSize()
                }
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
    }

    /// La pochette actuelle, puis celle de l'édition.
    private var covers: some View {
        HStack(spacing: 8) {
            ArtworkView(row: completion.tracks.first?.row, side: 96, radius: 8)
            Image(systemName: "arrow.right").foregroundStyle(.tertiary)
            ZStack {
                ArtworkView(artwork: completion.cover, url: completion.tracks.first?.saved.url, side: 96, radius: 8)
                if completion.isLoadingCover { ProgressView().controlSize(.small) }
            }
            .help(completion.coverFailure ?? "")
            .overlay(alignment: .bottomTrailing) {
                if completion.coverFailure != nil { Image(systemName: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor).padding(4) }
            }
        }
    }
}

private struct CompletionRow: View {
    @Bindable var completion: AlbumCompletion
    let release: OnlineRelease
    let track: Track
    /// `nil` quand le morceau ne change pas du tout.
    let lines: [BatchChange.Line]?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.row.displayTitle).font(.headline).lineLimit(1)
                    Text("\(track.saved.url.lastPathComponent) · \(Formats.time(track.info.duration))").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Picker("Piste", selection: $completion.pairs[track.id]) {
                    Text("Laisser tel quel").tag(String?.none)
                    Divider()
                    ForEach(release.tracks) { Text(title(of: $0)).tag(Optional($0.id)) }
                }
                .labelsHidden()
                .frame(maxWidth: 290, alignment: .trailing)
            }
            if let lines {
                if !lines.isEmpty { ChangeLines(lines: lines) }
            } else if completion.pairs[track.id] == nil {
                Text("Piste non reconnue : choisis-la à droite.").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Rien à compléter.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 5)
    }

    private func title(of online: OnlineRelease.Track) -> String {
        let number = release.discCount > 1 ? "\(online.disc)-\(online.number)" : "\(online.number)"
        return "\(number). \(online.title)" + (online.duration > 0 ? " (\(Formats.time(online.duration)))" : "")
    }
}
