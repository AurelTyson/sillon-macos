import Foundation
import TagKit

// tagtool lire <fichier>
// tagtool ecrire <fichier> [--v23|--v24] champ=valeur… [pochette=image]
let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count >= 2 else {
    print("tagtool lire <fichier>\ntagtool ecrire <fichier> [--v23|--v24] champ=valeur… [pochette=image.jpg]")
    exit(64)
}
let url = URL(filePath: arguments[1])
do {
    var (tags, info) = try TagFile.read(url)
    if arguments[0] == "ecrire" {
        var options = WriteOptions()
        for argument in arguments.dropFirst(2) {
            if argument == "--v23" { options.id3Version = .v23 }
            if argument == "--v24" { options.id3Version = .v24 }
            guard let equal = argument.firstIndex(of: "=") else { continue }
            let key = String(argument[..<equal]), value = String(argument[argument.index(after: equal)...])
            if key == "pochette" {
                tags.artworks = [ArtworkVault.shared.store(try Data(contentsOf: URL(filePath: value)))]
            } else if let field = TagField.allCases.first(where: { $0.rawValue == key || $0.token == key }) {
                tags[field] = value
            } else {
                tags.extras.append(ExtraField(key: key, value: value))
            }
        }
        (tags, info) = try TagFile.write(tags, to: url, options: options)
    }
    let seconds = String(format: "%.2f", info.duration)
    print("\(info.format.rawValue) \(seconds) s, \(info.bitrate) kbit/s, \(info.sampleRate) Hz, \(info.channels) canaux, \(info.tagKinds)")
    for field in TagField.allCases where !tags[field].isEmpty { print("  \(field.rawValue) = \(tags[field])") }
    for artwork in tags.artworks { print("  image \(artwork.kind.label) \(artwork.width)×\(artwork.height) \(artwork.mime)") }
    for extra in tags.extras { print("  [\(extra.key)] = \(extra.value)") }
    for item in tags.binaries { print("  <\(item.key) \(item.detail) \(item.byteCount) octets>") }
} catch {
    print(error.localizedDescription)
    exit(1)
}
