import Foundation

nonisolated enum Formats {
    /// « 3:42 », ou « 1:02:05 » au-delà d'une heure.
    static func time(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let duration = Duration.seconds(total)
        return total >= 3600
            ? duration.formatted(.time(pattern: .hourMinuteSecond))
            : duration.formatted(.time(pattern: .minuteSecond))
    }

    /// « 1 h 12 min », pour la durée d'un ensemble.
    static func longTime(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return String(localized: "\(minutes) min") }
        return String(localized: "\(minutes / 60) h \(minutes % 60) min")
    }

    static func size(_ bytes: Int) -> String { bytes.formatted(.byteCount(style: .file)) }

    static func tracks(_ count: Int) -> String { String(localized: "\(count) morceaux") }

    static func summary(_ rows: [TrackRow]) -> String {
        let duration = rows.reduce(0) { $0 + $1.duration }
        let size = rows.reduce(0) { $0 + $1.fileSize }
        return [tracks(rows.count), longTime(duration), Self.size(size)].joined(separator: " · ")
    }
}
