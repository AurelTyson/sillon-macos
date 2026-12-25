import Foundation

/// Retrouve quel fichier est quelle piste, d'après le titre, le numéro et la durée.
nonisolated enum TrackMatcher {
    struct Candidate: Sendable {
        var id: UUID
        var title: String
        /// Nom du fichier sans extension : souvent tout ce qu'on sait d'un morceau.
        var fileName: String
        var disc: Int
        var number: Int
        var duration: Double
    }

    /// Au-dessous, mieux vaut ne rien proposer.
    private static let threshold = 1.5

    /// Associe chaque fichier à une piste au plus, et chaque piste à un fichier au plus, les meilleures paires d'abord.
    static func match(_ candidates: [Candidate], with tracks: [OnlineRelease.Track]) -> [UUID: String] {
        let online = tracks.map { ($0, Fingerprint($0.title)) }
        var pairs: [(score: Double, file: UUID, track: String)] = []
        for candidate in candidates {
            let names = [Fingerprint(candidate.title), Fingerprint(candidate.fileName)]
            for (track, title) in online {
                let score = score(candidate, names, track, title)
                if score >= threshold { pairs.append((score, candidate.id, track.id)) }
            }
        }
        var result: [UUID: String] = [:], used: Set<String> = []
        // Le tri garde l'ordre des pistes quand deux paires se valent.
        for pair in pairs.enumerated().sorted(by: { ($1.element.score, $0.offset) < ($0.element.score, $1.offset) }).map(\.element)
        where result[pair.file] == nil && !used.contains(pair.track) {
            result[pair.file] = pair.track
            used.insert(pair.track)
        }
        return result
    }

    private static func score(_ file: Candidate, _ names: [Fingerprint], _ track: OnlineRelease.Track, _ title: Fingerprint) -> Double {
        var score = 0.0
        let similarity = names.map { $0.similarity(to: title) }.max() ?? 0
        if similarity > 0.45 {
            score += 4 * similarity
        } else if !file.title.isEmpty {
            // Un titre bien rempli qui ne ressemble pas : ce n'est sans doute pas ce morceau.
            score -= 1
        }
        let number = file.number > 0 ? file.number : names[1].leadingNumber
        if number == track.number, file.disc == 0 || file.disc == track.disc { score += 1.5 }
        if file.duration > 0, track.duration > 0 {
            switch abs(file.duration - track.duration) {
            case ..<4: score += 2
            case ..<9: score += 1
            case ..<20: break
            default: score -= 2
            }
        }
        return score
    }

    /// Un titre réduit à ce qui compte pour le comparer.
    struct Fingerprint: Sendable {
        private let full: Set<String>
        /// Sans les parenthèses : « Titre (Remastered 2011) » reste « Titre ».
        private let short: Set<String>
        let leadingNumber: Int

        init(_ text: String) {
            let plain = Self.plain(text)
            leadingNumber = plain.firstMatch(of: /\d{1,3}/).flatMap { Int($0.output) } ?? 0
            full = Self.pairs(plain)
            short = Self.pairs(Self.plain(text.replacing(/\s*[\(\[].*?[\)\]]/, with: "")))
        }

        /// 1 pour deux titres identiques, 0 quand rien ne se ressemble. Un nom de fichier contient d'autres mots que le titre.
        func similarity(to title: Fingerprint) -> Double {
            max(Self.dice(full, title.full), Self.dice(short, title.short), 0.9 * Self.inclusion(of: title.short, in: full))
        }

        private static func plain(_ text: String) -> String {
            let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            return folded.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        }

        private static func pairs(_ text: String) -> Set<String> {
            let letters = Array(" \(text) ")
            guard letters.count > 2 else { return [] }
            return Set(zip(letters, letters.dropFirst()).map { "\($0)\($1)" })
        }

        private static func dice(_ left: Set<String>, _ right: Set<String>) -> Double {
            guard !left.isEmpty, !right.isEmpty else { return 0 }
            return 2 * Double(left.intersection(right).count) / Double(left.count + right.count)
        }

        private static func inclusion(of part: Set<String>, in whole: Set<String>) -> Double {
            // Un titre de deux ou trois lettres se retrouve partout.
            guard part.count > 4 else { return 0 }
            let share = Double(part.intersection(whole).count) / Double(part.count)
            return share > 0.85 ? share : 0
        }
    }
}
