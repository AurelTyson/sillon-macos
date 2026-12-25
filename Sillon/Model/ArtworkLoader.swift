import AppKit
import ImageIO
import TagKit
import UniformTypeIdentifiers

/// Vignettes des pochettes, décodées hors du fil principal et gardées en mémoire tant qu'il y a de la place.
nonisolated final class ArtworkLoader: Sendable {
    static let shared = ArtworkLoader()
    // NSCache se protège lui-même des accès simultanés.
    private nonisolated(unsafe) let cache = NSCache<NSString, CGImage>()

    private init() { cache.totalCostLimit = 256 << 20 }

    private func key(_ artwork: Artwork, _ side: Int) -> NSString { "\(artwork.hash)-\(side)" as NSString }

    func cached(_ artwork: Artwork, side: Int) -> CGImage? { cache.object(forKey: key(artwork, side)) }

    @concurrent func thumbnail(_ artwork: Artwork, in url: URL, side: Int) async -> CGImage? {
        if let image = cached(artwork, side: side) { return image }
        guard !Task.isCancelled, let data = TagFile.artworkData(artwork, in: url),
              let image = Self.downsample(data, side: side) else { return nil }
        cache.setObject(image, forKey: key(artwork, side), cost: image.bytesPerRow * image.height)
        return image
    }

    private static func downsample(_ data: Data, side: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Réduit une image et la garde prête à écrire. `nil` si elle est illisible.
    static func resize(_ artwork: Artwork, in url: URL, side: Int, quality: Double) -> Artwork? {
        guard let data = TagFile.artworkData(artwork, in: url), let image = downsample(data, side: side),
              let encoded = encode(image, as: .jpeg, quality: quality) else { return nil }
        return ArtworkVault.shared.store(encoded, kind: artwork.kind, caption: artwork.caption)
    }

    static func encode(_ image: CGImage, as type: UTType, quality: Double = 0.9) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// Prépare une image choisie par l'utilisateur : JPEG et PNG tels quels, le reste converti en JPEG.
    static func importImage(_ data: Data, kind: Artwork.Kind = .frontCover) -> Artwork? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }) else { return nil }
        if type == .jpeg || type == .png { return ArtworkVault.shared.store(data, kind: kind) }
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let encoded = encode(image, as: .jpeg) else { return nil }
        return ArtworkVault.shared.store(encoded, kind: kind)
    }

    /// Rend les images d'un fichier disponibles pour d'autres fichiers.
    static func keep(_ artworks: [Artwork], from url: URL) {
        for artwork in artworks where ArtworkVault.shared.data(for: artwork.hash) == nil {
            if let data = TagFile.artworkData(artwork, in: url) { ArtworkVault.shared.keep(data, hash: artwork.hash) }
        }
    }
}
