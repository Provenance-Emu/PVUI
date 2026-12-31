import Foundation
import PVSettings

/// Color presets use the same editable document as imported and photo-derived palettes.
enum CatalogPalette: String, CaseIterable, Identifiable {
    case tidepool, kiln, signal, blueprint, afterglow, matcha

    var id: Self { self }

    var theme: CustomTheme {
        switch self {
        case .tidepool:
            CustomTheme(name: "Tidepool", dark: true,
                        background: 0x071C23, surface: 0x10333A, text: 0xE5FAF6, accent: 0x54EBC6)
        case .kiln:
            CustomTheme(name: "Kiln", dark: false,
                        background: 0xF5EBDD, surface: 0xFFF9F0, text: 0x33211C, accent: 0xA1391F)
        case .signal:
            CustomTheme(name: "Signal Amber", dark: true,
                        background: 0x15130F, surface: 0x2C261C, text: 0xFFF0CF, accent: 0xFFBE4B)
        case .blueprint:
            CustomTheme(name: "Blueprint", dark: false,
                        background: 0xDDEAF9, surface: 0xF5FAFF, text: 0x102C49, accent: 0x194BA6)
        case .afterglow:
            CustomTheme(name: "Afterglow", dark: true,
                        background: 0x210F2F, surface: 0x3C204B, text: 0xFFF2FE, accent: 0xFF91C2)
        case .matcha:
            CustomTheme(name: "Matcha", dark: false,
                        background: 0xE4EBD6, surface: 0xF8FBEF, text: 0x1C3021, accent: 0x36632A)
        }
    }
}

/// A palette is its complete set of values. Two revisions with the same name can coexist.
enum PaletteArchive {
    /// Previous custom colors are saved automatically, newest first.
    static let historyLimit = 20

    static func replacing(_ previous: CustomTheme, with next: CustomTheme, in saved: [CustomTheme]) -> [CustomTheme] {
        var result = saved.filter { $0 != next }
        guard previous != next, previous != .starter,
              !CatalogPalette.allCases.contains(where: { $0.theme == previous }),
              !ConsoleThemePreset.allCases.contains(where: { $0.theme == previous }) else { return result }
        result.removeAll { $0 == previous }
        result.insert(previous, at: 0)
        return Array(result.prefix(historyLimit))
    }

    static func label(for theme: CustomTheme, in saved: [CustomTheme]) -> String {
        let differences = detail(for: theme, in: saved)
        return differences.isEmpty ? theme.name : "\(theme.name), \(differences)"
    }

    /// Show the same distinguishing values in the row, VoiceOver and the delete confirmation.
    static func detail(for theme: CustomTheme, in saved: [CustomTheme]) -> String {
        let others = saved.filter { $0.name == theme.name && $0 != theme }
        guard !others.isEmpty else { return "" }
        var parts: [String] = []
        if others.contains(where: { $0.dark != theme.dark }) {
            parts.append(theme.dark ? "Dark" : "Light")
        }
        let roles: [(String, KeyPath<CustomTheme, ThemeColor>)] = [
            ("Accent", \.accent), ("Background", \.background), ("Panels", \.surface), ("Text", \.text)
        ]
        for (role, key) in roles where others.contains(where: { $0[keyPath: key] != theme[keyPath: key] }) {
            parts.append("\(role) \(theme[keyPath: key].hex)")
        }
        return parts.joined(separator: ", ")
    }
}

extension CustomTheme {
    /// Choose the foreground with the best worst-case contrast across both reading surfaces.
    var mostReadableText: ThemeColor {
        let black = ThemeColor(rgb: 0)
        let white = ThemeColor(rgb: 0xFFFFFF)
        func minimum(_ color: ThemeColor) -> Double {
            min(color.contrastRatio(with: surface), color.contrastRatio(with: background))
        }
        return minimum(black) >= minimum(white) ? black : white
    }
}
