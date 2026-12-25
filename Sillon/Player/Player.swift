import AVFoundation
import Observation

/// Le petit lecteur du bas de la fenêtre, pour vérifier à l'oreille ce qu'on est en train de ranger.
@Observable
final class Player: NSObject {
    private(set) var current: UUID?
    private(set) var isPlaying = false
    private(set) var duration = 0.0
    /// Forme d'onde du morceau en cours, entre 0 et 1.
    private(set) var waveform: [Float] = []
    var time = 0.0
    var volume: Float = UserDefaults.standard.object(forKey: "volume") as? Float ?? 0.8 {
        didSet {
            audio?.volume = volume
            UserDefaults.standard.set(volume, forKey: "volume")
        }
    }
    private(set) var problem: String?

    @ObservationIgnored private var queue: [UUID] = []
    @ObservationIgnored private var audio: AVAudioPlayer?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var analysis: Task<Void, Never>?
    @ObservationIgnored private let library: Library

    init(library: Library) { self.library = library }

    var track: Track? { current.flatMap { library[$0] } }

    func play(_ id: UUID, in queue: [UUID]) {
        self.queue = queue
        start(id)
    }

    func toggle() {
        guard let audio else { return }
        if audio.isPlaying { audio.pause() } else { audio.play() }
        isPlaying = audio.isPlaying
        follow()
    }

    func next() { step(1) }

    /// Revient au début du morceau, ou au précédent si on vient de commencer.
    func previous() {
        if time > 3 { seek(to: 0) } else { step(-1) }
    }

    func seek(to time: Double) {
        audio?.currentTime = min(max(0, time), duration)
        self.time = audio?.currentTime ?? 0
    }

    func stop() {
        clock?.cancel()
        analysis?.cancel()
        audio?.stop()
        audio = nil
        (current, isPlaying, time, duration, waveform) = (nil, false, 0, 0, [])
    }

    private func step(_ offset: Int) {
        guard let current, let index = queue.firstIndex(of: current), queue.indices.contains(index + offset) else {
            if offset > 0 { stop() } else { seek(to: 0) }
            return
        }
        start(queue[index + offset])
    }

    private func start(_ id: UUID) {
        guard let track = library[id] else { return }
        problem = nil
        do {
            // Le fichier sur le disque porte encore son ancien nom tant qu'on n'a pas enregistré.
            let audio = try AVAudioPlayer(contentsOf: track.saved.url)
            audio.delegate = self
            audio.volume = volume
            audio.play()
            self.audio?.stop()
            self.audio = audio
            (current, isPlaying, time, duration) = (id, true, 0, audio.duration)
            follow()
            analyze(track.saved.url)
        } catch {
            stop()
            problem = String(localized: "Lecture impossible : \(error.localizedDescription)")
        }
    }

    private func follow() {
        clock?.cancel()
        guard isPlaying else { return }
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, let audio, !Task.isCancelled else { return }
                time = audio.currentTime
            }
        }
    }

    private func analyze(_ url: URL) {
        analysis?.cancel()
        waveform = []
        analysis = Task { [weak self] in
            let peaks = await Self.peaks(of: url)
            if !Task.isCancelled { self?.waveform = peaks }
        }
    }

    @concurrent private nonisolated static func peaks(of url: URL, count: Int = 160) async -> [Float] {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return [] }
        let size = AVAudioFrameCount(max(1, file.length / Int64(count)))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: size) else { return [] }
        var peaks: [Float] = []
        while peaks.count < count, !Task.isCancelled, (try? file.read(into: buffer, frameCount: size)) != nil, buffer.frameLength > 0 {
            guard let samples = buffer.floatChannelData?[0] else { break }
            var sum: Float = 0
            for index in stride(from: 0, to: Int(buffer.frameLength), by: 4) { sum += samples[index] * samples[index] }
            peaks.append((sum / Float(max(1, buffer.frameLength / 4))).squareRoot())
        }
        let highest = peaks.max() ?? 0
        return highest > 0 ? peaks.map { $0 / highest } : []
    }
}

extension Player: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.next() }
    }
}
