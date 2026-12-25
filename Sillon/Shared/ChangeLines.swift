import SwiftUI
import TagKit

/// L'avant et l'après d'un morceau, un champ par ligne.
struct ChangeLines: View {
    let lines: [BatchChange.Line]

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 3) {
            ForEach(lines) { ChangeLine(line: $0) }
        }
    }
}

private struct ChangeLine: View {
    let line: BatchChange.Line

    var body: some View {
        GridRow {
            Text(line.label).font(.caption).foregroundStyle(.secondary).gridColumnAlignment(.trailing).frame(width: 96, alignment: .trailing)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if !line.before.isEmpty {
                    Text(visible(line.before)).strikethrough(color: .red.opacity(0.6)).foregroundStyle(.secondary)
                    Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.tertiary)
                }
                if line.after.isEmpty { Text("vide").italic().foregroundStyle(.secondary) } else { Text(visible(line.after)) }
            }
            .lineLimit(2)
        }
    }

    /// Les espaces en trop se voient.
    private func visible(_ text: String) -> String { text.replacing("  ", with: "␣␣") }
}
