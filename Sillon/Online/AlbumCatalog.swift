import Foundation

/// Cherche des albums sur MusicBrainz et leur pochette sur Cover Art Archive, deux services libres et sans compte.
/// Rien ne part sans qu'on l'ait demandé, et seulement ce qu'on cherche : un artiste, un album et son nombre de morceaux,
/// ou un morceau reconnu par Shazam.
actor AlbumCatalog {
    typealias Fetch = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    enum Failure: LocalizedError, Equatable {
        case emptySearch, offline, busy, unexpected(Int)

        var errorDescription: String? {
            switch self {
            case .emptySearch: String(localized: "Donne au moins un artiste ou un album.")
            case .offline: String(localized: "Pas de connexion à Internet.")
            case .busy: String(localized: "MusicBrainz est très demandé en ce moment. Réessaie dans une minute.")
            case .unexpected(let status): String(localized: "Le service a répondu par une erreur (\(status)).")
            }
        }
    }

    #if DEBUG
    static let shared = CaptureScenario.demoCatalog ?? AlbumCatalog()
    #else
    static let shared = AlbumCatalog()
    #endif

    private static let attempts = 12
    private let fetch: Fetch
    private let pause: Duration
    private var nextSlot = ContinuousClock.now

    /// `pause` : MusicBrainz demande de ne pas dépasser une requête par seconde.
    init(pause: Duration = .milliseconds(1100), fetch: @escaping Fetch = { try await URLSession.shared.data(for: $0) }) {
        self.pause = pause
        self.fetch = fetch
    }

    /// Les éditions qui correspondent, la plus vraisemblable d'abord.
    func search(artist: String, album: String, trackCount: Int) async throws -> [OnlineAlbum] {
        let criteria = Self.criteria([("release", album), ("artist", artist)])
        guard !criteria.isEmpty else { throw Failure.emptySearch }
        // Sans « + », ces critères ne font que remonter les éditions qui les remplissent.
        let query = (criteria + ["tracks:\(trackCount)", "status:official"]).joined(separator: " ")
        let data = try await musicBrainz("release", [URLQueryItem(name: "query", value: query), URLQueryItem(name: "limit", value: "40")])
        return Self.ranked(try JSONDecoder().decode(MusicBrainz.Search.self, from: data).releases.map(OnlineAlbum.init), trackCount: trackCount)
    }

    /// Le morceau que Shazam a entendu : d'après son code ISRC, ou à défaut son titre et son artiste.
    func song(_ heard: HeardSong, duration: Double, knownAlbum: String) async throws -> OnlineSong? {
        let isrc = heard.isrc.uppercased().filter { $0.isLetter || $0.isNumber }
        if !isrc.isEmpty, let recording = try await recordings("isrc:\(isrc)").first {
            return OnlineSong(recording, isrc: isrc, knownAlbum: knownAlbum)
        }
        let criteria = Self.criteria([("recording", heard.title), ("artist", heard.artist)])
        guard criteria.count == 2 else { return nil }
        return OnlineSong.best(of: try await recordings(criteria.joined(separator: " ")), for: heard, duration: duration)
            .map { OnlineSong($0, isrc: isrc, knownAlbum: knownAlbum) }
    }

    private func recordings(_ query: String) async throws -> [MusicBrainz.Recording] {
        let data = try await musicBrainz("recording", [URLQueryItem(name: "query", value: query), URLQueryItem(name: "limit", value: "25")])
        return try JSONDecoder().decode(MusicBrainz.RecordingSearch.self, from: data).recordings
    }

    func release(_ id: String) async throws -> OnlineRelease {
        let include = "recordings artist-credits labels release-groups genres isrcs"
        let data = try await musicBrainz("release/\(id)", [URLQueryItem(name: "inc", value: include)])
        return OnlineRelease(try JSONDecoder().decode(MusicBrainz.Release.self, from: data))
    }

    /// La pochette de l'édition, ou à défaut celle de l'album. `nil` si personne n'en a déposé.
    func cover(of release: OnlineRelease) async throws -> Data? {
        for path in ["release/\(release.album.id)", "release-group/\(release.groupID)"] where !path.hasSuffix("/") {
            for size in [1200, 500] {
                guard let url = URL(string: "https://coverartarchive.org/\(path)/front-\(size)") else { continue }
                let (data, status) = try await send(url)
                if status == 200 { return data }
                guard status == 404 else { throw Failure.unexpected(status) }
            }
        }
        return nil
    }

    nonisolated static func thumbnail(of album: OnlineAlbum) -> URL? { URL(string: "https://coverartarchive.org/release/\(album.id)/front-250") }

    // MARK: - Requêtes

    private func musicBrainz(_ path: String, _ items: [URLQueryItem]) async throws -> Data {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "musicbrainz.org"
        components.path = "/ws/2/\(path)"
        components.queryItems = items + [URLQueryItem(name: "fmt", value: "json")]
        // `URLComponents` laisse les « + », que le serveur lirait comme des espaces.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacing("+", with: "%2B")
        guard let url = components.url else { throw Failure.emptySearch }
        for _ in 1...Self.attempts {
            // Chacun prend la place suivante avant d'attendre : deux recherches lancées ensemble restent espacées.
            let slot = max(.now, nextSlot)
            nextSlot = slot + pause
            try await Task.sleep(until: slot)
            let (data, status) = try await send(url)
            switch status {
            case 200: return data
            // Saturé, le service refuse au hasard, quel que soit notre rythme : ralentir n'y ferait rien.
            case 429, 503: continue
            default: throw Failure.unexpected(status)
            }
        }
        throw Failure.busy
    }

    private func send(_ url: URL) async throws -> (Data, Int) {
        var request = URLRequest(url: url, timeoutInterval: 25)
        // MusicBrainz veut savoir quelle app l'appelle.
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        request.setValue("Sillon/\(version)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await fetch(request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let error as URLError where error.isOffline {
            throw Failure.offline
        }
    }

    // MARK: - Recherche

    private nonisolated static func criteria(_ fields: [(name: String, text: String)]) -> [String] {
        fields.compactMap { field in
            let words = escaped(field.text)
            return words.isEmpty ? nil : "+\(field.name):(\(words))"
        }
    }

    /// Neutralise ce que le langage de recherche prendrait pour des ordres. Les minuscules désarment AND, OR et NOT.
    nonisolated static func escaped(_ text: String) -> String {
        let special = Set(#"+-&|!(){}[]^"~*?:\/"#)
        return text.lowercased().split(whereSeparator: \.isWhitespace).map { word in
            word.map { special.contains($0) ? "\\\($0)" : String($0) }.joined()
        }.joined(separator: " ")
    }

    /// Le bon nombre de pistes d'abord, puis la plus ancienne édition datée ; sinon l'ordre du service.
    nonisolated static func ranked(_ albums: [OnlineAlbum], trackCount: Int) -> [OnlineAlbum] {
        func rank(_ album: OnlineAlbum) -> (Int, String) {
            (album.trackCount == trackCount ? 0 : 1, album.trackCount == trackCount && !album.date.isEmpty ? album.date : "9")
        }
        return albums.enumerated().sorted { left, right in
            let (first, second) = (rank(left.element), rank(right.element))
            return first == second ? left.offset < right.offset : first < second
        }.map(\.element)
    }
}

nonisolated extension URLError {
    /// Le Mac n'atteint pas Internet, à distinguer d'un service lent ou en panne.
    var isOffline: Bool { [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .dnsLookupFailed].contains(code) }
}
