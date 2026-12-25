import SwiftUI
import TagKit
import UniformTypeIdentifiers

/// La pochette de la sélection. On y dépose une image, ou on clique pour en choisir une.
struct CoverWell: View {
    @Environment(AppModel.self) private var app
    let ids: [UUID]
    let side: CGFloat
    @State private var isTargeted = false

    var body: some View {
        let covers = distinctCovers
        Button { ArtworkActions(app: app, ids: ids).choose() } label: {
            ZStack {
                if covers.count > 1 {
                    MosaicView(covers: covers.count >= 4 ? covers : Array(covers.prefix(1)), side: side, radius: 8)
                        .overlay(alignment: .bottom) {
                            Text("Plusieurs").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                                .background(.regularMaterial, in: .capsule).padding(5)
                        }
                } else {
                    ArtworkView(row: covers.first, side: side, radius: 8)
                }
            }
            .shadow(color: .black.opacity(0.2), radius: 5, y: 2)
            .overlay { if isTargeted { RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: 3) } }
        }
        .buttonStyle(.plain)
        .help("Dépose une image ici, ou clique pour en choisir une")
        .accessibilityLabel("Pochette")
        .dropDestination(for: DroppedImage.self) { images, _ in
            guard let image = images.first else { return false }
            return ArtworkActions(app: app, ids: ids).setCover(image.data)
        } isTargeted: { isTargeted = $0 }
        .contextMenu { ArtworkMenu(ids: ids) }
    }

    private var distinctCovers: [TrackRow] {
        var seen: Set<String> = []
        return app.library.tracks(ids).map(\.row).filter { $0.cover.map { seen.insert($0.hash).inserted } ?? false }
    }
}

/// Une image déposée depuis le Finder, un navigateur ou une autre app.
struct DroppedImage: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { DroppedImage(data: $0) }
        ProxyRepresentation { (url: URL) in DroppedImage(data: try Data(contentsOf: url)) }
    }
}

/// Actions sur les images de plusieurs morceaux à la fois.
struct ArtworkActions {
    let app: AppModel
    let ids: [UUID]

    @discardableResult
    func setCover(_ data: Data) -> Bool {
        guard let artwork = ArtworkLoader.importImage(data) else { return false }
        setCover(artwork)
        return true
    }

    private func setCover(_ artwork: Artwork) {
        app.library.edit(ids, named: String(localized: "Changer la pochette")) { tags in
            tags.artworks.removeAll { $0.kind == .frontCover || $0.kind == .other }
            tags.artworks.insert(artwork, at: 0)
        }
    }

    func choose() {
        guard let artwork = ImagePicker.choose(message: String(localized: "Choisis la pochette pour \(Formats.tracks(ids.count)).")) else { return }
        setCover(artwork)
    }

    func paste() {
        let pasteboard = NSPasteboard.general
        guard let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff), setCover(data) else { return NSSound.beep() }
    }

    func add(kind: Artwork.Kind) {
        guard let artwork = ImagePicker.choose(kind: kind) else { return }
        app.library.edit(ids, named: String(localized: "Ajouter une image")) { $0.artworks.append(artwork) }
    }

    func removeAll() {
        app.library.edit(ids, named: String(localized: "Retirer les images")) { $0.artworks = [] }
    }

    func export(_ artwork: Artwork, of track: Track) {
        guard let data = TagFile.artworkData(artwork, in: track.saved.url) else {
            app.library.report = .init(title: String(localized: "L’image n’a pas pu être lue"), failures: [
                .init(name: track.saved.url.lastPathComponent, reason: String(localized: "Le fichier a disparu ou a changé."))
            ])
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(track.row.album.isEmpty ? track.row.displayTitle : track.row.album).\(artwork.fileExtension)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url)
        } catch {
            app.library.report = .init(title: String(localized: "L’image n’a pas pu être enregistrée"), failures: [
                .init(name: url.lastPathComponent, reason: error.localizedDescription)
            ])
        }
    }
}

struct ArtworkMenu: View {
    @Environment(AppModel.self) private var app
    let ids: [UUID]

    var body: some View {
        let actions = ArtworkActions(app: app, ids: ids)
        Button("Choisir une image…") { actions.choose() }
        Button("Coller l’image") { actions.paste() }
        if let track = app.library.tracks(ids).first(where: { $0.tags.cover != nil }), let cover = track.tags.cover {
            Button("Enregistrer l’image…") { actions.export(cover, of: track) }
            Divider()
            Button("Retirer les images", role: .destructive) { actions.removeAll() }
        }
    }
}

struct ImagesPane: View {
    @Environment(AppModel.self) private var app
    let ids: [UUID]

    var body: some View {
        let tracks = app.library.tracks(ids)
        ScrollView {
            VStack(spacing: 16) {
                CoverWell(ids: ids, side: 220)
                HStack {
                    Button("Choisir…") { ArtworkActions(app: app, ids: ids).choose() }
                    Button("Coller") { ArtworkActions(app: app, ids: ids).paste() }
                    Button("Tout retirer", role: .destructive) { ArtworkActions(app: app, ids: ids).removeAll() }
                        .disabled(tracks.allSatisfy(\.tags.artworks.isEmpty))
                }
                if tracks.count == 1, let track = tracks.first {
                    ForEach(track.tags.artworks.indices, id: \.self) { index in
                        ArtworkRow(track: track, index: index)
                    }
                } else {
                    Text("Une image choisie ici va dans \(Formats.tracks(tracks.count)).").font(.callout).foregroundStyle(.secondary)
                }
                Menu("Ajouter une autre image") {
                    ForEach(Artwork.Kind.allCases, id: \.self) { kind in
                        Button(kind.label) { ArtworkActions(app: app, ids: ids).add(kind: kind) }
                    }
                }
                .fixedSize()
            }
            .padding(16)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct ArtworkRow: View {
    @Environment(AppModel.self) private var app
    let track: Track
    let index: Int

    var body: some View {
        // L'image a pu être retirée entre deux dessins de la liste.
        if track.tags.artworks.indices.contains(index) {
            let artwork = track.tags.artworks[index]
            HStack(alignment: .top, spacing: 10) {
                ArtworkView(artwork: artwork, url: track.saved.url, side: 52, radius: 6)
                VStack(alignment: .leading, spacing: 5) {
                    Picker("Rôle", selection: Binding(get: { artwork.kind }, set: { kind in
                        app.library.edit([track.id], named: String(localized: "Rôle de l’image")) { $0.artworks[index].kind = kind }
                    })) {
                        ForEach(Artwork.Kind.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    DraftField(label: String(localized: "Description"), value: .same(artwork.caption)) { text in
                        app.library.type([track.id], key: "image-\(index)") { $0.tags.artworks[index].caption = text }
                    }
                    Text("\(artwork.width) × \(artwork.height) · \(artwork.fileExtension.uppercased()) · \(Formats.size(artwork.byteCount))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                VStack(spacing: 8) {
                    Button("Enregistrer l’image", systemImage: "square.and.arrow.down") {
                        ArtworkActions(app: app, ids: [track.id]).export(artwork, of: track)
                    }
                    Button("Retirer l’image", systemImage: "trash") {
                        app.library.edit([track.id], named: String(localized: "Retirer l’image")) { $0.artworks.remove(at: index) }
                    }
                }
                .labelStyle(.iconOnly).buttonStyle(.borderless)
            }
            .padding(10)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
        }
    }
}
