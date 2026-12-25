import AVFAudio
import MusicKit
import ShazamKit

/// Fait écouter des extraits d'un fichier à Shazam. Seule leur empreinte part, jamais le son.
nonisolated enum SongListener {
    enum Failure: LocalizedError, Equatable {
        case tooShort, unreadable, offline, refused

        var errorDescription: String? {
            switch self {
            case .tooShort: String(localized: "Trop court pour être reconnu.")
            case .unreadable: String(localized: "Le son de ce fichier est illisible.")
            case .offline: String(localized: "Pas de connexion à Internet.")
            case .refused: String(localized: "Shazam n’a pas répondu. Réessaie dans un moment.")
            }
        }
    }

    /// En secondes. Shazam veut au moins 3 secondes, et n'en écoute pas plus de 12.
    private static let shortest = 3.0, longest = 12.0
    /// Où écouter, en part de la durée : l'introduction est souvent la moins parlante.
    private static let places = [0.35, 0.65, 0.12]
    private static let attempts = 8

    /// Le morceau reconnu, ou `nil` si aucun extrait n'en rappelle un.
    @concurrent static func listen(to file: URL) async throws -> OnlineSong? {
        guard let input = try? AVAudioFile(forReading: file) else { throw Failure.unreadable }
        let duration = Double(input.length) / input.processingFormat.sampleRate
        guard duration >= shortest else { throw Failure.tooShort }
        // Un fichier court tient dans un seul extrait.
        for start in duration <= longest ? [0] : places.map({ min($0 * duration, duration - longest) }) {
            try Task.checkCancellation()
            if let song = try await ask(signature(of: input, from: start)) { return song }
        }
        return nil
    }

    static func signature(of input: AVAudioFile, from start: Double) throws -> SHSignature {
        let rate = input.processingFormat.sampleRate
        input.framePosition = AVAudioFramePosition(start * rate)
        let frames = AVAudioFrameCount(min(longest * rate, Double(input.length - input.framePosition)))
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1),
              let read = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: frames),
              let mono = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(longest * format.sampleRate)),
              let converter = AVAudioConverter(from: input.processingFormat, to: format)
        else { throw Failure.unreadable }
        converter.downmix = true
        do { try input.read(into: read, frameCount: frames) } catch { throw Failure.unreadable }
        var isGiven = false, problem: NSError?
        converter.convert(to: mono, error: &problem) { _, status in
            status.pointee = isGiven ? .endOfStream : .haveData
            defer { isGiven = true }
            return isGiven ? nil : read
        }
        guard problem == nil, mono.frameLength > 0 else { throw Failure.unreadable }
        let generator = SHSignatureGenerator()
        do { try generator.append(mono, at: nil) } catch { throw Failure.unreadable }
        return generator.signature()
    }

    private static func ask(_ signature: SHSignature) async throws -> OnlineSong? {
        for attempt in 1...attempts {
            switch await SHSession().result(from: signature) {
            case .match(let match): return match.mediaItems.first.flatMap(OnlineSong.init)
            case .noMatch: return nil
            case .error(let error, _):
                try Task.checkCancellation()
                if isOffline(error) { throw Failure.offline }
                // Le service refuse par moments une demande qu'il accepte juste après.
                if attempt < attempts { try await Task.sleep(for: .milliseconds(500)) }
            }
        }
        throw Failure.refused
    }

    /// Shazam range la vraie cause au fond de son erreur.
    static func isOffline(_ error: any Error) -> Bool {
        (error as? URLError)?.isOffline == true || (error as NSError).underlyingErrors.contains(where: isOffline)
    }
}

nonisolated extension OnlineSong {
    init?(_ item: SHMediaItem) {
        guard let title = item.title, !title.isEmpty else { return nil }
        self.init(title: title, artist: item.artist ?? "", isrc: item.isrc ?? "")
        genre = Self.genre(item.genres)
        link = item.appleMusicURL
        coverURL = item.artworkURL
        // Présent quand le morceau est sur Apple Music : lui seul connaît l'album.
        guard let song = item.songs.first else { return }
        album = Self.albumTitle(song.albumTitle ?? "")
        composer = song.composerName ?? ""
        number = song.trackNumber ?? 0
        // « Disque 1 » n'apprend rien : la plupart des albums n'en ont qu'un.
        disc = song.discNumber.flatMap { $0 > 1 ? $0 : nil } ?? 0
        date = song.releaseDate?.formatted(.iso8601.year().month().day()) ?? ""
        if let artwork = song.artwork {
            let side = min(1200, max(artwork.maximumWidth, 1))
            coverURL = artwork.url(width: side, height: side) ?? coverURL
        }
    }

    /// Le premier genre est le plus précis. « Musique » les coiffe tous et ne dit rien.
    static func genre(_ names: [String]) -> String { names.first { !["Musique", "Music"].contains($0) } ?? "" }

    /// Apple Music ajoute la nature du disque au titre : « Le Phare - Single ».
    static func albumTitle(_ title: String) -> String { title.replacing(/\ - (EP|Single)$/, with: "") }
}
