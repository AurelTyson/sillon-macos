import SwiftUI
import TagKit

/// Range un dossier de musique d'après les tags, après avoir montré ce qui bouge.
struct OrganizeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var folder: URL
    @State private var plan: FolderOrganizer.Plan?
    /// Réglages pour lesquels `plan` a été calculé.
    @State private var planned: Settings?
    @State private var problem: String?
    @State private var isRunning = false
    @AppStorage("rangementModele") private var pattern = FileLayout.presets[0].pattern
    @AppStorage("rangementIncomplets") private var movesIncomplete = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                form.frame(width: 400)
                Divider()
                preview.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            footer
        }
        .frame(width: 1000, height: 600)
        .interactiveDismissDisabled(isRunning)
        .task(id: settings) { await refresh() }
    }

    private struct Settings: Equatable {
        let folder: URL
        let pattern: String
        let movesIncomplete: Bool
        let revision: Int
    }

    private var settings: Settings {
        Settings(folder: folder, pattern: pattern, movesIncomplete: movesIncomplete, revision: app.library.revision)
    }

    private var organizer: FolderOrganizer {
        FolderOrganizer(root: folder, layout: FileLayout(pattern: NamePattern(pattern)), movesIncomplete: movesIncomplete)
    }

    private func refresh() async {
        guard !isRunning else { return }
        // Laisse finir la frappe avant de recalculer.
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        let current = settings
        let items = app.library.tracks.filter { $0.problem == nil }.map { FolderOrganizer.Item(id: $0.id, file: $0.saved.url, tags: $0.tags) }
        do {
            let new = try await organizer.plan(items)
            guard !Task.isCancelled else { return }
            plan = new
            planned = current
            problem = nil
        } catch {
            plan = nil
            problem = error.localizedDescription
        }
    }

    private var form: some View {
        Form {
            Section("Dossier") {
                Picker("Ranger", selection: $folder) {
                    ForEach(app.library.folders, id: \.self) { Text($0.lastPathComponent).tag($0) }
                }
                Note("\((folder.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath)")
            }
            Section("Rangement") { LayoutPicker(pattern: $pattern) }
            Section {
                Toggle("Ranger aussi les morceaux incomplets", isOn: $movesIncomplete)
            } footer: {
                Note("\(incompleteNote)")
            }
            Section {} footer: {
                Note("Seuls les morceaux bougent. Les images, textes et playlists M3U posés à côté restent en place, avec leur dossier.")
            }
        }
        .formStyle(.grouped)
    }

    private var incompleteNote: String {
        let count = plan?.incomplete ?? 0
        if count == 0 { return String(localized: "Aucun morceau de ce dossier n’a de tag manquant pour ce modèle.") }
        let subject = String(localized: "\(Formats.tracks(count)) sans artiste, album ou titre")
        return movesIncomplete
            ? String(localized: "\(subject) : ils iront dans « Artiste inconnu » ou « Album inconnu ».")
            : String(localized: "\(subject) : ils restent où ils sont. La rubrique « À compléter » aide à les corriger.")
    }

    @ViewBuilder private var preview: some View {
        if let problem {
            ContentUnavailableView("Ce dossier n’est pas lisible", systemImage: "exclamationmark.triangle", description: Text(problem))
        } else if let plan, plan.moves.isEmpty {
            ContentUnavailableView("Tout est déjà rangé", systemImage: "checkmark.circle", description: Text("Aucun fichier ne change de place."))
        } else if let plan {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Aperçu").font(.title3.bold())
                    Spacer()
                    Text("\(Formats.tracks(plan.moves.count)) à déplacer, \(plan.inPlace) déjà en place").foregroundStyle(.secondary)
                }
                .padding(16)
                List(plan.moves) { move in
                    VStack(alignment: .leading, spacing: 3) {
                        PathText(path: move.to)
                        Text(move.from).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    .padding(.vertical, 3)
                }
                .listStyle(.inset)
                .alternatingRowBackgrounds()
            }
        } else {
            ProgressView()
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            GuideLink(.organize)
            if app.library.dirtyCount > 0 {
                Label("Les modifications en attente des morceaux déplacés seront enregistrées aussi.", systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if isRunning { ProgressView().controlSize(.small) }
            Button("Annuler", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction).disabled(isRunning)
            Button(plan.map { $0.moves.isEmpty ? "Ranger" : "Ranger \(Formats.tracks($0.moves.count))" } ?? "Ranger") { run() }
                .keyboardShortcut(.defaultAction)
                .disabled(plan?.moves.isEmpty ?? true || planned != settings || isRunning || app.library.activity != nil || !NamePattern(pattern).unknownTokens.isEmpty)
        }
        .padding(16)
    }

    private func run() {
        guard let plan else { return }
        isRunning = true
        Task {
            await app.library.organize(plan, in: folder)
            dismiss()
        }
    }
}

/// Un chemin dont le nom de fichier ressort.
struct PathText: View {
    let path: String

    var body: some View {
        let folder = (path as NSString).deletingLastPathComponent
        Text("\(Text(folder.isEmpty ? "" : "\(folder)/").foregroundStyle(.secondary))\(Text((path as NSString).lastPathComponent).fontWeight(.medium))")
            .lineLimit(1).truncationMode(.head)
            .help(path)
    }
}
