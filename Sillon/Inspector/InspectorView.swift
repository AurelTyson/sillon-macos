import SwiftUI
import TagKit

/// L'éditeur de droite. Il agit sur toute la sélection : un champ modifié l'est dans tous les morceaux choisis.
struct InspectorView: View {
    @Environment(AppModel.self) private var app
    @AppStorage("ongletEditeur") private var tab = Tab.tags

    enum Tab: String, CaseIterable, Identifiable {
        case tags = "Tags", images = "Images", lyrics = "Paroles", file = "Fichier"
        var id: Self { self }

        var label: LocalizedStringKey {
            switch self {
            case .tags: "Tags"
            case .images: "Images"
            case .lyrics: "Paroles"
            case .file: "Fichier"
            }
        }
    }

    var body: some View {
        let ids = app.browser.selectedIDs
        if ids.isEmpty {
            ContentUnavailableView("Rien de sélectionné", systemImage: "music.note", description: Text("Choisis un ou plusieurs morceaux pour modifier leurs tags."))
        } else {
            VStack(spacing: 0) {
                InspectorHeader(ids: ids)
                Picker("Rubrique", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                Divider()
                Group {
                    switch tab {
                    case .tags: TagsPane(ids: ids)
                    case .images: ImagesPane(ids: ids)
                    case .lyrics: LyricsPane(ids: ids)
                    case .file: FilePane(ids: ids)
                    }
                }
                // Une autre sélection repart de champs neufs.
                .id(ids)
            }
        }
    }
}

private struct InspectorHeader: View {
    @Environment(AppModel.self) private var app
    let ids: [UUID]

    var body: some View {
        let tracks = app.library.tracks(ids)
        HStack(spacing: 14) {
            CoverWell(ids: ids, side: 84)
            VStack(alignment: .leading, spacing: 3) {
                if let track = tracks.first, tracks.count == 1 {
                    Text(track.row.displayTitle).font(.title3.bold()).lineLimit(2)
                    Text(track.row.artist.isEmpty ? String(localized: "Artiste inconnu") : track.row.artist).foregroundStyle(.secondary).lineLimit(1)
                    StarsView(stars: track.row.stars) { app.rate($0) }.padding(.top, 3)
                } else {
                    Text(Formats.tracks(tracks.count)).font(.title3.bold())
                    Text(Formats.longTime(tracks.reduce(0) { $0 + $1.info.duration })).foregroundStyle(.secondary)
                    StarsView(stars: commonStars(tracks)) { app.rate($0) }.padding(.top, 3)
                }
                if tracks.contains(where: \.isDirty) {
                    Button("Annuler les modifications", systemImage: "arrow.uturn.backward") { app.library.revert(ids) }
                        .buttonStyle(.borderless).font(.caption).padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    private func commonStars(_ tracks: [Track]) -> Int {
        let stars = Set(tracks.map(\.row.stars))
        return stars.count == 1 ? stars.first ?? 0 : 0
    }
}

// MARK: - Tags

private struct TagsPane: View {
    let ids: [UUID]
    @AppStorage("detailsOuverts") private var showsDetails = false
    @AppStorage("creditsOuverts") private var showsCredits = false
    @AppStorage("triOuvert") private var showsSort = false
    @AppStorage("autresOuverts") private var showsExtras = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                field(.title)
                field(.artist)
                field(.album)
                field(.albumArtist)
                HStack(alignment: .top, spacing: 10) { field(.genre); field(.date).frame(width: 96) }
                HStack(alignment: .top, spacing: 10) {
                    PairField(label: String(localized: "Piste"), ids: ids, number: .trackNumber, total: .trackTotal)
                    PairField(label: String(localized: "Disque"), ids: ids, number: .discNumber, total: .discTotal)
                }
                HStack(alignment: .top, spacing: 10) { field(.bpm); field(.initialKey) }
                CompilationToggle(ids: ids)
                field(.comment)

                section(String(localized: "Détails"), isExpanded: $showsDetails, [
                    .subtitle, .discSubtitle, .grouping, .mood, .language, .originalDate, .publisher, .copyright,
                    .catalogNumber, .barcode, .isrc, .mediaType, .website, .encodedBy, .encoderSettings,
                ])
                section(String(localized: "Crédits et classique"), isExpanded: $showsCredits, [
                    .composer, .lyricist, .conductor, .remixer, .work, .movementName, .movementNumber, .movementTotal,
                ])
                section(String(localized: "Ordre de tri"), isExpanded: $showsSort, [.titleSort, .artistSort, .albumSort, .albumArtistSort, .composerSort])
                DisclosureGroup("Autres champs", isExpanded: $showsExtras) { ExtrasEditor(ids: ids).padding(.top, 8) }
                    .font(.headline)
            }
            .padding(16)
        }
    }

    private func field(_ field: TagField) -> TagFieldEditor { TagFieldEditor(field: field, ids: ids) }

    private func section(_ title: String, isExpanded: Binding<Bool>, _ fields: [TagField]) -> some View {
        DisclosureGroup(title, isExpanded: isExpanded) {
            VStack(alignment: .leading, spacing: 12) { ForEach(fields) { field($0) } }.padding(.top, 8).font(.body)
        }
        .font(.headline)
    }
}

/// Valeur d'un champ dans la sélection : la même partout, ou plusieurs.
enum CommonValue: Equatable {
    case same(String), mixed

    init(_ values: some Sequence<String>) {
        let distinct = Set(values)
        self = distinct.count > 1 ? .mixed : .same(distinct.first ?? "")
    }

    var text: String { if case .same(let text) = self { text } else { "" } }
}

struct TagFieldEditor: View {
    @Environment(AppModel.self) private var app
    let field: TagField
    let ids: [UUID]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            FieldLabel(field.label, isChanged: app.library.tracks(ids).contains { $0.tags[field] != $0.saved.tags[field] })
            DraftField(
                label: field.label,
                value: CommonValue(app.library.tracks(ids).lazy.map { $0.tags[field] }),
                isMultiline: field.isMultiline,
                isCompact: field == .date,
                suggestions: suggestions
            ) { text in
                app.library.type(ids, key: field.rawValue) { $0.tags[field] = text }
            }
        }
        .help(field.isMultiValued ? "Plusieurs valeurs : sépare-les par un point-virgule" : "")
    }

    /// Valeurs déjà employées dans la bibliothèque, pour garder une seule orthographe.
    private func suggestions(_ text: String) -> [String] {
        guard text.count > 1 else { return [] }
        let path: KeyPath<TrackRow, String>
        switch field {
        case .artist, .albumArtist: path = \.artist
        case .album: path = \.album
        case .genre: path = \.genre
        case .composer: path = \.composer
        default: return []
        }
        var found = Set(app.library.tracks.lazy.map { $0.row[keyPath: path] })
        if field == .genre { found.formUnion(ID3Genres.all) }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .anchored]
        let matches = found.filter { $0 != text && $0.range(of: text, options: options) != nil }
        return Array(matches.sorted().prefix(8))
    }
}

struct FieldLabel: View {
    let title: String
    let isChanged: Bool

    init(_ title: String, isChanged: Bool = false) {
        self.title = title
        self.isChanged = isChanged
    }

    var body: some View {
        HStack(spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            if isChanged { Circle().fill(.tint).frame(width: 5, height: 5).accessibilityLabel("Modifié") }
        }
    }
}

/// Champ de saisie qui garde ce qu'on tape tel quel : le modèle peut le normaliser
/// (« A ; B » → « A; B ») sans déplacer le curseur.
struct DraftField: View {
    @Environment(AppModel.self) private var app
    let label: String
    let value: CommonValue
    var isMultiline = false
    /// Champ étroit : « Valeurs multiples » n'y tient pas.
    var isCompact = false
    var suggestions: (String) -> [String] = { _ in [] }
    let onChange: (String) -> Void
    @State private var draft: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(
            label,
            text: Binding(get: { draft ?? value.text }, set: { text in
                guard text != (draft ?? value.text) else { return }
                draft = text
                onChange(text)
            }),
            prompt: Text(value == .mixed ? (isCompact ? "—" : "Valeurs multiples") : ""),
            axis: isMultiline ? .vertical : .horizontal
        )
        .labelsHidden()
        .lineLimit(isMultiline ? 2...6 : 1...1)
        .textFieldStyle(.roundedBorder)
        .focused($isFocused)
        .textInputSuggestions {
            if isFocused, let draft {
                ForEach(suggestions(draft), id: \.self) { Text($0).textInputCompletion($0) }
            }
        }
        // La valeur a changé sans nous (annulation, traitement par lot) : on montre la nouvelle.
        .onChange(of: value) { if !app.library.isTyping { draft = nil } }
        .onChange(of: isFocused) {
            guard !isFocused else { return }
            draft = nil
            app.library.endTyping()
        }
    }
}

private struct PairField: View {
    @Environment(AppModel.self) private var app
    let label: String
    let ids: [UUID]
    let number: TagField
    let total: TagField

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            FieldLabel(label, isChanged: app.library.tracks(ids).contains {
                $0.tags[number] != $0.saved.tags[number] || $0.tags[total] != $0.saved.tags[total]
            })
            HStack(spacing: 5) {
                editor(number)
                Text("sur").font(.caption).foregroundStyle(.secondary)
                editor(total)
            }
        }
    }

    private func editor(_ field: TagField) -> some View {
        let value = CommonValue(app.library.tracks(ids).lazy.map { $0.tags[field] })
        return DraftField(label: field.label, value: value, isCompact: true) { text in
            app.library.type(ids, key: field.rawValue) { $0.tags[field] = text.filter(\.isNumber) }
        }
        .multilineTextAlignment(.center)
    }
}

private struct CompilationToggle: View {
    @Environment(AppModel.self) private var app
    let ids: [UUID]

    var body: some View {
        let tracks = app.library.tracks(ids)
        Toggle("Fait partie d’une compilation", sources: tracks.map { track in
            Binding(get: { track.tags.isCompilation }, set: { isOn in
                app.library.edit(ids, named: String(localized: "Compilation")) { $0.isCompilation = isOn }
            })
        }, isOn: \.self)
    }
}

// MARK: - Autres champs

/// Champs propres au format, désignés par leur clé d'origine.
private struct ExtrasEditor: View {
    @Environment(AppModel.self) private var app
    let ids: [UUID]
    @State private var newKey = ""

    /// Une clé peut revenir plusieurs fois dans un fichier : on la désigne par son rang.
    private struct Slot: Hashable {
        let key: String
        let rank: Int

        func index(in tags: AudioTags) -> Int? {
            let indices = tags.extras.indices.filter { tags.extras[$0].key == key }
            return indices.indices.contains(rank) ? indices[rank] : nil
        }
    }

    var body: some View {
        let tracks = app.library.tracks(ids)
        VStack(alignment: .leading, spacing: 12) {
            ForEach(slots(tracks), id: \.self) { slot in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        FieldLabel(slot.key)
                        Spacer()
                        Button("Supprimer \(slot.key)", systemImage: "minus.circle") { remove(slot) }
                            .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary)
                    }
                    let values = tracks.map { track in slot.index(in: track.tags).map { track.tags.extras[$0].value } ?? "" }
                    DraftField(label: slot.key, value: CommonValue(values), isMultiline: true) { set($0, at: slot) }
                }
            }
            HStack {
                TextField("Nouveau champ", text: $newKey, prompt: Text("Nom du nouveau champ")).labelsHidden().onSubmit(add)
                Button("Ajouter", action: add).disabled(newKey.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .font(.body)
    }

    private func slots(_ tracks: [Track]) -> [Slot] {
        var seen: Set<Slot> = [], slots: [Slot] = []
        for track in tracks {
            var ranks: [String: Int] = [:]
            for extra in track.tags.extras {
                let slot = Slot(key: extra.key, rank: ranks[extra.key, default: 0])
                ranks[extra.key, default: 0] += 1
                if seen.insert(slot).inserted { slots.append(slot) }
            }
        }
        return slots
    }

    private func set(_ text: String, at slot: Slot) {
        app.library.type(ids, key: "extra-\(slot.key)-\(slot.rank)") { snapshot in
            if let index = slot.index(in: snapshot.tags) {
                snapshot.tags.extras[index].value = text
            } else {
                snapshot.tags.extras.append(ExtraField(key: slot.key, value: text))
            }
        }
    }

    private func remove(_ slot: Slot) {
        app.library.edit(ids, named: String(localized: "Supprimer un champ")) { tags in
            if let index = slot.index(in: tags) { tags.extras.remove(at: index) }
        }
    }

    private func add() {
        let key = newKey.trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return }
        app.library.edit(ids, named: String(localized: "Ajouter un champ")) { $0.extras.append(ExtraField(key: key, value: "")) }
        newKey = ""
    }
}

// MARK: - Paroles

private struct LyricsPane: View {
    @Environment(AppModel.self) private var app
    let ids: [UUID]

    var body: some View {
        let value = CommonValue(app.library.tracks(ids).lazy.map { $0.tags[.lyrics] })
        TextEditor(text: Binding(get: { value.text }, set: { text in
            guard text != value.text else { return }
            app.library.type(ids, key: "lyrics") { $0.tags[.lyrics] = text }
        }))
        .font(.body)
        .lineSpacing(4)
        .scrollContentBackground(.hidden)
        .padding(12)
        .overlay {
            if value.text.isEmpty {
                Text(value == .mixed ? "Les paroles diffèrent selon les morceaux.\nTaper ici les remplace toutes." : "Colle ou tape les paroles ici.")
                    .multilineTextAlignment(.center).foregroundStyle(.tertiary).allowsHitTesting(false)
            }
        }
    }
}
