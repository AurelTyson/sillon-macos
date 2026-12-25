import AVFoundation
import TagKit

/// Convertit un morceau sans perte (FLAC, WAV, AIFF, Apple Lossless) en AAC, dans un fichier neuf.
/// macOS sait encoder l'AAC, pas le MP3.
nonisolated enum AACEncoder {
    /// Débits proposés, en kbit/s pour la stéréo.
    static let bitrates = [128, 192, 256, 320]

    struct Failure: LocalizedError {
        let reason: String
        var errorDescription: String? { String(localized: "Conversion en AAC impossible : \(reason)") }
    }

    /// Poids du résultat, à peu près : le débit varie un peu avec la musique.
    static func estimatedSize(duration: Double, bitrate: Int, artworks: [Artwork]) -> Int {
        Int(duration * Double(bitrate) * 125 * 1.02) + artworks.reduce(0) { $0 + $1.byteCount } + 32_768
    }

    /// Encode l'audio de `source`, puis y pose `tags`. Les champs propres au format d'origine ne suivent pas.
    static func convert(_ source: URL, tags: AudioTags, bitrate: Int, to destination: URL) throws {
        do {
            try encode(source, bitrate: bitrate, to: destination)
        } catch let error as CancellationError {
            throw error
        } catch {
            throw Failure(reason: error.localizedDescription)
        }
        // Un coffre à part : garder ici la pochette de chaque album remplirait la mémoire.
        let vault = ArtworkVault()
        var kept = AudioTags(values: tags.values)
        kept[.encoderSettings] = ""
        for artwork in tags.artworks {
            guard let data = TagFile.artworkData(artwork, in: source, vault: vault) else { continue }
            vault.keep(data, hash: artwork.hash)
            kept.artworks.append(artwork)
        }
        try TagFile.write(kept, to: destination, vault: vault)
    }

    private static func encode(_ source: URL, bitrate: Int, to destination: URL) throws {
        let input = try AVAudioFile(forReading: source)
        let format = input.processingFormat
        let rate = sampleRate(for: format.sampleRate), channels = min(2, format.channelCount)
        let output = try AVAudioFile(forWriting: destination, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: channels,
            // Une seule voie se contente de la moitié, et l'encodeur refuse davantage.
            AVEncoderBitRateKey: (channels == 1 ? bitrate / 2 : bitrate) * 1000,
            AVEncoderBitRateStrategyKey: AVAudioBitRateStrategy_VariableConstrained,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ])
        defer { output.close() }
        if format.sampleRate == rate, format.channelCount == channels {
            try copy(input, to: output)
        } else {
            try resample(input, to: output)
        }
    }

    /// Fréquence de sortie : 44,1 ou 48 kHz, que tous les lecteurs acceptent, en restant sur un rapport simple.
    static func sampleRate(for rate: Double) -> Double {
        rate.truncatingRemainder(dividingBy: 11_025) == 0 ? 44_100 : 48_000
    }

    private static let chunk: AVAudioFrameCount = 65_536

    private static func buffer(_ format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk) else { throw CocoaError(.fileReadCorruptFile) }
        return buffer
    }

    private static func copy(_ input: AVAudioFile, to output: AVAudioFile) throws {
        let buffer = try buffer(input.processingFormat)
        while input.framePosition < input.length {
            try Task.checkCancellation()
            try input.read(into: buffer)
            if buffer.frameLength == 0 { break }
            try output.write(from: buffer)
        }
    }

    /// Change la fréquence, et ramène à deux voies ce qui en a plus.
    private static func resample(_ input: AVAudioFile, to output: AVAudioFile) throws {
        guard let converter = AVAudioConverter(from: input.processingFormat, to: output.processingFormat) else { throw CocoaError(.fileReadCorruptFile) }
        converter.downmix = true
        converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
        let read = try buffer(input.processingFormat), converted = try buffer(output.processingFormat)
        var failure: (any Error)?
        while true {
            try Task.checkCancellation()
            var problem: NSError?
            let status = converter.convert(to: converted, error: &problem) { _, status in
                do {
                    if input.framePosition < input.length { try input.read(into: read) } else { read.frameLength = 0 }
                } catch {
                    failure = error
                    read.frameLength = 0
                }
                status.pointee = read.frameLength > 0 ? .haveData : .endOfStream
                return read.frameLength > 0 ? read : nil
            }
            if let error = failure ?? problem { throw error }
            if converted.frameLength > 0 { try output.write(from: converted) }
            if status == .endOfStream || status == .error { return }
        }
    }
}

/// Convertit d'avance les prochains morceaux, pour que la carte n'attende pas l'encodeur.
nonisolated struct ConversionQueue {
    /// Conversions menées ensemble : assez pour occuper le Mac, assez peu pour ne pas remplir son disque.
    static let depth = 4

    private let folder = URL.temporaryDirectory.appending(path: "sillon-\(UUID().uuidString)", directoryHint: .isDirectory)
    private var tasks: [UUID: Task<URL, any Error>] = [:]

    mutating func prepare(_ item: DeviceCopier.Item, bitrate: Int) throws {
        guard tasks[item.id] == nil else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "\(item.id.uuidString).m4a", directoryHint: .notDirectory)
        tasks[item.id] = Task(priority: .userInitiated) {
            try AACEncoder.convert(item.file, tags: item.tags, bitrate: bitrate, to: file)
            return file
        }
    }

    /// Le fichier converti, quand il est prêt. À celui qui l'a demandé de le supprimer.
    mutating func take(_ id: UUID) async throws -> URL? {
        guard let task = tasks.removeValue(forKey: id) else { return nil }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    /// Arrête ce qui reste et efface les fichiers temporaires.
    func close() async {
        for task in tasks.values { task.cancel() }
        for task in tasks.values { _ = await task.result }
        try? FileManager.default.removeItem(at: folder)
    }
}
