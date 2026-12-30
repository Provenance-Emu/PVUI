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
}
