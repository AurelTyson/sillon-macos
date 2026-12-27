import Foundation

/// Lecture et écriture de listes M3U et M3U8.
public struct M3U: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        /// Fichier résolu, ou adresse d'un flux.
        public var url: URL
        public var title: String
        public var artist: String
        /// En secondes.
        public var duration: Double

        public init(url: URL, title: String = "", artist: String = "", duration: Double = 0) {
            self.url = url
            self.title = title
            self.artist = artist
            self.duration = duration
        }
    }

    public struct Options: Codable, Equatable, Sendable {
        public enum Format: String, Codable, CaseIterable, Sendable {
            case m3u8, m3u
            public var fileExtension: String { rawValue }
        }
        public enum Paths: String, Codable, CaseIterable, Sendable { case relative, absolute }

        public var format: Format
        public var paths: Paths
        /// Titres et durées (`#EXTINF`), et nom de la liste.
        public var isExtended: Bool
        /// Fins de ligne et barres obliques de Windows, pour les vieux autoradios.
        public var forWindows: Bool
        /// UTF-8 annoncé par une marque en tête, même en `.m3u` : les baladeurs sous HiBy OS la conseillent.
        public var hasMark: Bool

        public init(format: Format = .m3u8, paths: Paths = .relative, isExtended: Bool = true, forWindows: Bool = false, hasMark: Bool = false) {
            self.format = format
            self.paths = paths
            self.isExtended = isExtended
            self.forWindows = forWindows
            self.hasMark = hasMark
        }
    }

    public var name: String
    public var entries: [Entry]

    public init(name: String, entries: [Entry]) {
        self.name = name
        self.entries = entries
    }

    // MARK: - Écriture

    /// `folder` est le dossier où la liste sera posée : les chemins relatifs en partent.
    public func rendered(in folder: URL, options: Options) -> Data {
        var lines: [String] = []
        if options.isExtended {
            lines.append("#EXTM3U")
            if !name.isEmpty { lines.append("#PLAYLIST:\(Self.singleLine(name))") }
        } else if options.hasMark {
            // Un lecteur qui ne connaît pas la marque abîme la première ligne : que ce ne soit pas un morceau.
            lines.append("#EXTM3U")
        }
        for entry in entries {
            if options.isExtended {
                let seconds = entry.duration > 0 ? Int(entry.duration.rounded()) : -1
                let title = entry.title.isEmpty ? entry.url.deletingPathExtension().lastPathComponent : entry.title
                let label = entry.artist.isEmpty ? title : "\(entry.artist) - \(title)"
                lines.append("#EXTINF:\(seconds),\(Self.singleLine(label))")
            }
            var path = entry.url.isFileURL
                ? (options.paths == .relative ? Self.relativePath(of: entry.url, from: folder) : Self.path(entry.url))
                : entry.url.absoluteString
            if options.forWindows, entry.url.isFileURL { path = path.replacing("/", with: "\\") }
            // Un nom qui commence par « # » passerait pour un commentaire.
            lines.append(path.hasPrefix("#") ? "./\(path)" : path)
        }
        let newline = options.forWindows ? "\r\n" : "\n"
        let text = lines.joined(separator: newline) + newline
        if options.hasMark { return Data([0xEF, 0xBB, 0xBF] + text.composed.utf8) }
        // Le vieux M3U est en Latin-1 ; au-delà, l'UTF-8 est ce que tout le monde lit.
        if options.format == .m3u, let latin1 = text.composed.latin1Bytes { return Data(latin1) }
        return Data(text.utf8)
    }

    private static func singleLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    private static func path(_ url: URL) -> String { url.standardizedFileURL.path(percentEncoded: false) }

    public static func relativePath(of file: URL, from folder: URL) -> String {
        let target = file.standardizedFileURL.pathComponents
        let base = folder.standardizedFileURL.pathComponents.filter { $0 != "" }
        // Rien de commun hormis la racine (autre disque) : seul un chemin absolu a du sens.
        let shared = zip(target, base).prefix { $0 == $1 }.count
        guard shared > 1 else { return path(file) }
        let isOtherVolume = target.count > 2 && target[1] == "Volumes" && shared < 3
        guard !isOtherVolume else { return path(file) }
        return (Array(repeating: "..", count: base.count - shared) + target[shared...]).joined(separator: "/")
    }

    // MARK: - Lecture

    public init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url)
        self.init(data: data, name: url.deletingPathExtension().lastPathComponent, folder: url.deletingLastPathComponent())
    }

    public init(data: Data, name: String, folder: URL) {
        var bytes = Bytes(data)
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes.removeFirst(3) }
        let text = String(bytes: bytes, encoding: .utf8) ?? String(bytes: bytes, encoding: .windowsCP1252) ?? bytes.latin1(0..<bytes.count)

        self.name = name
        entries = []
        var duration = 0.0, title = "", artist = ""
        for line in text.split(whereSeparator: \.isNewline).map({ String($0).trimmed }) where !line.isEmpty {
            if line.hasPrefix("#EXTINF:") {
                let content = line.dropFirst(8)
                let parts = content.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
                duration = max(0, Double(parts[0].prefix { $0.isNumber || $0 == "." || $0 == "-" }) ?? 0)
                let label = parts.count > 1 ? String(parts[1]).trimmed : ""
                if let dash = label.range(of: " - ") {
                    artist = String(label[..<dash.lowerBound])
                    title = String(label[dash.upperBound...])
                } else {
                    title = label
                }
            } else if line.hasPrefix("#PLAYLIST:") {
                self.name = String(line.dropFirst(10)).trimmed
            } else if !line.hasPrefix("#") {
                entries.append(Entry(url: Self.resolve(line, from: folder), title: title, artist: artist, duration: duration))
                (duration, title, artist) = (0, "", "")
            }
        }
    }

    private static func resolve(_ line: String, from folder: URL) -> URL {
        if let url = URL(string: line), let scheme = url.scheme, scheme.count > 1 { return url }
        var path = line
        // Chemin de Windows : « C:\Musique\… » ou « Musique\… ».
        if path.contains("\\"), !path.contains("/") { path = path.replacing("\\", with: "/") }
        if path.hasPrefix("/") { return URL(filePath: path).standardizedFileURL }
        return folder.appending(path: path).standardizedFileURL
    }
}
