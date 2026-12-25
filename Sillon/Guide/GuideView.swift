import SwiftUI

/// La fenêtre du guide : les chapitres à gauche, le texte à droite.
struct GuideView: View {
    static let windowID = "guide"

    @Environment(AppModel.self) private var app
    @State private var search = ""

    var body: some View {
        let chapters = Guide.shared.chapters(matching: search)
        NavigationSplitView {
            List(chapters, selection: Binding(get: { app.guideTopic }, set: { if let topic = $0 { app.guideTopic = topic } })) { chapter in
                Label(chapter.title, systemImage: chapter.topic.symbol)
            }
            .overlay { if chapters.isEmpty { ContentUnavailableView.search(text: search) } }
            .searchable(text: $search, placement: .sidebar, prompt: "Chercher dans le guide")
            .navigationSplitViewColumnWidth(min: 230, ideal: 250, max: 320)
        } detail: {
            if let chapter = Guide.shared.chapters.first(where: { $0.topic == app.guideTopic }) {
                // Un autre chapitre se lit depuis le début.
                ChapterView(chapter: chapter).id(chapter.topic)
            }
        }
        .onChange(of: search) {
            if let first = chapters.first, !chapters.contains(where: { $0.topic == app.guideTopic }) { app.guideTopic = first.topic }
        }
        .environment(\.openURL, OpenURLAction { link in
            guard let topic = Guide.shared.topic(for: link) else { return .systemAction }
            search = ""
            app.guideTopic = topic
            return .handled
        })
        .frame(minWidth: 720, minHeight: 420)
    }
}

/// Le bouton « ? » d'une fenêtre : il ouvre le guide au bon chapitre.
struct GuideLink: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    let topic: GuideTopic

    init(_ topic: GuideTopic) { self.topic = topic }

    var body: some View {
        HelpLink {
            app.guideTopic = topic
            openWindow(id: GuideView.windowID)
        }
        .help("Guide : \(Guide.shared.title(of: topic))")
    }
}

private struct ChapterView: View {
    let chapter: Guide.Chapter

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(chapter.title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                // Le texte est figé : la place d'un bloc suffit à le reconnaître.
                ForEach(Array(chapter.blocks.enumerated()), id: \.offset) { _, block in BlockView(block: block) }
            }
            .lineSpacing(3)
            .textSelection(.enabled)
            .frame(maxWidth: 660, alignment: .leading)
            .padding(32)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct BlockView: View {
    let block: Guide.Block

    var body: some View {
        switch block {
        case .heading(let text):
            Text(text).font(.title3.bold()).padding(.top, 10).accessibilityAddTraits(.isHeader)
        case .paragraph(let text):
            Text(text).fixedSize(horizontal: false, vertical: true)
        case .bullets(let items):
            ItemList(items: items) { _ in "•" }
        case .steps(let items):
            ItemList(items: items) { "\($0 + 1)." }
        case .code(let text):
            Text(text)
                .font(.callout.monospaced())
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background.secondary, in: .rect(cornerRadius: 10))
        case .table(let rows):
            GuideTable(rows: rows)
        }
    }
}

private struct ItemList: View {
    let items: [AttributedString]
    let marker: (Int) -> String

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                GridRow {
                    Text(marker(index)).foregroundStyle(.secondary).monospacedDigit().gridColumnAlignment(.trailing)
                    Text(item).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct GuideTable: View {
    let rows: [[AttributedString]]

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 20, verticalSpacing: 9) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                if index > 0 { Divider() }
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { column, cell in
                        Text(cell)
                            .fontWeight(index == 0 ? .semibold : nil)
                            .foregroundStyle(index == 0 ? .secondary : .primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: column == 0 ? 210 : .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding(16)
        .background(.background.secondary, in: .rect(cornerRadius: 10))
    }
}
