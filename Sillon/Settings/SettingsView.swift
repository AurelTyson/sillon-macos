import SwiftUI
import TagKit

struct SettingsView: View {
    private enum Pane: String { case writing, assistant, updates }

    @AppStorage("ongletReglages") private var pane = Pane.writing

    var body: some View {
        TabView(selection: $pane) {
            Tab("Écriture", systemImage: "square.and.pencil", value: .writing) { WritingSettings() }
            Tab("Assistant IA", systemImage: "sparkles", value: .assistant) { AssistantSettings() }
            Tab("Mises à jour", systemImage: "arrow.down.circle", value: .updates) { UpdateSettings() }
        }
        .frame(width: 520, height: 300)
        .scenePadding()
    }
}

private struct WritingSettings: View {
    @AppStorage(Preferences.id3VersionKey) private var version = WriteOptions.ID3Version.keep
    @AppStorage(Preferences.id3v1Key) private var id3v1 = WriteOptions.ID3v1Policy.updateIfPresent
    @AppStorage(Preferences.keepDateKey) private var keepsDate = false

    var body: some View {
        Form {
            Section {
                Picker("Version des tags ID3", selection: $version) {
                    Text("Garder celle du fichier").tag(WriteOptions.ID3Version.keep)
                    Text("ID3v2.3, la plus compatible").tag(WriteOptions.ID3Version.v23)
                    Text("ID3v2.4, la plus récente").tag(WriteOptions.ID3Version.v24)
                }
                Picker("Ancien tag ID3v1", selection: $id3v1) {
                    Text("Mettre à jour s’il existe").tag(WriteOptions.ID3v1Policy.updateIfPresent)
                    Text("Toujours écrire").tag(WriteOptions.ID3v1Policy.always)
                    Text("Retirer").tag(WriteOptions.ID3v1Policy.remove)
                }
            } footer: {
                Text("Pour les MP3, WAV et AIFF. Choisis ID3v2.3 si un autoradio ou un vieux lecteur n’affiche pas tes tags.")
            }
            Section {
                Toggle("Garder la date de modification des fichiers", isOn: $keepsDate)
            }
        }
        .formStyle(.grouped)
    }
}

private struct UpdateSettings: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var updater = app.updater
        Form {
            Section {
                Toggle("Vérifier chaque jour", isOn: $updater.checksAutomatically)
                Toggle("Télécharger et installer sans demander", isOn: $updater.downloadsAutomatically)
                    .disabled(!updater.checksAutomatically)
            }
            Section {
                LabeledContent("Version") { Text(version).textSelection(.enabled) }
                LabeledContent("Dernière vérification") {
                    if let date = updater.lastCheck { Text(date, format: .relative(presentation: .named)) } else { Text("Jamais") }
                }
                Button("Rechercher maintenant") { updater.check() }.disabled(!updater.canCheck)
            }
        }
        .formStyle(.grouped)
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] ?? "?") (\(info?["CFBundleVersion"] ?? "?"))"
    }
}
