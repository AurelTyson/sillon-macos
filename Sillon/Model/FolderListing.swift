import Foundation
import TagKit

/// Ce que contient un dossier, en chemins relatifs. Les noms se comparent sans tenir compte de la casse,
/// comme le font les disques du Mac et les cartes mémoire.
nonisolated struct FolderListing: Sendable {
    /// Taille de chaque fichier, par clé de chemin.
    private(set) var files: [String: Int] = [:]
    /// Nom exact de chaque dossier, par clé de chemin.
    private var folders: [String: String] = [:]

    init() {}

    init(_ root: URL) throws {
        let path = root.path(percentEncoded: false)
        // L'énumérateur se tait quand l'accès est refusé : cette lecture-ci donne l'erreur.
        _ = try FileManager.default.contentsOfDirectory(atPath: path)
        guard let contents = FileManager.default.enumerator(atPath: path) else { return }
        while let item = contents.nextObject() as? String {
            let attributes = contents.fileAttributes
            let isFolder = attributes?[.type] as? FileAttributeType == .typeDirectory
            if (item as NSString).lastPathComponent.hasPrefix(".") {
                if isFolder { contents.skipDescendants() }
            } else if isFolder {
                folders[FileLayout.key(item)] = item
            } else {
                files[FileLayout.key(item)] = attributes?[.size] as? Int ?? 0
            }
        }
    }

    /// Reprend l'écriture des dossiers qui existent déjà, ou déjà demandés : « MIRADOR » rejoint « Mirador ».
    mutating func spelled(_ path: String) -> String {
        var components = path.split(separator: "/").map(String.init)
        guard let name = components.popLast() else { return path }
        var folder = ""
        for component in components {
            let wanted = folder.isEmpty ? component : "\(folder)/\(component)"
            let key = FileLayout.key(wanted)
            folder = folders[key] ?? wanted
            folders[key] = folder
        }
        return folder.isEmpty ? name : "\(folder)/\(name)"
    }

    /// Supprime des dossiers vides et leurs parents vides, sans jamais toucher à la racine ni à un vrai fichier.
    static func removeEmptyFolders(_ folders: Set<String>, in root: URL) {
        for folder in folders.sorted(by: { $0.count > $1.count }) {
            var components = folder.split(separator: "/").map(String.init)
            while !components.isEmpty {
                let url = root.appending(path: components.joined(separator: "/"), directoryHint: .isDirectory)
                guard let contents = FileStream.names(in: url) else { break }
                let path = url.path(percentEncoded: false)
                let leftovers = contents.filter { $0 == ".DS_Store" || $0.hasPrefix("._") }
                guard leftovers.count == contents.count else { break }
                for name in leftovers { unlink("\(path)/\(name)") }
                // `rmdir` refuse un dossier qui contient quelque chose : rien ne peut être perdu ici.
                guard rmdir(path) == 0 else { break }
                FileStream.removeCompanion(of: url)
                components.removeLast()
            }
        }
    }
}
