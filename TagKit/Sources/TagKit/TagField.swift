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
    public var label: String { names.label }

    /// Nom court entre accolades dans les modèles de noms de fichiers : `{artiste}`.
    public var token: String { names.token }

    private var names: (label: String, token: String) {
        switch self {
        case .title: ("Titre", "titre")
        case .subtitle: ("Sous-titre", "soustitre")
        case .artist: ("Artiste", "artiste")
        case .albumArtist: ("Artiste de l’album", "artistealbum")
        case .album: ("Album", "album")
        case .genre: ("Genre", "genre")
        case .date: ("Date", "date")
        case .trackNumber: ("Piste", "piste")
        case .trackTotal: ("Nombre de pistes", "pistes")
        case .discNumber: ("Disque", "disque")
        case .discTotal: ("Nombre de disques", "disques")
        case .discSubtitle: ("Titre du disque", "titredisque")
        case .compilation: ("Compilation", "compilation")
        case .rating: ("Note", "note")
        case .bpm: ("BPM", "bpm")
        case .initialKey: ("Tonalité", "tonalite")
        case .mood: ("Ambiance", "ambiance")
        case .language: ("Langue", "langue")
        case .grouping: ("Regroupement", "regroupement")
        case .composer: ("Compositeur", "compositeur")
        case .lyricist: ("Parolier", "parolier")
        case .conductor: ("Chef d’orchestre", "chef")
        case .remixer: ("Remixeur", "remixeur")
        case .work: ("Œuvre", "oeuvre")
        case .movementName: ("Mouvement", "mouvement")
        case .movementNumber: ("N° de mouvement", "numeromouvement")
        case .movementTotal: ("Nombre de mouvements", "mouvements")
        case .comment: ("Commentaire", "commentaire")
        case .lyrics: ("Paroles", "paroles")
        case .originalDate: ("Date d’origine", "dateorigine")
        case .publisher: ("Label", "label")
        case .copyright: ("Copyright", "copyright")
        case .isrc: ("ISRC", "isrc")
        case .catalogNumber: ("N° de catalogue", "catalogue")
        case .barcode: ("Code-barres", "codebarres")
        case .mediaType: ("Support", "support")
        case .website: ("Site web", "site")
        case .encodedBy: ("Encodé par", "encodepar")
        case .encoderSettings: ("Encodeur", "encodeur")
        case .titleSort: ("Tri du titre", "trititre")
        case .artistSort: ("Tri de l’artiste", "triartiste")
        case .albumArtistSort: ("Tri de l’artiste de l’album", "triartistealbum")
        case .albumSort: ("Tri de l’album", "trialbum")
        case .composerSort: ("Tri du compositeur", "tricompositeur")
        }
    }
}
