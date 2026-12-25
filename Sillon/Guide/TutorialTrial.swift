import Foundation
import TagKit

/// Les morceaux d'exemple du didacticiel. On les modifie avec le vrai moteur, mais aucun fichier n'existe derrière.
struct TutorialTrial {
    /// Étapes proposées sur la page du traitement par lot, dans l'ordre où elles s'enchaînent.
    enum Step: String, CaseIterable, Identifiable {
        case readName = "Lire le nom du fichier"
        case clean = "Nettoyer"
        case letterCase = "Changer la casse"

        var id: Self { self }

        var operation: BatchOperation {
            switch self {
            case .readName: return .readFileName(pattern: "{piste} - {artiste} - {titre}")
            case .clean:
                var options = CleanupOptions()
                options.replacesUnderscores = true
                return .cleanup(options)
            case .letterCase: return .changeCase(fields: [.artist, .title], .title)
            }
        }
    }

    private(set) var saved: [BatchItem]
    private(set) var edited: [BatchItem]
    var steps: Set<Step> = [.readName]

    init() {
        saved = [("Le Phare", 1), ("Grand Large", 2), ("Vent de face", 3)].map { title, number in
            var tags = AudioTags()
            tags[.title] = title
            tags[.artist] = "Les Marées"
            tags[.trackNumber] = String(number)
            return Self.item(named: title, tags)
        }
        edited = saved
    }

    // MARK: - Modifier et enregistrer

    /// Un seul champ pour les trois morceaux, comme dans l'éditeur.
    var album: String {
        get { edited[0].tags[.album] }
        set { for index in edited.indices { edited[index].tags[.album] = newValue } }
    }

    var dirtyCount: Int { zip(edited, saved).count { $0 != $1 } }

    mutating func save() { saved = edited }

    mutating func revert() { edited = saved }

    // MARK: - Traiter par lot

    private static let messyFiles = ["01 - les_marées - le_phare", "02 - les_marées - grand_large", "03 - les_marées - vent_de_face"]
        .map { item(named: $0, AudioTags()) }

    /// Ce que les étapes choisies tirent de fichiers sans aucun tag.
    var processed: [BatchItem] {
        BatchEngine().run(Step.allCases.filter(steps.contains).map(\.operation), on: Self.messyFiles)
    }

    private static func item(named name: String, _ tags: AudioTags) -> BatchItem {
        BatchItem(id: UUID(), tags: tags, url: URL(filePath: "/\(name).mp3"))
    }
}
