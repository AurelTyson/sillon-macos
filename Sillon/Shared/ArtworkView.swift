import SwiftUI
import TagKit

/// Une pochette, ou un disque dessiné quand il n'y en a pas.
struct ArtworkView: View {
    let artwork: Artwork?
    let url: URL?
    var side: CGFloat = 32
    var radius: CGFloat = 4
    @State private var image: CGImage?

    /// Trois tailles suffisent : la mémoire garde peu d'exemplaires d'une même image.
    private var pixels: Int { side <= 48 ? 96 : side <= 200 ? 400 : 900 }

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else {
                EmptyArtwork()
            }
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: radius))
        .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(.primary.opacity(0.08), lineWidth: 0.5) }
        .task(id: artwork?.hash) {
            guard let artwork, let url else {
                image = nil
                return
            }
            image = ArtworkLoader.shared.cached(artwork, side: pixels)
            if image == nil { image = await ArtworkLoader.shared.thumbnail(artwork, in: url, side: pixels) }
        }
    }
}

extension ArtworkView {
    init(row: TrackRow?, side: CGFloat, radius: CGFloat = 4) {
        self.init(artwork: row?.cover, url: row?.fileURL, side: side, radius: radius)
    }
}

private struct EmptyArtwork: View {
    var body: some View {
        GeometryReader { geometry in
            let side = geometry.size.width
            ZStack {
                Rectangle().fill(.quaternary)
                Circle().fill(.primary.opacity(0.10)).padding(side * 0.14)
                Circle().strokeBorder(.primary.opacity(0.08), lineWidth: max(0.5, side * 0.01)).padding(side * 0.24)
                Circle().fill(.background).padding(side * 0.42)
            }
        }
        .accessibilityLabel("Sans pochette")
    }
}

/// Une pochette, ou une mosaïque de quatre pour un artiste, un genre ou une playlist.
struct MosaicView: View {
    let covers: [TrackRow]
    let side: CGFloat
    var radius: CGFloat = 10

    var body: some View {
        if covers.count >= 4 {
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow { tile(0); tile(1) }
                GridRow { tile(2); tile(3) }
            }
            .clipShape(.rect(cornerRadius: radius))
        } else {
            ArtworkView(row: covers.first, side: side, radius: radius)
        }
    }

    private func tile(_ index: Int) -> some View {
        ArtworkView(row: covers[index], side: side / 2, radius: 0)
    }
}
