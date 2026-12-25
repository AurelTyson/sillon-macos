import SwiftUI

struct SmartPlaylistEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var list: SmartPlaylist

    init(list: SmartPlaylist) { _list = State(initialValue: list) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("Nom", text: $list.name).font(.title3).textFieldStyle(.roundedBorder)
            HStack(spacing: 6) {
                Text("Morceaux qui respectent")
                Picker("Règles", selection: $list.matchesAll) {
                    Text("toutes").tag(true)
                    Text("au moins une").tag(false)
                }
                .labelsHidden().fixedSize()
                Text(list.matchesAll ? "les règles :" : "des règles :")
            }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach($list.rules) { $rule in
                        RuleRow(rule: $rule, canRemove: list.rules.count > 1) { list.rules.removeAll { $0.id == rule.id } }
                    }
                }
                .padding(2)
            }
            HStack {
                Button("Ajouter une règle", systemImage: "plus") { list.rules.append(.init()) }
                Spacer()
                Text(Formats.tracks(app.library.tracks.count { list.matches($0) })).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                GuideLink(.playlists)
                Spacer()
                Button("Annuler", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Enregistrer") {
                    app.library.saveSmartPlaylist(list)
                    app.browser.section = .smartPlaylist(list.id)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(list.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 580, height: 380)
    }
}

private struct RuleRow: View {
    @Binding var rule: SmartPlaylist.Rule
    let canRemove: Bool
    let onRemove: () -> Void

    var body: some View {
        HStack {
            Picker("Champ", selection: $rule.subject) {
                ForEach(SmartPlaylist.Subject.allCases) { Text($0.label).tag($0) }
            }
            .frame(width: 180)
            Picker("Condition", selection: $rule.comparison) {
                ForEach(SmartPlaylist.Comparison.available(for: rule.subject.kind)) { Text($0.label).tag($0) }
            }
            .frame(width: 140)
            if rule.subject.kind == .presence {
                Spacer()
            } else {
                TextField("Valeur", text: $rule.value).textFieldStyle(.roundedBorder)
            }
            Button("Supprimer la règle", systemImage: "minus.circle", action: onRemove)
                .labelStyle(.iconOnly).buttonStyle(.borderless).disabled(!canRemove)
        }
        .labelsHidden()
        .onChange(of: rule.subject) {
            let available = SmartPlaylist.Comparison.available(for: rule.subject.kind)
            if !available.contains(rule.comparison) { rule.comparison = available[0] }
        }
    }
}
