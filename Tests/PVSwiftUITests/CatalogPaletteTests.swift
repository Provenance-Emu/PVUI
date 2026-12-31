import PVSettings
import XCTest
@testable import PVSwiftUI

final class CatalogPaletteTests: XCTestCase {
    func testEveryPresetHasReadableTextAndAccent() {
        for preset in CatalogPalette.allCases {
            let theme = preset.theme
            XCTAssertTrue(theme.hasValidName)
            for surface in [theme.background, theme.surface] {
                XCTAssertGreaterThanOrEqual(theme.text.contrastRatio(with: surface), 4.5, theme.name)
                XCTAssertGreaterThanOrEqual(theme.accent.contrastRatio(with: surface), 4.5, theme.name)
            }
            XCTAssertEqual(theme.mostReadableText.rgb, theme.dark ? 0xFFFFFF : 0)
        }
    }

    func testSwitchingPreservesEditsWithTheSameName() {
        var first = CustomTheme.starter
        first.name = "My colors"
        var second = first
        second.accent = CatalogPalette.tidepool.theme.accent
        let saved = PaletteArchive.replacing(first, with: second, in: [])
        XCTAssertEqual(saved, [first])
        XCTAssertEqual(PaletteArchive.replacing(second, with: first, in: saved), [second])
        XCTAssertEqual(PaletteArchive.replacing(second, with: second, in: saved), saved)
    }

    func testUnmodifiedPresetsNeedNoBackup() {
        let preset = CatalogPalette.kiln.theme
        XCTAssertTrue(PaletteArchive.replacing(.starter, with: preset, in: []).isEmpty)
        XCTAssertTrue(PaletteArchive.replacing(preset, with: .starter, in: []).isEmpty)
    }

    func testConsolePresetsOnlyUseHistoryAfterEditing() {
        for preset in ConsoleThemePreset.allCases {
            var edited = preset.theme
            edited.accent = CatalogPalette.tidepool.theme.accent
            let saved = PaletteArchive.replacing(preset.theme, with: .starter, in: [edited])
            XCTAssertEqual(saved, [edited], preset.theme.name)
            XCTAssertEqual(PaletteArchive.replacing(edited, with: preset.theme, in: []), [edited], preset.theme.name)
        }
    }

    func testOnlyTheMostRecentCustomRevisionsAreKept() {
        var theme = CustomTheme.starter
        var saved: [CustomTheme] = []
        for index in 0...PaletteArchive.historyLimit {
            theme.name = "Palette \(index)"
            saved = PaletteArchive.replacing(theme, with: .starter, in: saved)
        }
        XCTAssertEqual(saved.count, PaletteArchive.historyLimit)
        XCTAssertEqual(saved.first?.name, "Palette \(PaletteArchive.historyLimit)")
        XCTAssertEqual(saved.last?.name, "Palette 1")
    }

    func testReusedRevisionSurvivesTheNextEviction() {
        var recent = CustomTheme.starter
        recent.name = "Reused"
        let saved = (1..<PaletteArchive.historyLimit).map { index in
            var theme = CustomTheme.starter
            theme.name = "Palette \(index)"
            return theme
        } + [recent]
        let refreshed = PaletteArchive.replacing(recent, with: .starter, in: saved)
        XCTAssertEqual(refreshed, [recent] + Array(saved.dropLast()))
        var newTheme = recent
        newTheme.name = "New"
        let updated = PaletteArchive.replacing(newTheme, with: .starter, in: refreshed)
        XCTAssertEqual(updated.count, PaletteArchive.historyLimit)
        XCTAssertEqual(Array(updated.prefix(2)), [newTheme, recent])
    }

    func testVisibleDetailsIncludeOnlyChangedValues() {
        let current = CatalogPalette.kiln.theme
        var saved = current
        saved.text = ThemeColor(rgb: 0)
        XCTAssertEqual(PaletteArchive.detail(for: saved, in: [current]), "Text \(saved.text.hex)")
        saved = current
        saved.dark.toggle()
        XCTAssertEqual(PaletteArchive.detail(for: saved, in: [current]), "Dark")
        XCTAssertEqual(PaletteArchive.detail(for: current, in: [saved]), "Light")
        XCTAssertTrue(PaletteArchive.detail(for: saved, in: [CatalogPalette.matcha.theme]).isEmpty)
    }

    func testAccessibleLabelsDistinguishSameNamedRevisions() {
        let first = CatalogPalette.kiln.theme
        var second = first
        second.text = ThemeColor(rgb: 0)
        var third = first
        third.dark.toggle()
        let saved = [first, second, third]
        XCTAssertEqual(Set(saved.map { PaletteArchive.label(for: $0, in: saved) }).count, saved.count)
        XCTAssertEqual(PaletteArchive.label(for: first, in: [first]), first.name)
    }
}
