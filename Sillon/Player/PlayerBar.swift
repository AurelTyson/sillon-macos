import SwiftUI

struct PlayerBar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var player = app.player
        HStack(spacing: 14) {
            ArtworkView(row: player.track?.row, side: 42, radius: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(player.track?.row.displayTitle ?? "").font(.headline).lineLimit(1)
                Text(player.track?.row.artist ?? "").font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: 170, alignment: .leading)
            .contentShape(.rect)
            .onTapGesture { if let id = player.current { app.browser.selection = [id] } }

            HStack(spacing: 4) {
                Button("Précédent", systemImage: "backward.fill") { player.previous() }
                Button(player.isPlaying ? "Pause" : "Lire", systemImage: player.isPlaying ? "pause.fill" : "play.fill") { player.toggle() }
                    .font(.title2)
                    .frame(width: 32)
                Button("Suivant", systemImage: "forward.fill") { player.next() }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)

            NumberLabel(player.time)
            Waveform(peaks: player.waveform, progress: player.duration > 0 ? player.time / player.duration : 0) {
                player.seek(to: $0 * player.duration)
            }
            .frame(height: 30)
            NumberLabel(player.duration)

            Image(systemName: "speaker.wave.2.fill").foregroundStyle(.secondary).font(.caption)
            Slider(value: $player.volume).frame(width: 70).controlSize(.mini).accessibilityLabel("Volume")
            Button("Fermer le lecteur", systemImage: "xmark") { player.stop() }
                .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary)
        }
        .padding(.leading, 10)
        .padding(.trailing, 18)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

private struct NumberLabel: View {
    let seconds: Double

    init(_ seconds: Double) { self.seconds = seconds }

    var body: some View { Text(Formats.time(seconds)).font(.caption).monospacedDigit().foregroundStyle(.secondary) }
}

/// Forme d'onde cliquable, qui sert de barre d'avancement.
private struct Waveform: View {
    let peaks: [Float]
    let progress: Double
    let onSeek: (Double) -> Void

    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                let bars = max(1, Int(size.width / 4))
                for bar in 0..<bars {
                    let position = Double(bar) / Double(bars)
                    let peak = peaks.isEmpty ? 0.08 : Double(peaks[min(peaks.count - 1, Int(position * Double(peaks.count)))])
                    let height = max(3, size.height * peak)
                    let rect = CGRect(x: position * size.width, y: (size.height - height) / 2, width: 2.5, height: height)
                    let style: GraphicsContext.Shading = position <= progress ? .style(.tint) : .style(.quaternary)
                    context.fill(Path(roundedRect: rect, cornerRadius: 1.25), with: style)
                }
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { onSeek($0.location.x / geometry.size.width) })
        }
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue("\(Int(progress * 100)) %")
    }
}
