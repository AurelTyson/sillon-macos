import Foundation

/// Lit la durée et le débit d'un flux MPEG à partir de sa première trame.
struct MPEGAudio {
    private struct Header {
        var isMPEG1: Bool
        var layer: Int
        var bitrate: Int
        var sampleRate: Int
        var channels: Int
        var length: Int
        var samples: Int
    }

    private(set) var info = AudioInfo(format: .mp3)

    /// `range` délimite l'audio, tags exclus.
    init?(_ reader: FileReader, range: Range<Int>) throws {
        let window = try reader.read(at: range.lowerBound, count: min(range.count, 1 << 17))
        guard let (offset, header) = Self.firstFrame(in: window) else { return nil }
        info.sampleRate = header.sampleRate
        info.channels = header.channels

        let audioSize = range.count - offset
        let frame = Bytes(window[offset..<min(window.count, offset + max(header.length, 200))])
        if let summary = Self.variableSummary(frame, header: header), summary.frames > 0 {
            info.duration = Double(summary.frames * header.samples) / Double(header.sampleRate)
            info.bitrate = Int((Double(audioSize) * 8 / info.duration / 1000).rounded())
            info.isVariableBitrate = summary.isVariable
            info.encoder = summary.encoder
        } else if Self.bitratesVary(in: window, from: offset) {
            // Débit variable sans en-tête : seul le compte des trames donne la durée.
            let frames = try Self.countFrames(reader, range: range.lowerBound + offset..<range.upperBound)
            info.duration = Double(frames * header.samples) / Double(header.sampleRate)
            info.bitrate = Int((Double(audioSize) * 8 / info.duration / 1000).rounded())
            info.isVariableBitrate = true
        } else {
            info.bitrate = header.bitrate
            info.duration = Double(audioSize) * 8 / Double(header.bitrate * 1000)
        }
    }

    private static func bitratesVary(in bytes: Bytes, from start: Int) -> Bool {
        var offset = start
        var first: Int?
        while offset + 4 <= bytes.count, let header = header(bytes, at: offset) {
            if let first, first != header.bitrate { return true }
            first = header.bitrate
            offset += header.length
        }
        return false
    }

    private static func countFrames(_ reader: FileReader, range: Range<Int>) throws -> Int {
        let bytes = try reader.read(at: range.lowerBound, count: range.count)
        var offset = 0, count = 0
        while offset + 4 <= bytes.count {
            if let header = header(bytes, at: offset) {
                count += 1
                offset += header.length
            } else {
                offset += 1
            }
        }
        return max(1, count)
    }

    private static func firstFrame(in bytes: Bytes) -> (Int, Header)? {
        var offset = 0
        while offset + 4 <= bytes.count {
            if bytes[offset] == 0xFF, let header = header(bytes, at: offset) {
                let next = offset + header.length
                // Une seule trame plausible peut être un hasard : la suivante doit l'être aussi.
                if next + 4 > bytes.count || Self.header(bytes, at: next) != nil { return (offset, header) }
            }
            offset += 1
        }
        return nil
    }

    private static let bitrates: [[Int]] = [
        [0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448], // MPEG-1, couche I
        [0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384],    // MPEG-1, couche II
        [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320],     // MPEG-1, couche III
        [0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256],    // MPEG-2, couche I
        [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160],         // MPEG-2, couches II et III
    ]

    private static func header(_ bytes: Bytes, at offset: Int) -> Header? {
        guard bytes[offset] == 0xFF, bytes[offset + 1] & 0xE0 == 0xE0 else { return nil }
        let version = Int(bytes[offset + 1] >> 3) & 3
        let layerCode = Int(bytes[offset + 1] >> 1) & 3
        let bitrateIndex = Int(bytes[offset + 2] >> 4)
        let rateIndex = Int(bytes[offset + 2] >> 2) & 3
        guard version != 1, layerCode != 0, bitrateIndex != 0, bitrateIndex != 15, rateIndex != 3 else { return nil }

        let layer = 4 - layerCode
        let isMPEG1 = version == 3
        let table = isMPEG1 ? layer - 1 : (layer == 1 ? 3 : 4)
        let bitrate = bitrates[table][bitrateIndex]
        let divisor = version == 3 ? 1 : (version == 2 ? 2 : 4)
        let sampleRate = [44100, 48000, 32000][rateIndex] / divisor
        let padding = Int(bytes[offset + 2] >> 1) & 1
        let samples = layer == 1 ? 384 : (layer == 3 && !isMPEG1 ? 576 : 1152)
        let length = layer == 1
            ? (12 * bitrate * 1000 / sampleRate + padding) * 4
            : samples / 8 * bitrate * 1000 / sampleRate + padding
        let channels = bytes[offset + 3] >> 6 == 3 ? 1 : 2
        return Header(
            isMPEG1: isMPEG1, layer: layer, bitrate: bitrate, sampleRate: sampleRate,
            channels: channels, length: length, samples: samples
        )
    }

    /// En-têtes Xing/Info (LAME) et VBRI (Fraunhofer) : le nombre exact de trames.
    private static func variableSummary(_ frame: Bytes, header: Header) -> (frames: Int, isVariable: Bool, encoder: String)? {
        let sideInfo = header.isMPEG1 ? (header.channels == 1 ? 17 : 32) : (header.channels == 1 ? 9 : 17)
        let xing = 4 + sideInfo
        if frame.hasPrefix("Xing", at: xing) || frame.hasPrefix("Info", at: xing), xing + 12 <= frame.count {
            let flags = frame.be32(xing + 4)
            guard flags & 1 != 0 else { return nil }
            let encoder = frame.count >= xing + 129 && frame[xing + 120] >= 0x41
                ? frame.latin1(xing + 120..<xing + 129).filter { $0.isASCII && !$0.isNewline && $0 != "\0" }.trimmed
                : ""
            return (frame.be32(xing + 8), frame.hasPrefix("Xing", at: xing), encoder)
        }
        if frame.hasPrefix("VBRI", at: 36), frame.count >= 54 {
            return (frame.be32(50), true, "Fraunhofer")
        }
        return nil
    }
}
