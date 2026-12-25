import Foundation

/// Les textes du moteur sont en français dans le code, et traduits par le catalogue de l'app qui l'emploie.
/// Sans catalogue, comme dans `tagtool`, ils restent en français.
enum Wording {
    /// Le catalogue traduit « fr » par le code de sa propre langue.
    static let isFrench = String(localized: "fr", comment: "Code de la langue des textes : « en » en anglais") == "fr"
}
