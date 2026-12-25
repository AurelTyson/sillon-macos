import SwiftUI
import TagKit
import UniformTypeIdentifiers

/// Le didacticiel du premier lancement : cinq pages, dont deux où l'on essaie pour de vrai.
struct TutorialView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var page = Page.welcome
    @State private var trial = TutorialTrial()

    enum Page: Int, CaseIterable, Identifiable {
        case welcome, adding, editing, batch, next

        var id: Self { self }

        var title: String {
            switch self {
            case .welcome: String(localized: "Bienvenue dans Sillon")
            case .adding: String(localized: "Ajoute ta musique")
            case .editing: String(localized: "Corrige plusieurs morceaux d’un coup")
            case .batch: String(localized: "Laisse Sillon faire le tri")
            case .next: String(localized: "Et quand tout est propre")
            }
        }

        var text: String {
            switch self {
            case .welcome:
                String(localized: "Titres, artistes, pochettes, paroles : Sillon corrige et range les informations de ta musique. ")
                    + String(localized: "Ce tour prend une minute, et tu peux tout essayer : les morceaux d’exemple n’existent pas.")
            case .adding:
                String(localized: "Dépose un dossier dans la fenêtre, ou choisis-le avec ⌘O. Tes fichiers restent où ils sont. ")
                    + String(localized: "Sillon suit le dossier : les morceaux que tu y mets plus tard apparaissent tout seuls.")
            case .editing:
                String(localized: "Ces trois morceaux sont sélectionnés : tape un nom d’album, il va dans les trois. ")
                    + String(localized: "Le point signale ce qui n’est pas enregistré. Rien n’est écrit dans tes fichiers avant ⌘S, et ⌘Z annule.")
            case .batch:
                String(localized: "Ces fichiers n’ont aucun tag, seulement un nom. Active les étapes pour voir ce que Sillon en tire. ")
                    + String(localized: "Dans l’app, sélectionne des morceaux et tape ⌘B : l’aperçu montre tout avant d’appliquer.")
            case .next:
                String(localized: "Le guide explique tout en détail. Ouvre-le avec ⌘?, ou depuis le menu Aide : tu y retrouveras aussi ce didacticiel.")
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch page {
                case .welcome: Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 180, height: 180).accessibilityHidden(true)
                case .adding: AddingPicture()
                case .editing: EditingTrial(trial: $trial)
                case .batch: BatchTrial(trial: $trial)
                case .next: NextSteps()
                }
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background.secondary)
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text(page.title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                Text(page.text).foregroundStyle(.secondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .frame(maxWidth: .infinity, minHeight: 124, alignment: .topLeading)
            footer
        }
        .frame(width: 680, height: 540)
        // Quitter pendant le premier tour ne doit pas demander de le finir.
        .presentationPreventsAppTermination(false)
    }

    private var isLast: Bool { page == Page.allCases.last }
    private var needsMusic: Bool { app.library.tracks.isEmpty }

    private var footer: some View {
        HStack {
            // À la fin, il ne reste rien à passer. Invisible, le bouton répond encore à la touche Échap.
            Button(isLast ? "Plus tard" : "Passer", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
                .opacity(isLast && !needsMusic ? 0 : 1)
                .accessibilityHidden(isLast && !needsMusic)
            Spacer()
            if page != .welcome { Button("Précédent") { turn(by: -1) } }
            if !isLast {
                Button("Continuer") { turn(by: 1) }.keyboardShortcut(.defaultAction)
            } else if needsMusic {
                Button("Choisir ma musique…") {
                    app.afterSheet = app.chooseFiles
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            } else {
                Button("Terminer") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .overlay { PageDots(page: page) }
        .padding(20)
    }

    private func turn(by offset: Int) {
        guard let next = Page(rawValue: page.rawValue + offset) else { return }
        withAnimation(.snappy(duration: 0.25)) { page = next }
    }
}

private struct PageDots: View {
    let page: TutorialView.Page

    var body: some View {
        HStack(spacing: 7) {
            ForEach(TutorialView.Page.allCases) { item in
                Circle().fill(item == page ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary)).frame(width: 7, height: 7)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Page \(page.rawValue + 1) sur \(TutorialView.Page.allCases.count)")
    }
}

// MARK: - Pages

/// Un dossier qui se pose dans la fenêtre.
private struct AddingPicture: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasLanded = false

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(for: .folder)).resizable().frame(width: 96, height: 96)
                .offset(y: hasLanded ? 0 : -60)
                .opacity(hasLanded ? 1 : 0)
            Label("Déposer pour ajouter", systemImage: "plus.circle.fill").font(.title3.bold()).foregroundStyle(.tint)
            Text("MP3, M4A, FLAC, WAV et AIFF").foregroundStyle(.secondary)
        }
        .frame(width: 420, height: 220)
        .background(.tint.opacity(0.08), in: .rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.tint, style: StrokeStyle(lineWidth: 3, dash: [10, 6])) }
        .accessibilityHidden(true)
        .onAppear { withAnimation(reduceMotion ? nil : .bouncy(duration: 0.6).delay(0.25)) { hasLanded = true } }
    }
}

/// On tape un album, il va dans les trois morceaux, puis on enregistre.
private struct EditingTrial: View {
    @Binding var trial: TutorialTrial
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 2) {
                ForEach(Array(zip(trial.edited, trial.saved)), id: \.0.id) { item, saved in TrialRow(item: item, isDirty: item != saved) }
            }
            HStack(spacing: 10) {
                Text("Album").foregroundStyle(.secondary)
                TextField("Album", text: $trial.album, prompt: Text("Marée haute")).labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .focused($isFocused)
                Button("Annuler") { trial.revert() }.keyboardShortcut("z").disabled(trial.dirtyCount == 0)
                Button(trial.dirtyCount > 0 ? "Enregistrer (\(trial.dirtyCount))" : "Enregistrer") { trial.save() }
                    .keyboardShortcut("s").disabled(trial.dirtyCount == 0)
            }
        }
        .onAppear { isFocused = true }
    }
}

/// Une ligne sélectionnée, comme dans le tableau de l'app.
private struct TrialRow: View {
    let item: BatchItem
    let isDirty: Bool

    var body: some View {
        HStack(spacing: 10) {
            ArtworkView(row: nil, side: 28).accessibilityHidden(true)
            Text(item.tags[.title]).fontWeight(.medium).frame(width: 150, alignment: .leading)
            Text(item.tags[.artist]).foregroundStyle(.secondary).frame(width: 130, alignment: .leading)
            Text(item.tags[.album].isEmpty ? String(localized: "Sans album") : item.tags[.album])
                .foregroundStyle(item.tags[.album].isEmpty ? .tertiary : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Circle().fill(.tint).frame(width: 7, height: 7).opacity(isDirty ? 1 : 0)
                .accessibilityLabel("Modifié").accessibilityHidden(!isDirty)
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.tint.opacity(0.14), in: .rect(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }
}

/// Trois étapes à activer, et leur résultat sur des fichiers sans tag.
private struct BatchTrial: View {
    @Binding var trial: TutorialTrial

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 10) {
                ForEach(TutorialTrial.Step.allCases) { step in
                    Toggle(step.operation.label, systemImage: step.operation.symbol, isOn: Binding(
                        get: { trial.steps.contains(step) },
                        set: { isOn in
                            withAnimation(.snappy) {
                                if isOn { trial.steps.insert(step) } else { trial.steps.remove(step) }
                            }
                        }
                    ))
                    .toggleStyle(.button)
                    .buttonBorderShape(.capsule)
                }
            }
            .controlSize(.large)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 18, verticalSpacing: 11) {
                GridRow { ForEach([String(localized: "Fichier"), String(localized: "Piste"), String(localized: "Artiste"), String(localized: "Titre")], id: \.self) { Text($0) } }
                    .font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(trial.processed) { item in
                    Divider()
                    GridRow {
                        Text(item.url.lastPathComponent).font(.callout.monospaced()).foregroundStyle(.secondary).fixedSize()
                        value(item.tags[.trackNumber]).monospacedDigit()
                        value(item.tags[.artist])
                        value(item.tags[.title]).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .lineLimit(1)
            .padding(16)
            .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 10))
        }
    }

    private func value(_ text: String) -> some View {
        Text(text.isEmpty ? "—" : text)
            .foregroundStyle(text.isEmpty ? .tertiary : .primary)
            .contentTransition(.opacity)
    }
}

private struct NextSteps: View {
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            card(String(localized: "Playlists"), "music.note.list", "⌘N", String(localized: "À la main ou avec des règles, à exporter en M3U."))
            card(String(localized: "Ranger"), "folder", "⇧⌘L", String(localized: "Tes fichiers vont dans des dossiers par artiste et par album."))
            card(String(localized: "Baladeur"), "sdcard", "⇧⌘D", String(localized: "Ta musique part sur une carte SD ou une clé."))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func card(_ title: String, _ symbol: String, _ keys: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 28)).foregroundStyle(.tint).frame(height: 36).accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                Text(keys).foregroundStyle(.secondary)
            }
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}
