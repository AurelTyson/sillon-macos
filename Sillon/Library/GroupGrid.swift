import SwiftUI

/// Albums, artistes ou genres en vignettes. Un clic sélectionne tous leurs morceaux, deux les ouvrent.
struct GroupGrid: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 156, maximum: 210), spacing: 18, alignment: .top)], spacing: 22) {
                ForEach(app.browser.groups) { group in
                    GroupTile(group: group)
                }
            }
            .padding(20)
        }
        .background { Color.clear.contentShape(.rect).onTapGesture { app.browser.selection = [] } }
        .overlay {
            if app.browser.groups.isEmpty, !app.browser.search.isEmpty { ContentUnavailableView.search(text: app.browser.search) }
        }
    }
}

private struct GroupTile: View {
    @Environment(AppModel.self) private var app
    let group: Browser.Group
    @State private var isHovered = false

    private var isSelected: Bool { !group.trackIDs.isEmpty && app.browser.selection.isSuperset(of: group.trackIDs) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geometry in
                MosaicView(covers: group.covers, side: geometry.size.width, radius: 10)
                    .shadow(color: .black.opacity(isHovered ? 0.3 : 0.16), radius: isHovered ? 12 : 6, y: 4)
                    .overlay(alignment: .bottomTrailing) {
                        if isHovered {
                            Button("Lire", systemImage: "play.fill") {
                                if let id = group.trackIDs.first { app.player.play(id, in: group.trackIDs) }
                            }
                            .labelStyle(.iconOnly).buttonStyle(.glassProminent).buttonBorderShape(.circle).controlSize(.large)
                            .padding(10)
                            .transition(.opacity)
                        }
                    }
            }
            .aspectRatio(1, contentMode: .fit)
            VStack(alignment: .leading, spacing: 1) {
                Text(group.title).font(.headline).lineLimit(1)
                Text(group.subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(8)
        .background(isSelected ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 16))
        .overlay { if isSelected { RoundedRectangle(cornerRadius: 16).strokeBorder(.tint, lineWidth: 2) } }
        .contentShape(.rect)
        .onHover { hovering in withAnimation(.easeOut(duration: 0.15)) { isHovered = hovering } }
        .gesture(TapGesture(count: 2).onEnded { app.browser.open(group.id) })
        .simultaneousGesture(TapGesture().onEnded(select))
        .contextMenu {
            Button("Ouvrir") { app.browser.open(group.id) }
            Divider()
            TrackMenu(app: app, ids: Set(group.trackIDs))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { app.browser.open(group.id) }
    }

    private func select() {
        let ids = Set(group.trackIDs)
        if NSEvent.modifierFlags.contains(.command) {
            if isSelected { app.browser.selection.subtract(ids) } else { app.browser.selection.formUnion(ids) }
        } else {
            app.browser.selection = ids
        }
    }
}
