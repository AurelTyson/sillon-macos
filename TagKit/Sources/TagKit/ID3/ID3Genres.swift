import Foundation

/// Genres numérotés d'ID3v1, étendus par Winamp.
public enum ID3Genres {
    public static let all = [
        "Blues", "Classic Rock", "Country", "Dance", "Disco", "Funk", "Grunge", "Hip-Hop", "Jazz", "Metal",
        "New Age", "Oldies", "Other", "Pop", "R&B", "Rap", "Reggae", "Rock", "Techno", "Industrial",
        "Alternative", "Ska", "Death Metal", "Pranks", "Soundtrack", "Euro-Techno", "Ambient", "Trip-Hop", "Vocal",
        "Jazz+Funk", "Fusion", "Trance", "Classical", "Instrumental", "Acid", "House", "Game", "Sound Clip",
        "Gospel", "Noise", "Alternative Rock", "Bass", "Soul", "Punk", "Space", "Meditative", "Instrumental Pop",
        "Instrumental Rock", "Ethnic", "Gothic", "Darkwave", "Techno-Industrial", "Electronic", "Pop-Folk",
        "Eurodance", "Dream", "Southern Rock", "Comedy", "Cult", "Gangsta Rap", "Top 40", "Christian Rap",
        "Pop/Funk", "Jungle", "Native American", "Cabaret", "New Wave", "Psychedelic", "Rave", "Showtunes",
        "Trailer", "Lo-Fi", "Tribal", "Acid Punk", "Acid Jazz", "Polka", "Retro", "Musical", "Rock & Roll",
        "Hard Rock", "Folk", "Folk-Rock", "National Folk", "Swing", "Fast-Fusion", "Bebop", "Latin", "Revival",
        "Celtic", "Bluegrass", "Avantgarde", "Gothic Rock", "Progressive Rock", "Psychedelic Rock",
        "Symphonic Rock", "Slow Rock", "Big Band", "Chorus", "Easy Listening", "Acoustic", "Humour", "Speech",
        "Chanson", "Opera", "Chamber Music", "Sonata", "Symphony", "Booty Bass", "Primus", "Porn Groove", "Satire",
        "Slow Jam", "Club", "Tango", "Samba", "Folklore", "Ballad", "Power Ballad", "Rhythmic Soul", "Freestyle",
        "Duet", "Punk Rock", "Drum Solo", "A Cappella", "Euro-House", "Dance Hall", "Goa", "Drum & Bass",
        "Club-House", "Hardcore", "Terror", "Indie", "BritPop", "Afro-Punk", "Polsk Punk", "Beat",
        "Christian Gangsta Rap", "Heavy Metal", "Black Metal", "Crossover", "Contemporary Christian",
        "Christian Rock", "Merengue", "Salsa", "Thrash Metal", "Anime", "JPop", "Synthpop", "Abstract", "Art Rock",
        "Baroque", "Bhangra", "Big Beat", "Breakbeat", "Chillout", "Downtempo", "Dub", "EBM", "Eclectic", "Electro",
        "Electroclash", "Emo", "Experimental", "Garage", "Global", "IDM", "Illbient", "Industro-Goth", "Jam Band",
        "Krautrock", "Leftfield", "Lounge", "Math Rock", "New Romantic", "Nu-Breakz", "Post-Punk", "Post-Rock",
        "Psytrance", "Shoegaze", "Space Rock", "Trop Rock", "World Music", "Neoclassical", "Audiobook",
        "Audio Theatre", "Neue Deutsche Welle", "Podcast", "Indie Rock", "G-Funk", "Dubstep", "Garage Rock",
        "Psybient",
    ]

    static func name(_ code: Int) -> String? {
        all.indices.contains(code) ? all[code] : nil
    }

    static func code(for name: String) -> UInt8 {
        let index = all.firstIndex { $0.caseInsensitiveCompare(name) == .orderedSame }
        return index.map { UInt8($0) } ?? 255
    }

    /// Traduit les formes historiques « (17) », « (17)Rock », « 17 » ou « (RX) ».
    static func resolve(_ text: String) -> [String] {
        if let code = Int(text), let name = name(code) { return [name] }
        guard text.hasPrefix("("), !text.hasPrefix("((") else {
            return text.hasPrefix("((") ? [String(text.dropFirst())] : [text]
        }
        var rest = Substring(text)
        var genres: [String] = []
        while rest.hasPrefix("("), let end = rest.firstIndex(of: ")") {
            let reference = rest[rest.index(after: rest.startIndex)..<end]
            if let code = Int(reference), let name = name(code) {
                genres.append(name)
            } else if reference == "RX" {
                genres.append("Remix")
            } else if reference == "CR" {
                genres.append("Cover")
            } else {
                break
            }
            rest = rest[rest.index(after: end)...]
        }
        let refinement = String(rest).trimmed
        if !refinement.isEmpty, !genres.contains(refinement) {
            // « (17)Rock alternatif » : le texte précise le code, il le remplace.
            if genres.count == 1 { genres = [refinement] } else { genres.append(refinement) }
        }
        return genres.isEmpty ? [text] : genres
    }
}
