import SwiftUI

/// Le même programme sert d'app et, lancé avec `--mcp`, de serveur pour un assistant.
@main
enum Launcher {
    static func main() {
        if AssistantServer.isRequested { AssistantServer.run() }
        SillonApp.main()
    }
}

struct SillonApp: App {
    static let mainWindowID = "main"

    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    private let app = AppModel.shared

    var body: some Scene {
        Window("Sillon", id: Self.mainWindowID) {
            MainView()
                .environment(app)
                .frame(minWidth: 900, minHeight: 520)
        }
        .defaultSize(width: 1360, height: 840)
        .commands { AppCommands(app: app) }

        Window("Guide de Sillon", id: GuideView.windowID) {
            GuideView().environment(app)
        }
        .defaultSize(width: 940, height: 680)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        // Le menu Aide l'ouvre déjà.
        .commandsRemoved()

        Settings {
            SettingsView().environment(app)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var app: AppModel { .shared }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !ProcessInfo.processInfo.isTesting else { return }
        #if DEBUG
        if CaptureScenario.isRequested { return }
        #endif
        app.updater.start()
    }

    func application(_ application: NSApplication, open urls: [URL]) { app.open(urls) }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard app.library.isLoaded, app.library.activity == nil else { return }
        Task { await app.library.refresh() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !app.device.isCopying || confirmsStoppingCopy() else { return .terminateCancel }
        let library = app.library
        library.endTyping()
        guard library.dirtyCount > 0 else {
            _ = library.finish(saving: false)
            return .terminateNow
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "Enregistrer les modifications avant de quitter ?")
        alert.informativeText = String(localized: "\(Formats.tracks(library.dirtyCount)) en attente. Sans enregistrement, les fichiers restent comme avant.")
        alert.addButton(withTitle: String(localized: "Enregistrer"))
        alert.addButton(withTitle: String(localized: "Annuler"))
        alert.addButton(withTitle: String(localized: "Ne pas enregistrer")).hasDestructiveAction = true
        switch alert.runModal() {
        // Un échec s'affiche dans la fenêtre : on ne quitte pas par-dessus.
        case .alertFirstButtonReturn: return library.finish(saving: true) ? .terminateNow : .terminateCancel
        case .alertSecondButtonReturn: return .terminateCancel
        default:
            _ = library.finish(saving: false)
            return .terminateNow
        }
    }
}

private func confirmsStoppingCopy() -> Bool {
    let alert = NSAlert()
    alert.messageText = String(localized: "Arrêter la copie en cours et quitter ?")
    alert.informativeText = String(localized: "Les morceaux déjà copiés restent sur le support. La prochaine copie reprendra la suite.")
    alert.addButton(withTitle: String(localized: "Continuer la copie"))
    alert.addButton(withTitle: String(localized: "Arrêter et quitter"))
    return alert.runModal() == .alertSecondButtonReturn
}

extension ProcessInfo {
    var isTesting: Bool { environment["XCTestConfigurationFilePath"] != nil }
}
