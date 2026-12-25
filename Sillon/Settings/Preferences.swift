import Foundation
import TagKit

/// Réglages gardés dans les préférences du système.
enum Preferences {
    static let id3VersionKey = "id3Version", id3v1Key = "id3v1", keepDateKey = "keepModificationDate"

    static var writeOptions: WriteOptions {
        let defaults = UserDefaults.standard
        return WriteOptions(
            id3Version: defaults.string(forKey: id3VersionKey).flatMap(WriteOptions.ID3Version.init) ?? .keep,
            id3v1: defaults.string(forKey: id3v1Key).flatMap(WriteOptions.ID3v1Policy.init) ?? .updateIfPresent,
            keepModificationDate: defaults.bool(forKey: keepDateKey)
        )
    }
}
