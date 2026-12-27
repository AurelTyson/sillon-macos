import AppKit
import Observation

/// La copie vers un support amovible : où, quoi, et où elle en est.
@Observable
final class DeviceSync {
    struct Volume: Identifiable, Hashable {
        let url: URL
        let name: String
        let available: Int
        var id: URL { url }
    }

    private(set) var volumes: [Volume] = []
    /// Racine d'un volume, ou dossier choisi à la main.
    var destination: URL?
    private(set) var plan: DeviceCopier.Plan?
    /// Ce pour quoi `plan` a été calculé : c'est cela qui part, jamais un réglage changé entre-temps.
    private var prepared: (copier: DeviceCopier, items: [DeviceCopier.Item])?
    private(set) var problem: String?
    private(set) var progress: DeviceCopier.Progress?
    private(set) var outcome: DeviceCopier.Outcome?
    private(set) var isCopying = false
    @ObservationIgnored private var copy: Task<Void, Never>?

    var destinationName: String {
        guard let destination else { return "" }
        return volumes.first { $0.url == destination }?.name ?? destination.lastPathComponent
    }

    /// Racine du support où se trouve la destination, même si c'est un dossier choisi à la main.
    var root: URL? {
        guard let path = destination?.path(percentEncoded: false) else { return nil }
        // Le chemin d'un volume finit par « / » : « CARTE » n'est pas pris pour le début de « CARTE 2 ».
        let holders = volumes.map(\.url).filter { path.hasPrefix($0.path(percentEncoded: false)) }
        return holders.max { $0.pathComponents.count < $1.pathComponents.count } ?? destination
    }

    /// Cartes, clés et disques branchés. Un seul support amovible : autant le choisir d'office.
    func refreshVolumes() {
        let keys: [URLResourceKey] = [
            .volumeNameKey, .volumeIsInternalKey, .volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsLocalKey, .volumeIsReadOnlyKey,
            .volumeAvailableCapacityKey,
        ]
        let mounted = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: .skipHiddenVolumes) ?? []
        volumes = mounted.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.volumeIsLocal == true, values.volumeIsReadOnly != true,
                  values.volumeIsRemovable == true || values.volumeIsEjectable == true || values.volumeIsInternal == false else { return nil }
            return Volume(
                url: url, name: values.volumeName ?? url.lastPathComponent, available: values.volumeAvailableCapacity ?? 0
            )
        }
        if let destination, !TrackFiles.exists(destination) { self.destination = nil }
        if destination == nil, volumes.count == 1 { destination = volumes[0].url }
    }

    func prepare(_ copier: DeviceCopier?, _ items: [DeviceCopier.Item]) async {
        guard !isCopying else { return }
        problem = nil
        guard let copier else {
            plan = nil
            return
        }
        do {
            let new = try await copier.plan(items)
            guard !Task.isCancelled else { return }
            plan = new
            prepared = (copier, items)
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            plan = nil
            problem = error.localizedDescription
            if (error as? CocoaError)?.code == .fileReadNoPermission {
                problem? += String(localized: "\nTu peux l’autoriser dans Réglages Système › Confidentialité et sécurité › Fichiers et dossiers.")
            }
        }
    }

    /// Faux tant que l'aperçu affiché ne correspond pas aux réglages.
    func isPrepared(for copier: DeviceCopier?, _ items: [DeviceCopier.Item]) -> Bool {
        guard plan != nil, let copier, let prepared else { return false }
        return prepared.copier == copier && prepared.items.map(\.id) == items.map(\.id)
    }

    func start(with lists: [DeviceCopier.List]) {
        guard !isCopying, let plan, let (copier, items) = prepared else { return }
        outcome = nil
        isCopying = true
        progress = .init()
        copy = Task {
            // Le Mac ne doit pas s'endormir au milieu d'une carte.
            let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Copie sur un support amovible")
            let outcome = await copier.run(plan, items: items, lists: lists) { [weak self] in self?.progress = $0 }
            ProcessInfo.processInfo.endActivity(activity)
            copy = nil
            isCopying = false
            progress = nil
            self.plan = nil
            self.outcome = outcome
            refreshVolumes()
        }
    }

    func stop() { copy?.cancel() }

    func reset() {
        outcome = nil
        problem = nil
    }

    var canEject: Bool { volumes.contains { $0.url == destination } }

    /// Éjecte le support. Rend `false` si un autre programme s'en sert encore.
    func eject() -> Bool {
        guard let destination else { return false }
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: destination)
            self.destination = nil
            refreshVolumes()
            return true
        } catch {
            problem = String(localized: "Le support n’a pas pu être éjecté : \(error.localizedDescription)")
            return false
        }
    }
}
