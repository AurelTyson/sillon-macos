import SwiftUI

/// Note en étoiles. Cliquer sur la note actuelle l'efface.
struct StarsView: View {
    let stars: Int
    var size: CGFloat = 13
    var onChange: ((Int) -> Void)?

    var body: some View {
        HStack(spacing: size * 0.15) {
            ForEach(1...5, id: \.self) { index in
                Image(systemName: index <= stars ? "star.fill" : "star")
                    .font(.system(size: size))
                    .foregroundStyle(index <= stars ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                    .contentShape(.rect)
                    .onTapGesture { onChange?(index == stars ? 0 : index) }
                    .allowsHitTesting(onChange != nil)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Note")
        .accessibilityValue("\(stars) sur 5")
        .accessibilityAdjustableAction { direction in
            onChange?(min(5, max(0, stars + (direction == .increment ? 1 : -1))))
        }
    }
}
