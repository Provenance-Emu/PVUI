import PVSettings
import PVThemes
import SwiftUI

/// Samples the same surface, text and accent roles used by the catalog cards.
struct PaletteCard: View {
    let theme: CustomTheme
    let selected: Bool

    var body: some View {
        let accent = Color(theme.accent.platformColor)
        let text = Color(theme.text.platformColor)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(theme.name)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: selected ? "checkmark.circle.fill" : theme.dark ? "moon.fill" : "sun.max.fill")
                    .foregroundStyle(accent)
            }
            HStack(spacing: 10) {
                Image(systemName: "gamecontroller.fill")
                    .foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 6) {
                    Capsule().fill(text).frame(width: 54, height: 5)
                    Capsule().fill(text.opacity(0.55)).frame(width: 32, height: 4)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(accent)
            }
            .padding(12)
            .background(Color(theme.surface.platformColor), in: RoundedRectangle(cornerRadius: 12))
        }
        .padding(14)
        .foregroundStyle(text)
        .background(Color(theme.background.platformColor), in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(selected ? accent : text.opacity(0.16), lineWidth: selected ? 3 : 1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(theme.name)
        .accessibilityValue(theme.dark ? "Dark" : "Light")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
