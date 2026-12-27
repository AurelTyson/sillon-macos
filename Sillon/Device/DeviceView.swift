import SwiftUI
import TagKit

/// Copie la bibliothèque, ou quelques playlists, sur une carte SD, une clé ou un baladeur.
struct DeviceView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @AppStorage("baladeurDossier") private var folderName = "Music"
    @AppStorage("baladeurModele") private var pattern = FileLayout.presets[0].pattern
    @AppStorage("baladeurMP3") private var onlyMP3 = false
    @AppStorage("baladeurConvertit") private var converts = false
    @AppStorage("baladeurDebit") private var bitrate = 256
    @AppStorage("baladeurAnciensTags") private var usesOldTags = true
    @AppStorage("baladeurRetire") private var removesOthers = false
    @AppStorage("baladeurPlaylists") private var playlistFormat = "m3u8"
    @State private var copiesEverything = true
    @State private var chosenLists: Set<UUID> = []

    private var device: DeviceSync { app.device }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                settings.frame(width: 420).disabled(device.isCopying || device.outcome != nil)
                Divider()
                DevicePreview().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            footer
        }
        .frame(width: 1000, height: 660)
        .interactiveDismissDisabled(device.isCopying)
        .onAppear {
            device.reset()
            device.refreshVolumes()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in device.refreshVolumes() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in device.refreshVolumes() }
        .task(id: Settings(copier: copier, ids: items.map(\.id), isDone: device.outcome != nil)) {
            guard device.outcome == nil else { return }
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            await device.prepare(copier, items)
        }
    }

    private struct Settings: Equatable {
        let copier: DeviceCopier?
        let ids: [UUID]
        let isDone: Bool
    }

    // MARK: - Ce qui part

    private var lists: [DeviceCopier.List] {
        let all = app.library.playlists.map { (id: $0.id, name: $0.name, tracks: $0.trackIDs) } + app.library.smartPlaylists.map { list in
            let rows = app.library.tracks.filter { list.matches($0) }.map(\.row).sorted { $0.albumOrder < $1.albumOrder }
            return (id: list.id, name: list.name, tracks: rows.map(\.id))
        }
        return all.filter { copiesEverything || chosenLists.contains($0.id) }.map { .init(name: $0.name, trackIDs: $0.tracks) }
    }

    private var candidates: [Track] {
        let tracks = copiesEverything ? app.library.tracks : {
            let wanted = Set(lists.flatMap(\.trackIDs))
            return app.library.tracks.filter { wanted.contains($0.id) }
        }()
        return tracks.filter { $0.problem == nil }
    }

    /// Ce qui est sur le disque : une modification en attente ne part pas.
    private var items: [DeviceCopier.Item] {
        candidates.filter { !onlyMP3 || $0.info.format == .mp3 }.map {
            .init(
                id: $0.id, file: $0.saved.url, tags: $0.saved.tags, size: $0.fileSize, modified: $0.modified,
                duration: $0.info.duration, isLossless: $0.info.format.isLossless
            )
        }
    }

    /// Ce que deviennent les morceaux qui ne sont pas des MP3.
    private enum OtherFormats { case asIs, converted, skipped }

    private var otherFormats: Binding<OtherFormats> {
        Binding {
            onlyMP3 ? .skipped : converts ? .converted : .asIs
        } set: { choice in
            onlyMP3 = choice == .skipped
            converts = choice == .converted
        }
    }

    private var copier: DeviceCopier? {
        guard let destination = device.destination else { return nil }
        let name = folderName.split(separator: "/").map { FileLayout.portable(String($0)) }.joined(separator: "/")
        return DeviceCopier(
            folder: name.isEmpty ? destination : destination.appending(path: name, directoryHint: .isDirectory),
            options: .init(
                layout: FileLayout(pattern: NamePattern(pattern), isPortable: true), usesOldTags: usesOldTags,
                bitrate: converts && !onlyMP3 ? bitrate : nil, removesOthers: removesOthers,
                playlists: DeviceCopier.PlaylistStyle(rawValue: playlistFormat)
            ),
            root: device.root
        )
    }

    // MARK: - Réglages

    private var settings: some View {
        Form {
            Section("Destination") {
                destinationPicker
                TextField("Dossier", text: $folderName, prompt: Text("À la racine"))
            }
            Section("Morceaux") {
                Picker("Copier", selection: $copiesEverything) {
                    Text("Toute la bibliothèque").tag(true)
                    Text("Des playlists").tag(false)
                }
                if !copiesEverything { listChoice }
                formatChoice
            }
            Section("Rangement sur le support") {
                LayoutPicker(pattern: $pattern)
                Picker("Playlists", selection: $playlistFormat) {
                    Text("Ne pas copier").tag("")
                    Text("M3U8").tag("m3u8")
                    Text("M3U (anciens lecteurs)").tag("m3u")
                    Text("Pour TempoTec et HiBy").tag("hiby")
                }
                if playlistFormat == "hiby" { Note("Elles vont dans le dossier « playlist_data », à la racine du support : ces baladeurs ne cherchent que là.") }
            }
            Section {
                Toggle("Tags pour anciens baladeurs (ID3v2.3)", isOn: $usesOldTags)
                Toggle("Retirer ce qui n’est plus dans la liste", isOn: $removesOthers)
            } footer: {
                Note("Sillon ne retire que des morceaux qu’il a copiés lui-même. Tes fichiers sur le Mac ne changent pas.")
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var formatChoice: some View {
        let others = candidates.count { $0.info.format != .mp3 }, lossless = candidates.count { $0.info.format.isLossless }
        if others > 0 {
            Picker("Autres formats que MP3", selection: otherFormats) {
                Text("Copier tels quels").tag(OtherFormats.asIs)
                Text("Convertir en AAC").tag(OtherFormats.converted)
                Text("Ne pas copier").tag(OtherFormats.skipped)
            }
            switch otherFormats.wrappedValue {
            case .asIs: Note("\(Formats.tracks(others)) dans un autre format : vérifie que ton baladeur sait les lire.")
            case .skipped: Note("\(Formats.tracks(others)) dans un autre format, laissés de côté.")
            case .converted:
                Picker("Qualité", selection: $bitrate) {
                    ForEach(AACEncoder.bitrates, id: \.self) { Text("\($0) kbit/s").tag($0) }
                }
                Note("\(Formats.tracks(lossless)) sans perte à convertir (FLAC, WAV, AIFF, Apple Lossless). Le reste part tel quel, et rien ne change sur le Mac.")
            }
        }
    }

    @ViewBuilder private var destinationPicker: some View {
        if device.volumes.isEmpty, device.destination == nil {
            Label("Branche ta carte SD, ta clé ou ton baladeur : il apparaîtra ici.", systemImage: "sdcard")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else {
            @Bindable var device = device
            Picker("Copier sur", selection: $device.destination) {
                if device.destination == nil { Text("Choisir").tag(URL?.none) }
                ForEach(device.volumes) { Text("\($0.name) (\(Formats.size($0.available)) libres)").tag(URL?.some($0.url)) }
                if let other = device.destination, !device.volumes.contains(where: { $0.url == other }) {
                    Text(other.lastPathComponent).tag(URL?.some(other))
                }
            }
        }
        Button("Choisir un dossier…", action: chooseFolder)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Copier ici")
        if panel.runModal() == .OK, let url = panel.url { device.destination = url }
    }

    @ViewBuilder private var listChoice: some View {
        let lists = app.library.playlists.map { ($0.id, $0.name) } + app.library.smartPlaylists.map { ($0.id, $0.name) }
        if lists.isEmpty { Note("Tu n’as pas encore de playlist.") }
        ForEach(lists, id: \.0) { id, name in
            Toggle(name, isOn: Binding { chosenLists.contains(id) } set: { isOn in
                if isOn { chosenLists.insert(id) } else { chosenLists.remove(id) }
            })
        }
    }

    // MARK: - Actions

    private var footer: some View {
        HStack(spacing: 12) {
            GuideLink(.device)
            if app.library.dirtyCount > 0, !device.isCopying, device.outcome == nil {
                Label("Des modifications ne sont pas enregistrées : la copie prend les fichiers tels qu’ils sont sur le disque.", systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if device.isCopying {
                Button("Arrêter", role: .cancel) { device.stop() }.keyboardShortcut(.cancelAction)
            } else if let outcome = device.outcome {
                if outcome.interruption != nil { Button("Reprendre…") { device.reset() } }
                if device.canEject { Button("Éjecter", systemImage: "eject") { if device.eject() { dismiss() } } }
                Button("Terminé") { dismiss() }.keyboardShortcut(.defaultAction)
            } else {
                Button("Annuler", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(label) { device.start(with: lists) }.keyboardShortcut(.defaultAction).disabled(!canStart)
            }
        }
        .padding(16)
    }

    private var label: String {
        guard let plan = device.plan else { return String(localized: "Copier") }
        if plan.isEmpty { return String(localized: "Mettre à jour les playlists") }
        return plan.copies.isEmpty ? String(localized: "Mettre à jour") : String(localized: "Copier \(Formats.tracks(plan.copies.count))")
    }

    private var canStart: Bool {
        guard let plan = device.plan, device.isPrepared(for: copier, items), plan.shortage == 0, NamePattern(pattern).unknownTokens.isEmpty else { return false }
        return !plan.isEmpty || (!playlistFormat.isEmpty && plan.upToDate > 0 && !lists.isEmpty)
    }
}

/// La moitié droite : ce qui va se passer, où en est la copie, puis son bilan.
private struct DevicePreview: View {
    @Environment(AppModel.self) private var app
    private var device: DeviceSync { app.device }

    var body: some View {
        if let problem = device.problem {
            ContentUnavailableView("Ce support n’est pas accessible", systemImage: "exclamationmark.triangle", description: Text(problem))
        } else if let outcome = device.outcome {
            OutcomeView(outcome: outcome, destination: device.destinationName)
        } else if let progress = device.progress, let plan = device.plan {
            CopyProgressView(progress: progress, plan: plan)
        } else if let plan = device.plan {
            PlanView(plan: plan, destination: device.destinationName)
        } else if device.destination == nil {
            ContentUnavailableView(
                "Aucun support choisi", systemImage: "sdcard",
                description: Text("Branche une carte SD, une clé ou un baladeur, ou choisis un dossier.")
            )
        } else {
            ProgressView()
        }
    }
}

private struct PlanView: View {
    let plan: DeviceCopier.Plan
    let destination: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Aperçu").font(.title3.bold())
                    Spacer()
                    Text(summary).foregroundStyle(.secondary)
                }
                if plan.shortage > 0 {
                    Label("Il manque \(Formats.size(plan.shortage)) sur « \(destination) ».", systemImage: "exclamationmark.triangle.fill")
                        .symbolRenderingMode(.multicolor)
                }
                if plan.others > 0 { Note("\(Formats.tracks(plan.others)) d’une copie précédente, hors de cette liste : rien n’y touche.") }
            }
            .padding(16)
            if plan.paths.isEmpty {
                ContentUnavailableView("Aucun morceau à copier", systemImage: "music.note", description: Text("Choisis au moins une playlist qui contient des morceaux."))
            } else if plan.isEmpty {
                ContentUnavailableView("Le support est à jour", systemImage: "checkmark.circle", description: Text("Tous les morceaux y sont déjà."))
            } else {
                List {
                    if !plan.removals.isEmpty {
                        Section("À retirer") { ForEach(plan.removals, id: \.self) { PathText(path: $0).strikethrough() } }
                    }
                    if !plan.copies.isEmpty {
                        Section("À copier") {
                            ForEach(plan.copies) { copy in
                                HStack {
                                    PathText(path: copy.path)
                                    Spacer()
                                    if copy.isConverted { Text("en AAC").font(.caption).foregroundStyle(.tint) }
                                    Text(copy.isConverted ? "≈ \(Formats.size(copy.size))" : Formats.size(copy.size)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                                }
                            }
                        }
                    }
                }
                .listStyle(.inset)
                .alternatingRowBackgrounds()
            }
        }
    }

    private var summary: String {
        var parts: [String] = []
        if !plan.copies.isEmpty { parts.append(String(localized: "\(plan.copies.count.formatted()) à copier (\(Formats.size(plan.bytes)))")) }
        if !plan.removals.isEmpty { parts.append(String(localized: "\(plan.removals.count.formatted()) à retirer")) }
        if plan.upToDate > 0 { parts.append(String(localized: "\(plan.upToDate.formatted()) déjà à jour")) }
        return parts.joined(separator: " · ")
    }
}

private struct CopyProgressView: View {
    let progress: DeviceCopier.Progress
    let plan: DeviceCopier.Plan

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "sdcard.fill").font(.system(size: 52)).foregroundStyle(.tint).symbolEffect(.pulse)
            Text("\(min(progress.files + 1, plan.copies.count).formatted()) sur \(Formats.tracks(plan.copies.count))").font(.title2.bold()).monospacedDigit()
            ProgressView(value: Double(progress.bytes), total: Double(max(1, plan.bytes)))
            HStack {
                PathText(path: progress.path)
                Spacer()
                Text("\(Formats.size(progress.bytes)) sur \(Formats.size(plan.bytes))").foregroundStyle(.secondary).monospacedDigit()
            }
            .font(.callout)
        }
        .padding(40)
    }
}

private struct OutcomeView: View {
    let outcome: DeviceCopier.Outcome
    let destination: String

    var body: some View {
        VStack(spacing: 12) {
            let isComplete = outcome.interruption == nil && outcome.failures.isEmpty
            Image(systemName: isComplete ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 52)).foregroundStyle(isComplete ? .green : .yellow)
            Text(outcome.interruption == nil ? "« \(destination) » est à jour" : "La copie n’est pas finie").font(.title2.bold())
            Text(summary).foregroundStyle(.secondary)
            if let interruption = outcome.interruption { Text(interruption).multilineTextAlignment(.center) }
            if !outcome.failures.isEmpty {
                List(outcome.failures) { failure in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(failure.name)
                        Text(failure.reason).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .listStyle(.bordered)
            }
        }
        .padding(32)
    }

    private var summary: String {
        var parts = [String(localized: "\(outcome.copied) morceaux copiés")]
        if outcome.removed > 0 { parts.append(String(localized: "\(outcome.removed) retirés")) }
        if outcome.playlists > 0 { parts.append(String(localized: "\(outcome.playlists) playlists")) }
        return parts.joined(separator: " · ")
    }
}
