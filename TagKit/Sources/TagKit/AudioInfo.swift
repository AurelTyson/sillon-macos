import Foundation

public enum AudioFormat: String, Codable, CaseIterable, Sendable {
    case mp3 = "MP3"
    case aac = "AAC"
    case alac = "Apple Lossless"
    case flac = "FLAC"
    case wav = "WAV"
    case aiff = "AIFF"

    public var isLossless: Bool { self != .mp3 && self != .aac }
}

/// Caractéristiques techniques, en lecture seule.
public struct AudioInfo: Equatable, Codable, Sendable {
    public var format: AudioFormat
    /// Durée en secondes.
    public var duration: Double = 0
    /// Débit moyen en kbit/s.
    public var bitrate: Int = 0
    public var isVariableBitrate = false
    public var sampleRate: Int = 0
    public var channels: Int = 0
    public var bitDepth: Int = 0
    public var encoder: String = ""
    /// Types de tags trouvés, par exemple « ID3v2.3, ID3v1 ».
    public var tagKinds: String = ""

    public init(format: AudioFormat) { self.format = format }
}
