import AppKit
import TagKit

/// Demande une image à l'utilisateur, et lui dit quand elle ne convient pas.
enum ImagePicker {
    static func choose(kind: Artwork.Kind = .frontCover, message: String = "") -> Artwork? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = message
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            if let artwork = ArtworkLoader.importImage(try Data(contentsOf: url), kind: kind) { return artwork }
            warn(String(localized: "« \(url.lastPathComponent) » n’a pas pu être lue"), String(localized: "Ce fichier est abîmé, ou son format n’est pas pris en charge."))
        } catch {
            warn(String(localized: "« \(url.lastPathComponent) » n’a pas pu être lue"), error.localizedDescription)
        }
        return nil
    }

    /// Une alerte à part : le choix peut venir d'une feuille, qui cacherait le compte rendu de la fenêtre.
    private static func warn(_ title: String, _ reason: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = reason
        alert.runModal()
    }
}
