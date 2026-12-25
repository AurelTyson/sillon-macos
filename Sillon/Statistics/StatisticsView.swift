import SwiftUI

/// La bibliothèque en chiffres. Une barre ouvre les morceaux qu'elle compte.
struct StatisticsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let statistics = app.browser.statistics
        if statistics.trackCount == 0, !app.browser.search.isEmpty {
            ContentUnavailableView.search(text: app.browser.search)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Totals(statistics: statistics)
                    HStack(alignment: .top, spacing: 20) {
                        VStack(spacing: 20) {
                            BarCard(title: "Genres", bars: statistics.genres, open: open)
                            BarCard(title: "Qualité du son", bars: statistics.qualities, open: open)
                            BarCard(title: "Formats", bars: statistics.formats, open: open)
                            BarCard(title: "Notes", bars: statistics.ratings, open: open)
                        }
                        VStack(spacing: 20) {
                            DecadeCard(bars: statistics.decades, open: open)
                            BarCard(title: "Artistes les plus présents", bars: statistics.artists, open: open)
                            BarCard(title: "Ce qui manque", bars: statistics.missing, open: open)
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func open(_ bar: Statistics.Bar) {
        let browser = app.browser
        switch bar.target {
        case .genre(let name): browser.open(.genre(name))
        case .artist(let name): browser.open(.artist(name))
        case .facet(let facet): browser.open(.facet(facet))
        case .genres: browser.section = .genres
        case .artists: browser.section = .artists
        case .missing(let info):
            browser.missingFilter = [info]
            browser.section = .incomplete
        }
    }
}

private struct Totals: View {
    let statistics: Statistics

    var body: some View {
        HStack(spacing: 12) {
            tile("Morceaux", statistics.trackCount.formatted())
            tile("Albums", statistics.albumCount.formatted())
            tile("Artistes", statistics.artistCount.formatted())
            tile("Durée", Formats.longTime(statistics.duration))
            tile("Taille", Formats.size(statistics.fileSize))
        }
    }

    private func tile(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            Text(value).font(.title.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }
}

/// Une barre par ligne : le nom, la barre, le nombre.
private struct BarCard: View {
    let title: LocalizedStringKey
    let bars: [Statistics.Bar]
    let open: (Statistics.Bar) -> Void

    var body: some View {
        if !bars.isEmpty {
            let largest = bars.map(\.count).max() ?? 1
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(bars) { bar in
                        BarButton(bar: bar, open: open) { isHovered in
                            HStack(spacing: 10) {
                                Text(bar.label).lineLimit(1).truncationMode(.middle).frame(width: 150, alignment: .leading)
                                GeometryReader { geometry in
                                    UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4)
                                        .fill(bar.fill).opacity(isHovered ? 1 : 0.85)
                                        .frame(width: max(3, geometry.size.width * Double(bar.count) / Double(largest)))
                                }
                                .frame(height: 14)
                                Text(bar.count.formatted()).monospacedDigit().foregroundStyle(.secondary).frame(minWidth: 34, alignment: .trailing)
                            }
                            .padding(.vertical, 5)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }
}

/// Le temps va de gauche à droite : ici, les barres sont debout.
private struct DecadeCard: View {
    let bars: [Statistics.Bar]
    let open: (Statistics.Bar) -> Void
    private let height: CGFloat = 130

    var body: some View {
        if !bars.isEmpty {
            let largest = max(1, bars.map(\.count).max() ?? 1)
            VStack(alignment: .leading, spacing: 8) {
                Text("Décennies").font(.headline).accessibilityAddTraits(.isHeader)
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(bars) { bar in
                        BarButton(bar: bar, open: open) { isHovered in
                            VStack(spacing: 4) {
                                Text(bar.count > 0 ? bar.count.formatted() : " ").monospacedDigit().foregroundStyle(.secondary)
                                UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4)
                                    .fill(bar.fill).opacity(isHovered ? 1 : 0.85)
                                    .frame(maxWidth: 24)
                                    .frame(height: bar.count > 0 ? max(3, height * Double(bar.count) / Double(largest)) : 0)
                                Rectangle().fill(.separator).frame(height: 1)
                                Text(bar.label).lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .font(.callout)
                            .frame(maxWidth: .infinity, alignment: .bottom)
                        }
                        .disabled(bar.count == 0)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }
}

private struct BarButton<Content: View>: View {
    let bar: Statistics.Bar
    let open: (Statistics.Bar) -> Void
    @ViewBuilder let content: (Bool) -> Content
    @State private var isHovered = false

    var body: some View {
        Button { open(bar) } label: { content(isHovered).contentShape(.rect) }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .help("\(bar.label) : \(Formats.tracks(bar.count))")
            .accessibilityLabel("\(bar.label), \(Formats.tracks(bar.count))")
    }
}

extension Statistics.Bar {
    fileprivate var fill: AnyShapeStyle { isLack ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint) }
}

extension View {
    fileprivate func card() -> some View {
        padding(16).background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 12))
    }
}
