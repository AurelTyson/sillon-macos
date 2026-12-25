import CryptoKit
import Foundation
import ImageIO
import Synchronization
import UniformTypeIdentifiers

/// Description d'une image. Ses octets restent dans le fichier audio, ou dans
/// `ArtworkVault` quand elle vient d'être ajoutée : une grande bibliothèque tient en mémoire.
public struct Artwork: Identifiable, Hashable, Codable, Sendable {
    /// Rôles d'image définis par ID3 et repris par FLAC, dans l'ordre de leur code.
    public enum Kind: Int, CaseIterable, Codable, Sendable {
        case other, fileIcon, otherIcon, frontCover, backCover, leaflet, media, leadArtist, artist, conductor
        case band, composer, lyricist, recordingLocation, duringRecording, duringPerformance, screenCapture
        case brightFish, illustration, bandLogo, publisherLogo

        public var label: String {
            switch self {
            case .other: "Autre"
            case .fileIcon: "Icône 32 × 32"
            case .otherIcon: "Autre icône"
            case .frontCover: "Pochette"
            case .backCover: "Dos"
            case .leaflet: "Livret"
            case .media: "Disque"
            case .leadArtist: "Artiste principal"
            case .artist: "Artiste"
            case .conductor: "Chef d’orchestre"
            case .band: "Groupe"
            case .composer: "Compositeur"
            case .lyricist: "Parolier"
            case .recordingLocation: "Lieu d’enregistrement"
            case .duringRecording: "Pendant l’enregistrement"
            case .duringPerformance: "Pendant le concert"
            case .screenCapture: "Capture vidéo"
            case .brightFish: "Poisson coloré"
            case .illustration: "Illustration"
            case .bandLogo: "Logo du groupe"
            case .publisherLogo: "Logo du label"
            }
        }
    }

    public var hash: String
    public var mime: String
    public var kind: Kind
    public var caption: String
    public var byteCount: Int
    public var width: Int
    public var height: Int

    public var id: String { "\(hash)-\(kind.rawValue)" }

    init(payload: Data, mime declared: String? = nil, kind: Kind = .frontCover, caption: String = "") {
        hash = payload.contentHash
        self.kind = kind
        self.caption = caption
        byteCount = payload.count
        let source = CGImageSourceCreateWithData(payload as CFData, nil)
        let detected = source.flatMap(CGImageSourceGetType).flatMap { UTType($0 as String)?.preferredMIMEType }
        mime = detected ?? declared ?? "image/jpeg"
        let properties = source.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }
        width = properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
        height = properties?[kCGImagePropertyPixelHeight] as? Int ?? 0
    }

    public var fileExtension: String {
        switch mime {
        case "image/jpeg", "image/jpg": "jpg"
        default: UTType(mimeType: mime)?.preferredFilenameExtension ?? "jpg"
        }
    }
}

/// Garde les octets des images ajoutées ou retirées pendant la session,
/// pour pouvoir les écrire, les copier d'un fichier à l'autre et annuler.
public final class ArtworkVault: Sendable {
    public static let shared = ArtworkVault()
    private let storage = Mutex<[String: Data]>([:])

    public init() {}

    @discardableResult
    public func store(_ data: Data, kind: Artwork.Kind = .frontCover, caption: String = "") -> Artwork {
        let artwork = Artwork(payload: data, kind: kind, caption: caption)
        keep(data, hash: artwork.hash)
        return artwork
    }

    public func keep(_ data: Data, hash: String) {
        storage.withLock { $0[hash] = data }
    }

    public func data(for hash: String) -> Data? {
        storage.withLock { $0[hash] }
    }
}

extension Sequence where Element == UInt8 {
    fileprivate var hexadecimal: String {
        let digits = Array("0123456789abcdef".utf8)
        var text = Bytes()
        for byte in self {
            text.append(digits[Int(byte >> 4)])
            text.append(digits[Int(byte & 0x0F)])
        }
        return String(decoding: text, as: UTF8.self)
    }
}

extension Data {
    var contentHash: String { SHA256.hash(data: self).prefix(16).hexadecimal }
}

extension Array where Element == UInt8 {
    var contentHash: String { SHA256.hash(data: self).prefix(16).hexadecimal }
}
