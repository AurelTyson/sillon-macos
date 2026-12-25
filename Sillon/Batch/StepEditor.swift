import SwiftUI
import TagKit

/// Réglages d'une étape. Chaque cas reconstruit l'opération à partir de ses valeurs.
struct StepEditor: View {
    @Binding var operation: BatchOperation

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch operation {
            case .set(let field, let value):
                FieldPicker("Champ", field: bind(field) { .set(field: $0, value: value) })
                PatternField(text: bind(value) { .set(field: field, value: $0) }, prompt: "Texte ou {jetons}", offersFileName: true)

            case .clear(let fields):
                FieldsMenu(fields: bind(fields) { .clear(fields: $0) }, emptyLabel: "Choisir les champs")

            case .replace(let fields, let find, let replacement, let isRegex, let matchesCase):
                FieldsMenu(fields: bind(fields) {
                    .replace(fields: $0, find: find, with: replacement, isRegex: isRegex, matchesCase: matchesCase)
                }, emptyLabel: "Tous les champs texte")
                TextField("Rechercher", text: bind(find) {
                    .replace(fields: fields, find: $0, with: replacement, isRegex: isRegex, matchesCase: matchesCase)
                })
                TextField("Remplacer par", text: bind(replacement) {
                    .replace(fields: fields, find: find, with: $0, isRegex: isRegex, matchesCase: matchesCase)
                })
                HStack {
                    Toggle("Expression régulière", isOn: bind(isRegex) {
                        .replace(fields: fields, find: find, with: replacement, isRegex: $0, matchesCase: matchesCase)
                    })
                    Toggle("Respecter la casse", isOn: bind(matchesCase) {
                        .replace(fields: fields, find: find, with: replacement, isRegex: isRegex, matchesCase: $0)
                    })
                }
                if !find.isEmpty, BatchEngine.expression(find, isRegex: isRegex, matchesCase: matchesCase) == nil {
                    Warning("Cette expression régulière est incorrecte.")
                }

            case .changeCase(let fields, let letterCase):
                FieldsMenu(fields: bind(fields) { .changeCase(fields: $0, letterCase) }, emptyLabel: "Tous les champs texte")
                Picker("Casse", selection: bind(letterCase) { .changeCase(fields: fields, $0) }) {
                    ForEach(LetterCase.allCases, id: \.self) { Text($0.label).tag($0) }
                }

            case .cleanup(let options):
                CleanupEditor(options: bind(options) { .cleanup($0) })

            case .number(let start, let digits, let setsTotal, let restarts):
                HStack {
                    Stepper("À partir de \(start)", value: bind(start) {
                        .number(start: $0, digits: digits, setsTotal: setsTotal, restartsPerAlbum: restarts)
                    }, in: 0...999)
                    Spacer()
                    Picker("Chiffres", selection: bind(digits) {
                        .number(start: start, digits: $0, setsTotal: setsTotal, restartsPerAlbum: restarts)
                    }) {
                        ForEach(1...3, id: \.self) { Text(String(repeating: "0", count: $0 - 1) + "1").tag($0) }
                    }
                    .fixedSize()
                }
                Toggle("Remplir aussi le nombre de pistes", isOn: bind(setsTotal) {
                    .number(start: start, digits: digits, setsTotal: $0, restartsPerAlbum: restarts)
                })
                Toggle("Recommencer à chaque album", isOn: bind(restarts) {
                    .number(start: start, digits: digits, setsTotal: setsTotal, restartsPerAlbum: $0)
                })
                Note("Dans l’ordre où les morceaux sont affichés.")

            case .copy(let source, let target):
                FieldPicker("De", field: bind(source) { .copy(from: $0, to: target) })
                FieldPicker("Vers", field: bind(target) { .copy(from: source, to: $0) })

            case .swap(let first, let second):
                FieldPicker("Entre", field: bind(first) { .swap($0, second) })
                FieldPicker("Et", field: bind(second) { .swap(first, $0) })

            case .readFileName(let pattern):
                PatternField(text: bind(pattern) { .readFileName(pattern: $0) }, prompt: "Modèle du nom", offersSkip: true)
                Note("Un « / » dans le modèle lit aussi les dossiers : {artiste}/{album}/{piste} - {titre}")

            case .rename(let pattern):
                PatternField(text: bind(pattern) { .rename(pattern: $0) }, prompt: "Modèle du nom", offersFileName: true)
                Note("Un « / » range dans des sous-dossiers, à partir du dossier actuel. {piste:2} donne 01, 02…")

            case .setArtwork(let artwork):
                HStack(spacing: 10) {
                    ArtworkView(artwork: artwork, url: URL(filePath: "/"), side: 56, radius: 6)
                    Text("\(artwork.width) × \(artwork.height) · \(Formats.size(artwork.byteCount))").foregroundStyle(.secondary)
                }

            case .resizeArtwork(let side, let quality):
                Picker("Côté maximal", selection: bind(side) { .resizeArtwork(side: $0, quality: quality) }) {
                    ForEach([300, 500, 600, 800, 1000, 1400], id: \.self) { Text("\($0) pixels").tag($0) }
                }
                LabeledContent("Qualité") {
                    Slider(value: bind(quality) { .resizeArtwork(side: side, quality: $0) }, in: 0.5...1)
                }

            case .removeArtwork:
                Note("Toutes les images sont retirées des fichiers.")
            }
        }
        .textFieldStyle(.roundedBorder)
    }

    private func bind<Value>(_ value: Value, _ make: @escaping (Value) -> BatchOperation) -> Binding<Value> {
        Binding(get: { value }, set: { operation = make($0) })
    }
}

private struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

private struct Warning: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Label(text, systemImage: "exclamationmark.triangle.fill").font(.caption).symbolRenderingMode(.multicolor) }
}

private struct FieldPicker: View {
    let label: String
    @Binding var field: TagField

    init(_ label: String, field: Binding<TagField>) {
        self.label = label
        _field = field
    }

    var body: some View {
        Picker(label, selection: $field) { ForEach(TagField.allCases) { Text($0.label).tag($0) } }
    }
}

/// Choix de plusieurs champs. Une liste vide a son propre sens, donné par `emptyLabel`.
/// Une bulle plutôt qu'un menu, qui se refermerait à chaque case cochée.
private struct FieldsMenu: View {
    @Binding var fields: [TagField]
    let emptyLabel: String
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: {
            HStack {
                Text(fields.isEmpty ? emptyLabel : fields.map(\.label).joined(separator: ", ")).lineLimit(1)
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(.secondary)
            }
        }
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Button(emptyLabel) { fields = [] }.buttonStyle(.link).disabled(fields.isEmpty)
                    ForEach(TagField.allCases) { field in
                        Toggle(field.label, isOn: Binding(
                            get: { fields.contains(field) },
                            set: { if $0 { fields.append(field) } else { fields.removeAll { $0 == field } } }
                        ))
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: 250, height: 340)
        }
    }
}

/// Texte avec des jetons comme `{artiste}`, qu'un menu insère à la fin.
private struct PatternField: View {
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
                token("Année", NamePattern.yearToken)
                if offersFileName { token("Nom du fichier", NamePattern.fileNameToken) }
                if offersSkip { token("Partie à ignorer", NamePattern.skipToken) }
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

private struct CleanupEditor: View {
    @Binding var options: CleanupOptions

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Toggle("Espaces en trop", isOn: $options.trimsSpaces)
            Toggle("Accents abîmés (« Ã© » → « é »)", isOn: $options.repairsAccents)
            Toggle("Tirets bas en espaces", isOn: $options.replacesUnderscores)
            Toggle("« feat. » de l’artiste vers le titre", isOn: $options.movesFeaturing)
            Toggle("Zéros devant les numéros", isOn: $options.stripsLeadingZeros)
            Toggle("Commentaires", isOn: $options.removesComments)
            Toggle("Restes de logiciels et données privées", isOn: $options.removesLeftovers)
        }
    }
}
