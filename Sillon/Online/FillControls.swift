import SwiftUI

/// Ce qu'on reprend d'Internet : seulement ce qui manque ou tout, et quels champs.
struct FillControls: View {
    @Binding var replaces: Bool
    @Binding var parts: Set<AlbumCompletion.Part>
    var choices = AlbumCompletion.Part.allCases

    var body: some View {
        HStack {
            Picker("Remplir", selection: $replaces) {
                Text("Ce qui manque").tag(false)
                Text("Tout, en remplaçant").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Menu("Champs") {
                ForEach(choices) { part in
                    Toggle(part.label, isOn: Binding(
                        get: { parts.contains(part) },
                        set: { if $0 { parts.insert(part) } else { parts.remove(part) } }
                    ))
                }
            }
            .fixedSize()
        }
    }
}
