import SwiftUI
import TagKit

/// Saisie d'un modèle de nom, avec le menu des jetons.
struct PatternField: View {
    @Binding var text: String
    let prompt: String
    var offersFileName = false
    var offersSkip = false

    private static let common: [TagField] = [.title, .artist, .albumArtist, .album, .trackNumber, .discNumber, .genre, .bpm, .initialKey]

    var body: some View {
        HStack {
            TextField(prompt, text: $text)
            Menu("Jetons") {
                ForEach(Self.common) { token($0.label, $0.token) }
                token(String(localized: "Année"), NamePattern.yearToken)
                if offersFileName { token(String(localized: "Nom du fichier"), NamePattern.fileNameToken) }
                if offersSkip { token(String(localized: "Partie à ignorer"), NamePattern.skipToken) }
                Menu("Autres") {
                    ForEach(TagField.allCases.filter { !Self.common.contains($0) }) { token($0.label, $0.token) }
                }
            }
            .fixedSize()
        }
        let unknown = NamePattern(text).unknownTokens
        if !unknown.isEmpty { Warning("Jeton inconnu : \(unknown.map { "{\($0)}" }.joined(separator: ", "))") }
    }

    private func token(_ label: String, _ token: String) -> some View {
        Button(label) { text += "{\(token)}" }
    }
}

/// Choix d'un rangement parmi les modèles proposés, ou écrit à la main.
struct LayoutPicker: View {
    @Binding var pattern: String
    @State private var isCustom = false

    var body: some View {
        Picker("Modèle", selection: selection) {
            ForEach(FileLayout.presets) { Text($0.label).tag($0.pattern) }
            Divider()
            Text("Personnalisé").tag("")
        }
        if selection.wrappedValue.isEmpty {
            PatternField(text: $pattern, prompt: String(localized: "Modèle"), offersFileName: true)
            Note("Un « / » crée un dossier. {piste:2} donne 01, 02…")
        }
    }

    private var selection: Binding<String> {
        Binding {
            // Un modèle gardé dans une autre langue reste celui de la liste.
            isCustom ? "" : FileLayout.presets.first { NamePattern($0.pattern) == NamePattern(pattern) }?.pattern ?? ""
        } set: { new in
            isCustom = new.isEmpty
            if !new.isEmpty { pattern = new }
        }
    }
}

struct Note: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View { Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

struct Warning: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View { Label(text, systemImage: "exclamationmark.triangle.fill").font(.caption).symbolRenderingMode(.multicolor) }
}
