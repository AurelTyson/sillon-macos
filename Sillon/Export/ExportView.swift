import SwiftUI
import TagKit
import UniformTypeIdentifiers

struct ExportView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var items: [ExportItem]
    @State private var preview = ""
    @State private var progress: Double?
    @AppStorage("exportFormat") private var format = M3U.Options.Format.m3u8
    @AppStorage("exportPaths") private var paths = M3U.Options.Paths.relative
    @AppStorage("exportExtended") private var isExtended = true
    @AppStorage("exportWindows") private var forWindows = false
    @AppStorage("exportCopies") private var copiesFiles = false

    init(items: [ExportItem]) { _items = State(initialValue: items) }

    private var exporter: PlaylistExporter {
        // À côté des copies, seul un chemin relatif suit le dossier déplacé.
        PlaylistExporter(options: .init(format: format, paths: copiesFiles ? .relative : paths, isExtended: isExtended, forWindows: forWindows))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Form {
                    Section(items.count > 1 ? "\(items.count) playlists" : "Playlist") {
                        ForEach($items) { $item in
                            HStack {
                                TextField("Nom", text: $item.name).labelsHidden()
                                Text(Formats.tracks(item.trackIDs.count)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Section("Format") {
                        Picker("Fichier", selection: $format) {
                            Text("M3U8 (UTF-8)").tag(M3U.Options.Format.m3u8)
                            Text("M3U (anciens lecteurs)").tag(M3U.Options.Format.m3u)
                        }
                        Picker("Chemins", selection: $paths) {
                            Text("Relatifs à la playlist").tag(M3U.Options.Paths.relative)
                            Text("Absolus").tag(M3U.Options.Paths.absolute)
                        }
                        .disabled(copiesFiles)
                        Toggle("Titres et durées (#EXTINF)", isOn: $isExtended)
                        Toggle("Pour Windows (« \\ » et fins de ligne)", isOn: $forWindows)
                    }
                    Section {
                        Toggle("Copier aussi les morceaux", isOn: $copiesFiles)
                    } footer: {
                        Text("Pour une clé USB, une voiture ou un baladeur : les fichiers vont dans un dossier à côté de la playlist.")
                    }
                }
                .formStyle(.grouped)
                .frame(width: 400)
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Aperçu").font(.headline)
                    ScrollView([.horizontal, .vertical]) {
                        Text(preview).font(.callout.monospaced()).textSelection(.enabled).fixedSize()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .defaultScrollAnchor(.topLeading)
                    .padding(10)
                    .background(.background.secondary, in: .rect(cornerRadius: 8))
                    if hasPendingNames {
                        Label("Des fichiers renommés ne sont pas encore enregistrés : la playlist utilise leur nom actuel sur le disque.", systemImage: "info.circle")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(16)
            }
            Divider()
            HStack {
                GuideLink(.export)
                if let progress { ProgressView(value: progress).frame(width: 220) }
                Spacer()
                Button("Annuler", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Exporter…", action: export).keyboardShortcut(.defaultAction).disabled(progress != nil || lists.allSatisfy(\.entries.isEmpty))
            }
            .padding(16)
        }
        .frame(width: 880, height: 520)
        .task(id: PreviewKey(name: items.first?.name ?? "", options: exporter.options)) { refreshPreview() }
    }

    private struct PreviewKey: Equatable {
        let name: String
        let options: M3U.Options
    }

    private var hasPendingNames: Bool { items.contains { app.library.tracks($0.trackIDs).contains { $0.url != $0.saved.url } } }

    private var lists: [PlaylistExporter.List] {
        items.map { item in
            .init(name: item.name, entries: app.library.tracks(item.trackIDs).filter { $0.problem == nil }.map { track in
                M3U.Entry(url: track.saved.url, title: track.row.displayTitle, artist: track.row.artist, duration: track.info.duration)
            })
        }
    }

    /// L'aperçu place la playlist à côté de la musique, là où l'on propose de l'enregistrer.
    private func refreshPreview() {
        guard let list = lists.first else { return }
        let data = exporter.data(for: list, in: suggestedFolder)
        preview = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? ""
    }

    private var suggestedFolder: URL {
        app.library.folders.first ?? lists.first?.entries.first?.url.deletingLastPathComponent() ?? .musicDirectory
    }

    // MARK: - Export

    private func export() {
        if copiesFiles || lists.count > 1 {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            panel.prompt = "Exporter ici"
            panel.directoryURL = suggestedFolder
            guard panel.runModal() == .OK, let folder = panel.url, confirmsReplacing(in: folder) else { return }
            Task { await export(to: folder) }
        } else if let list = lists.first {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = exporter.fileName(for: list)
            panel.directoryURL = suggestedFolder
            guard panel.runModal() == .OK, let file = panel.url else { return }
            finish(files: [file], failures: attempt(list.name) { try exporter.write(list, to: file) })
        }
    }

    private func export(to folder: URL) async {
        var files: [URL] = [], failures: [TrackFiles.Failure] = []
        let lists = lists, exporter = exporter
        let total = Double(max(1, lists.reduce(0) { $0 + $1.entries.count }))
        var done = 0
        progress = 0
        for list in lists {
            let start = done
            if copiesFiles {
                do {
                    failures += try await exporter.copy(list, to: folder) { count in
                        await MainActor.run { progress = Double(start + count) / total }
                    }
                } catch {
                    failures.append(.init(name: list.name, reason: error.localizedDescription))
                }
            } else {
                failures += attempt(list.name) { try exporter.write(list, to: folder.appending(path: exporter.fileName(for: list))) }
            }
            done += list.entries.count
            files.append(folder.appending(path: exporter.fileName(for: list)))
        }
        progress = nil
        finish(files: files, failures: failures)
    }

    private func attempt(_ name: String, _ work: () throws -> Void) -> [TrackFiles.Failure] {
        do {
            try work()
            return []
        } catch {
            return [.init(name: name, reason: error.localizedDescription)]
        }
    }

    private func confirmsReplacing(in folder: URL) -> Bool {
        let existing = lists.map(exporter.fileName).filter { TrackFiles.exists(folder.appending(path: $0)) }
        guard !existing.isEmpty else { return true }
        let alert = NSAlert()
        alert.messageText = existing.count > 1 ? "Remplacer \(existing.count) playlists ?" : "Remplacer « \(existing[0]) » ?"
        alert.informativeText = "Ce dossier contient déjà \(existing.joined(separator: ", "))."
        alert.addButton(withTitle: "Remplacer").hasDestructiveAction = true
        alert.addButton(withTitle: "Annuler")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func finish(files: [URL], failures: [TrackFiles.Failure]) {
        dismiss()
        if failures.isEmpty {
            NSWorkspace.shared.activateFileViewerSelecting(files)
        } else {
            app.library.report = .init(title: "L’export est incomplet", failures: failures)
        }
    }
}
