import SwiftUI
import TagKit

/// Fait écouter des morceaux à Shazam et montre ce que chacun y gagne.
struct RecognitionView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var recognition: TrackRecognition

    init(tracks: [Track]) {
        #if DEBUG
        let recognition = CaptureScenario.demoSongs.map { TrackRecognition(tracks: tracks, listen: $0) { _ in CaptureScenario.demoCover } } ?? TrackRecognition(tracks: tracks)
        #else
        let recognition = TrackRecognition(tracks: tracks)
        #endif
        _recognition = State(initialValue: recognition)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            List(recognition.tracks) { RecognitionRow(recognition: recognition, track: $0) }
                .listStyle(.inset)
                .alternatingRowBackgrounds()
            Divider()
            footer
        }
        .frame(width: 820, height: 640)
        .onAppear { recognition.start() }
        .onDisappear { recognition.stop() }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Reconnaître avec Shazam").font(.title3.bold())
                Text("Reconnus : \(recognition.recognizedCount) sur \(recognition.listenedCount)").foregroundStyle(.secondary).monospacedDigit()
                if recognition.isRunning {
                    ProgressView(value: Double(recognition.listenedCount), total: Double(recognition.tracks.count)).frame(width: 220)
                }
            }
            Spacer()
            FillControls(replaces: $recognition.replaces, parts: $recognition.parts, choices: TrackRecognition.choices)
        }
        .padding(16)
    }

    private var footer: some View {
        // Inutile tant que l'écoute dure : le calculer à chaque morceau pèserait sur une grande sélection.
        let result = recognition.isRunning ? [:] : recognition.result
        return HStack(spacing: 12) {
            GuideLink(.online)
            Text("Rien n’est écrit dans les fichiers avant ⌘S.").font(.callout).foregroundStyle(.secondary)
            Spacer()
            if recognition.isRunning {
                Button("Arrêter") { recognition.stop() }
            } else if recognition.listenedCount < recognition.tracks.count || recognition.hasFailures {
                Button("Reprendre l’écoute") { recognition.start() }
            }
            Button("Annuler", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(result.isEmpty ? "Appliquer" : "Appliquer à \(Formats.tracks(result.count))") {
                app.library.apply(result, named: String(localized: "Reconnaître avec Shazam"))
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(result.isEmpty)
        }
        .padding(16)
    }
}

private struct RecognitionRow: View {
    @Bindable var recognition: TrackRecognition
    let track: Track

    var body: some View {
        let status = recognition.statuses[track.id] ?? .waiting
        let completed = recognition.completed(track)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Toggle("Changer ce morceau", isOn: Binding(
                    get: { completed != nil && !recognition.excluded.contains(track.id) },
                    set: { if $0 { recognition.excluded.remove(track.id) } else { recognition.excluded.insert(track.id) } }
                ))
                .labelsHidden()
                .disabled(completed == nil)
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.row.displayTitle).font(.headline).lineLimit(1)
                    Text("\(track.saved.url.lastPathComponent) · \(Formats.time(track.info.duration))").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 16)
                RecognitionStatus(status: status, file: track.saved.url)
            }
            if let completed {
                ChangeLines(lines: BatchChange.lines(from: track.edited, to: completed))
                    .opacity(recognition.excluded.contains(track.id) ? 0.4 : 1)
            } else {
                note(status).font(.caption).foregroundStyle(.secondary).padding(.leading, 26)
            }
        }
        .padding(.vertical, 5)
    }

    /// Pourquoi le morceau reste tel quel.
    @ViewBuilder private func note(_ status: TrackRecognition.Status) -> some View {
        switch status {
        case .found: Text("Rien à compléter.")
        case .failed(let reason): Label(reason, systemImage: "exclamationmark.triangle.fill").symbolRenderingMode(.multicolor)
        case .waiting, .listening, .unknown: EmptyView()
        }
    }
}

/// Où en est l'écoute d'un morceau, et ce que Shazam y a reconnu.
private struct RecognitionStatus: View {
    let status: TrackRecognition.Status
    let file: URL

    var body: some View {
        switch status {
        case .waiting: Text("En attente").foregroundStyle(.tertiary)
        case .listening: ProgressView().controlSize(.small).accessibilityLabel("Écoute en cours")
        case .unknown: Text("Inconnu de Shazam").foregroundStyle(.secondary)
        case .found(let song): found(song)
        // La raison se lit sous le titre.
        case .failed: EmptyView()
        }
    }

    private func found(_ song: OnlineSong) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .trailing, spacing: 1) {
                Text([song.title, song.artist].filter { !$0.isEmpty }.joined(separator: " – ")).lineLimit(1).textSelection(.enabled)
                if song.coverURL != nil, song.cover == nil {
                    Text("Pochette non téléchargée").font(.caption).foregroundStyle(.secondary)
                }
                if let link = song.link { Link("Écouter sur Apple Music", destination: link).font(.caption) }
            }
            if let cover = song.cover { ArtworkView(artwork: cover, url: file, side: 40, radius: 5) }
        }
    }
}
