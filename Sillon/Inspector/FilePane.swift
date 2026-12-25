import SwiftUI
import TagKit

/// Le fichier lui-même : son nom, son format, et ce qu'il contient d'autre que du texte.
struct FilePane: View {
    @Environment(AppModel.self) private var app
    let ids: [UUID]

    var body: some View {
        let tracks = app.library.tracks(ids)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let track = tracks.first, tracks.count == 1 {
                    if let problem = track.problem {
                        Label(problem, systemImage: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor)
                        Button("Retrouver le fichier…") { app.relocate([track.id]) }
                    }
                    nameEditor(track)
                    details(track)
                } else {
                    summary(tracks)
                }
                HStack {
                    Button("Afficher dans le Finder") { app.reveal(ids) }
                    Button("Renommer…") { app.sheet = .batch(ids, [.rename(pattern: NamePattern.standard)]) }
                }
                .controlSize(.small)
                binaries(tracks)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func nameEditor(_ track: Track) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            FieldLabel(String(localized: "Nom du fichier"), isChanged: track.url != track.saved.url)
            HStack(spacing: 4) {
                DraftField(label: String(localized: "Nom du fichier"), value: .same(track.url.deletingPathExtension().lastPathComponent)) { text in
                    let name = NamePattern.component(text)
                    guard !name.isEmpty else { return }
                    app.library.type([track.id], key: "fileName") { snapshot in
                        let url = snapshot.url
                        snapshot.url = url.deletingLastPathComponent()
                            .appending(path: "\(name).\(url.pathExtension)", directoryHint: .notDirectory)
                    }
                }
                Text(".\(track.url.pathExtension)").foregroundStyle(.secondary)
            }
            Text(track.url.deletingLastPathComponent().path(percentEncoded: false))
                .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
        }
    }

    private func details(_ track: Track) -> some View {
        let info = track.info
        return Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 7) {
            line(String(localized: "Format"), info.format.rawValue)
            line(String(localized: "Durée"), Formats.time(info.duration))
            let bitrate = String(localized: "\(info.bitrate) kbit/s"), depth = String(localized: "\(info.bitDepth) bits")
            line(String(localized: "Débit"), info.isVariableBitrate ? "\(bitrate) (variable)" : bitrate)
            line(String(localized: "Échantillonnage"), "\((Double(info.sampleRate) / 1000).formatted()) kHz" + (info.bitDepth > 0 ? " · \(depth)" : ""))
            line(String(localized: "Canaux"), info.channels == 1 ? String(localized: "Mono") : info.channels == 2 ? String(localized: "Stéréo") : "\(info.channels)")
            line(String(localized: "Tags"), info.tagKinds)
            line(String(localized: "Encodeur"), info.encoder)
            line(String(localized: "Taille"), Formats.size(track.fileSize))
            line(String(localized: "Modifié"), track.modified.formatted(date: .long, time: .shortened))
            line(String(localized: "Ajouté"), track.added.formatted(date: .long, time: .shortened))
        }
        .font(.callout)
    }

    private func summary(_ tracks: [Track]) -> some View {
        let formats = Dictionary(grouping: tracks, by: \.info.format).map { "\($0.value.count) \($0.key.rawValue)" }.sorted()
        return Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 7) {
            line(String(localized: "Morceaux"), tracks.count.formatted())
            line(String(localized: "Formats"), formats.joined(separator: ", "))
            line(String(localized: "Durée"), Formats.longTime(tracks.reduce(0) { $0 + $1.info.duration }))
            line(String(localized: "Taille"), Formats.size(tracks.reduce(0) { $0 + $1.fileSize }))
            line(String(localized: "Dossiers"), Set(tracks.map { $0.url.deletingLastPathComponent() }).count.formatted())
        }
        .font(.callout)
    }

    @ViewBuilder private func line(_ label: String, _ value: String) -> some View {
        if !value.isEmpty {
            GridRow {
                Text(label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                Text(value).textSelection(.enabled)
            }
        }
    }

    /// Données binaires (Serato, Traktor, identifiants…) : gardées telles quelles, ou supprimées.
    @ViewBuilder private func binaries(_ tracks: [Track]) -> some View {
        let items = tracks.flatMap(\.tags.binaries)
        let keys = Dictionary(grouping: items, by: \.key).sorted { $0.key < $1.key }
        if !keys.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Données non textuelles").font(.headline)
                ForEach(keys, id: \.key) { key, items in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(key).font(.callout.monospaced())
                            Text([items.first?.detail ?? "", Formats.size(items.reduce(0) { $0 + $1.byteCount })].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Supprimer \(key)", systemImage: "trash") {
                            app.library.edit(ids, named: String(localized: "Supprimer des données")) { $0.binaries.removeAll { $0.key == key } }
                        }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                }
            }
        }
    }
}
