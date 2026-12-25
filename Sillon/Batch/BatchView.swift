import SwiftUI
import TagKit
import UniformTypeIdentifiers

/// Traitement par lot : des étapes à gauche, ce qu'elles changent à droite, en direct.
struct BatchView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let ids: [UUID]
    @State private var steps: [BatchStep]
    @State private var changes: [BatchChange] = []
    @State private var isRunning = false
    @AppStorage("lotEnregistre") private var savesFiles = false

    init(ids: [UUID], operations: [BatchOperation]) {
        self.ids = ids
        _steps = State(initialValue: operations.map { BatchStep(operation: $0) })
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                BatchStepList(steps: $steps).frame(width: 390)
                Divider()
                BatchPreview(changes: changes, hasSteps: !steps.isEmpty, count: ids.count)
            }
            Divider()
            footer
        }
        .frame(width: 1000, height: 640)
        .task(id: steps) {
            // Laisse finir la frappe avant de recalculer.
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let result = await BatchRunner.preview(steps.map(\.operation), on: snapshots)
            if !Task.isCancelled { changes = result }
        }
    }

    private var snapshots: [(id: UUID, snapshot: Snapshot)] { app.library.tracks(ids).map { ($0.id, $0.edited) } }

    private var footer: some View {
        HStack(spacing: 12) {
            GuideLink(.batch)
            Toggle("Écrire aussitôt dans les fichiers", isOn: $savesFiles)
                .help("Sinon, les modifications attendent ton enregistrement et s’annulent avec ⌘Z.")
            Spacer()
            if isRunning { ProgressView().controlSize(.small) }
            Button("Annuler", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(changes.isEmpty ? "Appliquer" : "Appliquer à \(Formats.tracks(changes.count))") { apply() }
                .keyboardShortcut(.defaultAction)
                .disabled(changes.isEmpty || isRunning)
        }
        .padding(16)
    }

    private func apply() {
        isRunning = true
        let files = Dictionary(app.library.tracks(ids).map { ($0.url, $0.saved.url) }, uniquingKeysWith: { first, _ in first })
        Task {
            let result = await BatchRunner.run(steps.map(\.operation), on: snapshots, files: files)
            app.library.apply(result, named: "Traitement par lot")
            dismiss()
            if savesFiles { await app.library.save(ids) }
        }
    }
}

// MARK: - Étapes

private struct BatchStepList: View {
    @Environment(AppModel.self) private var app
    @Binding var steps: [BatchStep]
    @State private var isNaming = false
    @State private var recipeName = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Étapes").font(.title3.bold())
                Spacer()
                recipeMenu
                addMenu
            }
            .padding(16)
            if steps.isEmpty {
                ContentUnavailableView {
                    Label("Aucune étape", systemImage: "wand.and.stars")
                } description: {
                    Text("Ajoute une ou plusieurs étapes : elles s’enchaînent de haut en bas, et l’aperçu montre le résultat.")
                }
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach($steps) { $step in
                            StepCard(step: $step, position: position(of: step)) { move(step, by: $0) } onRemove: {
                                steps.removeAll { $0.id == step.id }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            }
        }
        .alert("Garder ces étapes comme recette", isPresented: $isNaming) {
            TextField("Nom de la recette", text: $recipeName)
            Button("Enregistrer") {
                let name = recipeName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { app.library.saveRecipe(named: name, reusableOperations) }
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Une recette du même nom est remplacée. L’image d’une étape « Mettre une pochette » n’est pas gardée.")
        }
    }

    /// L'image choisie ne vit que le temps de la session : l'étape n'aurait plus de sens demain.
    private var reusableOperations: [BatchOperation] {
        steps.map(\.operation).filter { if case .setArtwork = $0 { false } else { true } }
    }

    private func position(of step: BatchStep) -> (index: Int, count: Int) {
        (steps.firstIndex { $0.id == step.id } ?? 0, steps.count)
    }

    private func move(_ step: BatchStep, by offset: Int) {
        guard let index = steps.firstIndex(where: { $0.id == step.id }), steps.indices.contains(index + offset) else { return }
        withAnimation(.snappy) { steps.swapAt(index, index + offset) }
    }

    private var addMenu: some View {
        Menu("Ajouter", systemImage: "plus") {
            ForEach(BatchOperation.templates.indices, id: \.self) { group in
                Section {
                    ForEach(BatchOperation.templates[group], id: \.label) { operation in
                        Button(operation.label, systemImage: operation.symbol) { add(operation) }
                    }
                    if group == BatchOperation.templates.count - 1 {
                        Button("Mettre une pochette…", systemImage: "photo", action: addArtwork)
                    }
                }
            }
        }
        .fixedSize()
    }

    private var recipeMenu: some View {
        Menu("Recettes") {
            ForEach(app.library.recipes) { recipe in
                Button(recipe.name) { withAnimation(.snappy) { steps = recipe.operations.map { BatchStep(operation: $0) } } }
            }
            if !app.library.recipes.isEmpty {
                Menu("Supprimer") {
                    ForEach(app.library.recipes) { recipe in Button(recipe.name) { app.library.deleteRecipe(recipe.id) } }
                }
                Divider()
            }
            Button("Garder ces étapes…") { isNaming = true }.disabled(reusableOperations.isEmpty)
        }
        .fixedSize()
    }

    private func add(_ operation: BatchOperation) {
        withAnimation(.snappy) { steps.append(BatchStep(operation: operation)) }
    }

    private func addArtwork() {
        guard let artwork = ImagePicker.choose() else { return }
        add(.setArtwork(artwork))
    }
}

private struct StepCard: View {
    @Binding var step: BatchStep
    let position: (index: Int, count: Int)
    let onMove: (Int) -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label(step.operation.label, systemImage: step.operation.symbol).font(.headline).labelStyle(.titleAndIcon)
                Spacer()
                Button("Monter", systemImage: "chevron.up") { onMove(-1) }.disabled(position.index == 0)
                Button("Descendre", systemImage: "chevron.down") { onMove(1) }.disabled(position.index == position.count - 1)
                Button("Supprimer l’étape", systemImage: "xmark", action: onRemove)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            StepEditor(operation: $step.operation)
        }
        .padding(12)
        .background(.quaternary.opacity(0.45), in: .rect(cornerRadius: 12))
    }
}

// MARK: - Aperçu

private struct BatchPreview: View {
    let changes: [BatchChange]
    let hasSteps: Bool
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Aperçu").font(.title3.bold())
                Spacer()
                Text("\(changes.count) sur \(Formats.tracks(count)) \(changes.count > 1 ? "changent" : "change")").foregroundStyle(.secondary)
            }
            .padding(16)
            if changes.isEmpty {
                ContentUnavailableView(
                    hasSteps ? "Rien ne change" : "Prêt",
                    systemImage: hasSteps ? "equal.circle" : "eye",
                    description: Text(hasSteps ? "Ces étapes laissent les morceaux comme ils sont." : "Le résultat s’affiche ici avant d’être appliqué.")
                )
            } else {
                List(changes) { change in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(change.title).font(.headline).lineLimit(1)
                        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 3) {
                            ForEach(change.lines) { ChangeLine(line: $0) }
                        }
                    }
                    .padding(.vertical, 5)
                }
                .listStyle(.inset)
                .alternatingRowBackgrounds()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                Text(line.after.isEmpty ? "vide" : visible(line.after))
                    .italic(line.after.isEmpty)
                    .foregroundStyle(line.after.isEmpty ? .secondary : .primary)
            }
            .lineLimit(2)
        }
    }

    /// Les espaces en trop se voient.
    private func visible(_ text: String) -> String { text.replacing("  ", with: "␣␣") }
}
