import SwiftUI
import TagKit

struct AppCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let app: AppModel

    private var hasSelection: Bool { !app.browser.selection.isEmpty }

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Rechercher les mises à jour…") { app.updater.check() }.disabled(!app.updater.canCheck)
        }
        CommandGroup(replacing: .newItem) {
            Button("Nouvelle playlist") { app.createPlaylist(with: []) }.keyboardShortcut("n")
            Button("Nouvelle playlist avec la sélection") { app.createPlaylist(with: app.browser.selectedIDs) }
                .keyboardShortcut("n", modifiers: [.command, .shift]).disabled(!hasSelection)
            Button("Nouvelle playlist intelligente…") { app.sheet = .smartPlaylist(SmartPlaylist(name: String(localized: "Playlist intelligente"))) }
                .keyboardShortcut("n", modifiers: [.command, .option])
            Divider()
            Button("Ajouter à la bibliothèque…") { app.chooseFiles() }.keyboardShortcut("o")
            Button("Ranger la bibliothèque…") { app.showOrganize() }
                .keyboardShortcut("l", modifiers: [.command, .shift]).disabled(app.library.folders.isEmpty)
            Button("Actualiser") { Task { await app.library.refresh() } }.keyboardShortcut("r")
        }
        CommandGroup(replacing: .saveItem) {
            Button("Enregistrer les modifications") { Task { await app.library.save() } }
                // Le didacticiel fait essayer ⌘S : il ne doit pas écrire les vrais fichiers.
                .keyboardShortcut("s").disabled(app.library.dirtyCount == 0 || app.isTutorialOpen)
            Button("Annuler les modifications de la sélection") { app.library.revert(app.browser.selectedIDs) }
                .disabled(!app.browser.selectedTracks.contains(where: \.isDirty))
            Divider()
            Button("Exporter en M3U…") { app.showExport() }.keyboardShortcut("e").disabled(app.browser.targetIDs.isEmpty)
            Button("Exporter toutes les playlists…") { app.exportPlaylists(app.library.playlists.map(\.id)) }
                .keyboardShortcut("e", modifiers: [.command, .shift]).disabled(app.library.playlists.isEmpty)
            Button("Copier sur un baladeur…") { app.showDevice() }
                .keyboardShortcut("d", modifiers: [.command, .shift]).disabled(app.library.tracks.isEmpty)
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Copier les tags") { app.copyTags() }.keyboardShortcut("c", modifiers: [.command, .shift]).disabled(!hasSelection)
            Button("Coller les tags") { app.pasteTags() }.keyboardShortcut("v", modifiers: [.command, .shift])
                .disabled(!hasSelection || app.clipboard == nil)
        }
        CommandGroup(after: .sidebar) {
            Button(app.showsInspector ? "Masquer l’éditeur" : "Afficher l’éditeur") { app.showsInspector.toggle() }
                .keyboardShortcut("i", modifiers: [.command, .option])
        }
        CommandGroup(replacing: .help) {
            Button("Guide de Sillon") { openWindow(id: GuideView.windowID) }.keyboardShortcut("?")
            Button("Revoir le didacticiel") {
                openWindow(id: SillonApp.mainWindowID)
                app.sheet = .tutorial
            }
            // Une autre feuille ouverte peut contenir un travail en cours.
            .disabled(app.sheet != nil)
        }
        CommandMenu("Morceau") {
            Button(app.player.isPlaying ? "Pause" : "Lire") {
                if app.player.current == nil, let id = app.browser.selectedIDs.first ?? app.browser.rowIDs.first {
                    app.player.play(id, in: app.browser.rowIDs)
                } else {
                    app.player.toggle()
                }
            }
            .keyboardShortcut("p")
            Button("Suivant") { app.player.next() }.keyboardShortcut(.rightArrow, modifiers: [.command, .option]).disabled(app.player.current == nil)
            Button("Précédent") { app.player.previous() }.keyboardShortcut(.leftArrow, modifiers: [.command, .option]).disabled(app.player.current == nil)
            Divider()
            Button("Traitement par lot…") { app.showBatch() }.keyboardShortcut("b").disabled(app.browser.targetIDs.isEmpty)
            Button("Compléter depuis Internet…") { app.showCompletion() }
                .keyboardShortcut("i", modifiers: [.command, .shift]).disabled(app.browser.targetIDs.isEmpty)
            Button("Reconnaître avec Shazam…") { app.showRecognition() }
                .keyboardShortcut("k", modifiers: [.command, .shift]).disabled(app.browser.targetIDs.isEmpty)
            Button("Renommer les fichiers…") { app.showBatch([.rename(pattern: NamePattern.standard)]) }
                .disabled(app.browser.targetIDs.isEmpty)
            Menu("Note") {
                ForEach((0...5).reversed(), id: \.self) { stars in
                    Button(stars == 0 ? String(localized: "Aucune") : String(repeating: "★", count: stars)) { app.rate(stars) }
                        .keyboardShortcut(KeyEquivalent(Character(String(stars))), modifiers: [.command, .control])
                }
            }
            .disabled(!hasSelection)
            Divider()
            Button("Afficher dans le Finder") { app.reveal(app.browser.selectedIDs) }
                .keyboardShortcut("r", modifiers: [.command, .shift]).disabled(!hasSelection)
            Button("Retirer de la bibliothèque") { app.library.remove(app.browser.selection) }
                .disabled(!hasSelection)
        }
    }
}
