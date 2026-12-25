import Foundation

/// Les champs que Sillon connaît par leur nom, communs à tous les formats.
/// Tout le reste d'un fichier passe par `AudioTags.extras` et `AudioTags.binaries`.
public enum TagField: String, CaseIterable, Codable, CodingKeyRepresentable, Hashable, Identifiable, Sendable {
    case title, subtitle, artist, albumArtist, album, genre, date
    case trackNumber, trackTotal, discNumber, discTotal, discSubtitle, compilation
    case rating, bpm, initialKey, mood, language, grouping
    case composer, lyricist, conductor, remixer
    case work, movementName, movementNumber, movementTotal
    case comment, lyrics
    case originalDate, publisher, copyright, isrc, catalogNumber, barcode, mediaType, website
    case encodedBy, encoderSettings
    case titleSort, artistSort, albumArtistSort, albumSort, composerSort

    public var id: String { rawValue }

    /// Plusieurs valeurs possibles, saisies séparées par « ; ».
    public var isMultiValued: Bool {
        switch self {
        case .artist, .albumArtist, .genre, .composer, .lyricist, .conductor, .remixer, .mood, .language, .isrc: true
        default: false
        }
    }

    public var isNumeric: Bool {
        switch self {
        case .trackNumber, .trackTotal, .discNumber, .discTotal, .movementNumber, .movementTotal, .bpm, .rating: true
        default: false
        }
    }

    public var isMultiline: Bool { self == .comment || self == .lyrics }

    /// Nom affiché, aussi utilisé dans les colonnes et les menus.
    public var label: String {
        switch self {
        case .title: String(localized: "Titre")
        case .subtitle: String(localized: "Sous-titre")
        case .artist: String(localized: "Artiste")
        case .albumArtist: String(localized: "Artiste de l’album")
        case .album: String(localized: "Album")
        case .genre: String(localized: "Genre")
        case .date: String(localized: "Date")
        case .trackNumber: String(localized: "Piste")
        case .trackTotal: String(localized: "Nombre de pistes")
        case .discNumber: String(localized: "Disque")
        case .discTotal: String(localized: "Nombre de disques")
        case .discSubtitle: String(localized: "Titre du disque")
        case .compilation: String(localized: "Compilation")
        case .rating: String(localized: "Note")
        case .bpm: String(localized: "BPM")
        case .initialKey: String(localized: "Tonalité")
        case .mood: String(localized: "Ambiance")
        case .language: String(localized: "Langue")
        case .grouping: String(localized: "Regroupement")
        case .composer: String(localized: "Compositeur")
        case .lyricist: String(localized: "Parolier")
        case .conductor: String(localized: "Chef d’orchestre")
        case .remixer: String(localized: "Remixeur")
        case .work: String(localized: "Œuvre")
        case .movementName: String(localized: "Mouvement")
        case .movementNumber: String(localized: "N° de mouvement")
        case .movementTotal: String(localized: "Nombre de mouvements")
        case .comment: String(localized: "Commentaire")
        case .lyrics: String(localized: "Paroles")
        case .originalDate: String(localized: "Date d’origine")
        case .publisher: String(localized: "Label")
        case .copyright: String(localized: "Copyright")
        case .isrc: String(localized: "ISRC")
        case .catalogNumber: String(localized: "N° de catalogue")
        case .barcode: String(localized: "Code-barres")
        case .mediaType: String(localized: "Support")
        case .website: String(localized: "Site web")
        case .encodedBy: String(localized: "Encodé par")
        case .encoderSettings: String(localized: "Encodeur")
        case .titleSort: String(localized: "Tri du titre")
        case .artistSort: String(localized: "Tri de l’artiste")
        case .albumArtistSort: String(localized: "Tri de l’artiste de l’album")
        case .albumSort: String(localized: "Tri de l’album")
        case .composerSort: String(localized: "Tri du compositeur")
        }
    }

    /// Nom court entre accolades dans les modèles de noms de fichiers : `{artiste}`, ou `{artist}` en anglais.
    public var token: String { Wording.isFrench ? frenchToken : englishToken }

    /// Le champ qu'un jeton désigne, dans une langue ou dans l'autre : un modèle gardé survit à un changement de langue.
    static func named(_ token: String) -> TagField? { tokens[token.lowercased()] }

    private static let tokens = Dictionary(
        allCases.flatMap { field in [field.frenchToken, field.englishToken, field.rawValue].map { ($0.lowercased(), field) } },
        uniquingKeysWith: { first, _ in first }
    )

    var englishToken: String {
        switch self {
        case .trackNumber: "track"
        case .trackTotal: "tracks"
        case .discNumber: "disc"
        case .discTotal: "discs"
        case .movementNumber: "movement"
        case .movementTotal: "movements"
        case .initialKey: "key"
        default: rawValue
        }
    }

    var frenchToken: String {
        switch self {
        case .title: "titre"
        case .subtitle: "soustitre"
        case .artist: "artiste"
        case .albumArtist: "artistealbum"
        case .album: "album"
        case .genre: "genre"
        case .date: "date"
        case .trackNumber: "piste"
        case .trackTotal: "pistes"
        case .discNumber: "disque"
        case .discTotal: "disques"
        case .discSubtitle: "titredisque"
        case .compilation: "compilation"
        case .rating: "note"
        case .bpm: "bpm"
        case .initialKey: "tonalite"
        case .mood: "ambiance"
        case .language: "langue"
        case .grouping: "regroupement"
        case .composer: "compositeur"
        case .lyricist: "parolier"
        case .conductor: "chef"
        case .remixer: "remixeur"
        case .work: "oeuvre"
        case .movementName: "mouvement"
        case .movementNumber: "numeromouvement"
        case .movementTotal: "mouvements"
        case .comment: "commentaire"
        case .lyrics: "paroles"
        case .originalDate: "dateorigine"
        case .publisher: "label"
        case .copyright: "copyright"
        case .isrc: "isrc"
        case .catalogNumber: "catalogue"
        case .barcode: "codebarres"
        case .mediaType: "support"
        case .website: "site"
        case .encodedBy: "encodepar"
        case .encoderSettings: "encodeur"
        case .titleSort: "trititre"
        case .artistSort: "triartiste"
        case .albumArtistSort: "triartistealbum"
        case .albumSort: "trialbum"
        case .composerSort: "tricompositeur"
        }
    }
}
