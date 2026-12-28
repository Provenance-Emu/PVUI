import Foundation
import PVProgressHUD
import PVThemes
import SwiftUI

public extension ProgressHUDStyle {
    /// Provenance's HUD look for a theme palette: the settings card colors with a tinted, glowing outline.
    static func provenance(palette: any UXThemePalette) -> ProgressHUDStyle {
        let tint = Color(platformColor: palette.defaultTintColor)
        let text = Color(platformColor: palette.settingsCellText ?? palette.gameLibraryText)
        return ProgressHUDStyle(
            scrim: palette.dark ? Color.black.opacity(Metrics.darkScrimOpacity) : Color.white.opacity(Metrics.lightScrimOpacity),
            panel: Color(platformColor: palette.settingsCellBackground ?? palette.gameLibraryBackground),
            border: tint,
            borderWidth: Metrics.borderWidth,
            glow: tint,
            title: text,
            detail: palette.settingsCellTextDetail.map(Color.init(platformColor:)) ?? text.opacity(Metrics.detailOpacity),
            tint: tint
        )
    }
}

/// Connects the shared progress HUD to Provenance's theme engine.
@MainActor
public enum ProvenanceProgressHUD {
    private static var themeObserver: NSObjectProtocol?

    /// Styles every progress HUD from `ThemeManager` and keeps it current. Safe to call more than once.
    public static func installTheme() {
        guard themeObserver == nil else { return }
        ProgressHUDTheme.shared.setProvider { .provenance(palette: ThemeManager.shared.currentPalette) }
        themeObserver = NotificationCenter.default.addObserver(forName: .themeDidChange, object: nil, queue: .main) { _ in
            Task { @MainActor in ProgressHUDTheme.shared.themeDidChange() }
        }
    }
}

public extension ProgressHUDPresenter {
    /// Shows a HUD over `view` in the current Provenance theme.
    @MainActor
    @discardableResult
    static func showThemed(
        in view: ProgressHUDHostView,
        title: String? = nil,
        detail: String? = nil,
        progress: Double? = nil,
        blocksInteraction: Bool = true,
        animated: Bool = true
    ) -> ProgressHUDPresenter {
        ProvenanceProgressHUD.installTheme()
        return show(in: view, title: title, detail: detail, progress: progress, blocksInteraction: blocksInteraction, animated: animated)
    }
}

private enum Metrics {
    static let darkScrimOpacity: Double = 0.7
    static let lightScrimOpacity: Double = 0.8
    static let borderWidth: CGFloat = 2
    static let detailOpacity: Double = 0.75
}

private extension Color {
    init(platformColor: UIColor) {
        #if canImport(UIKit)
        self.init(uiColor: platformColor)
        #else
        self.init(nsColor: platformColor)
        #endif
    }
}
