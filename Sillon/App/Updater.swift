import Observation
import Sparkle

/// Mises à jour par Sparkle : une vérification par jour, et une à la demande.
@Observable
final class Updater: NSObject {
    private(set) var canCheck = false
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var observation: NSKeyValueObservation?

    func start() {
        guard controller == nil else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        self.controller = controller
        observation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] _, change in
            let canCheck = change.newValue ?? false
            Task { @MainActor in self?.canCheck = canCheck }
        }
    }

    func check() { controller?.checkForUpdates(nil) }

    var checksAutomatically: Bool {
        get {
            access(keyPath: \.checksAutomatically)
            return controller?.updater.automaticallyChecksForUpdates ?? false
        }
        set { withMutation(keyPath: \.checksAutomatically) { controller?.updater.automaticallyChecksForUpdates = newValue } }
    }

    var downloadsAutomatically: Bool {
        get {
            access(keyPath: \.downloadsAutomatically)
            return controller?.updater.automaticallyDownloadsUpdates ?? false
        }
        set { withMutation(keyPath: \.downloadsAutomatically) { controller?.updater.automaticallyDownloadsUpdates = newValue } }
    }

    var lastCheck: Date? { controller?.updater.lastUpdateCheckDate }
}

extension Updater: SPUUpdaterDelegate {
    /// Pour essayer une mise à jour sans la publier : `-updateFeed http://localhost:8000/appcast.xml`.
    nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "updateFeed")
        #else
        nil
        #endif
    }
}
