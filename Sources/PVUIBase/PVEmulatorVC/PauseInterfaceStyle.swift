import Foundation
import PVFeatureFlags
import PVInterfaceStyles
import PVThemes
import SwiftUI
import SkinKitWidgets

/// Shared by the app and pause menu. Classic restores the saved app palette.
typealias PauseInterfaceStyle = PVInterfaceStyles.InterfaceStyle

extension PauseInterfaceStyle {
    static let defaultsKey = "PauseTileMenu.interfaceStyle"

    func columns(width: CGFloat, available: Int, television: Bool) -> Int {
        if self == .studioRGB { return 1 }
        if television { return 6 }
        return self != .classic && width < 550 ? min(3, available) : available
    }

    #if os(iOS)
    /// Moving previews a selection. Only activation changes the saved preference.
    func responding(to command: PauseMenuNavigationCommand) -> (highlight: Self?, preference: String?) {
        let styles = Self.allCases
        let index = styles.firstIndex(of: self) ?? 0
        switch command {
        case .up, .left: return (styles[max(0, index - 1)], nil)
        case .down, .right: return (styles[min(styles.count - 1, index + 1)], nil)
        case .activate: return (nil, rawValue)
        case .back: return (nil, nil)
        default: return (self, nil)
        }
    }
    #endif

    var title: String { title(classic: String(localized: "Classic")) }
    var theme: WidgetTheme? { consoleID.flatMap { SkinKitWidgets.ConsoleStyle(rawValue: $0)?.theme } }

    var next: Self {
        Self.allCases.drop(while: { $0 != self }).dropFirst().first ?? .classic
    }
}

extension PauseMenuTile {
    /// Quit shares Classic's pink tint with recording controls. Only the action discards progress.
    var usesDestructiveTint: Bool { id == "quit" || colorKey == .red }
}

/// Resolve SkinKit tokens for the active scheme. This palette is transient and never
/// replaces the saved ThemeOption or the user's custom color document.
struct ConsoleInterfacePalette: UXThemePalette {
    let preference: String
    let dark: Bool
    let name: String
    let defaultTintColor: UIColor
    let gameLibraryBackground: UIColor
    let gameLibraryText: UIColor

    private enum CodingKeys: String, CodingKey { case preference, dark }

    init?(style: PauseInterfaceStyle, dark: Bool) {
        guard let theme = style.theme else { return nil }
        self.init(preference: style.rawValue, dark: dark, name: style.title, theme: theme)
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let preference = try values.decode(String.self, forKey: .preference)
        let dark = try values.decode(Bool.self, forKey: .dark)
        let style = PauseInterfaceStyle(storedValue: preference)
        self.init(preference: preference, dark: dark, name: style.title, theme: style.theme ?? .afterglow)
    }

    private init(preference: String, dark: Bool, name: String, theme: WidgetTheme) {
        self.preference = preference
        self.dark = dark
        self.name = name
        // Library cells read these repeatedly. Resolve the scheme and bridge to UIKit once per palette.
        let resolved = theme.resolved(for: dark ? .dark : .light)
        defaultTintColor = UIColor(resolved.color(.accent))
        gameLibraryBackground = UIColor(resolved.color(.surface))
        gameLibraryText = UIColor(resolved.color(.text))
    }

    var gameLibraryHeaderBackground: UIColor { gameLibraryBackground }
    var gameLibraryHeaderText: UIColor { gameLibraryText }
    var gameLibraryCellBackground: UIColor? { gameLibraryHeaderBackground }
    var settingsCellBackground: UIColor? { gameLibraryHeaderBackground }
    var settingsCellText: UIColor? { gameLibraryText }
    var settingsCellTextDetail: UIColor? { gameLibraryText.withAlphaComponent(0.75) }
    var settingsHeaderBackground: UIColor? { gameLibraryBackground }
    var settingsHeaderText: UIColor? { defaultTintColor }
    var navigationBarBackgroundColor: UIColor? { gameLibraryBackground }
    var navigationBarTitleColor: UIColor? { gameLibraryText }
    var uiviewBackground: UIColor? { gameLibraryBackground }
    var tableViewBackgroundColor: UIColor? { gameLibraryBackground }
    var segmentedControlTint: UIColor? { defaultTintColor }
    var segmentedControlSelectedTint: UIColor? { defaultTintColor }
    var menuBackground: UIColor { gameLibraryBackground }
    var menuText: UIColor { gameLibraryText }
    var menuDivider: UIColor { gameLibraryText.withAlphaComponent(0.18) }
    var menuIconTint: UIColor { defaultTintColor }
    var menuHeaderBackground: UIColor { gameLibraryHeaderBackground }
    var menuHeaderIconTint: UIColor { defaultTintColor }
    var keyboardAppearance: UIKeyboardAppearance { dark ? .dark : .light }
}

public extension ThemeManager {
    /// The active SkinKit style, or nil for a native app palette.
    var settingsConsoleStyle: ConsoleStyle? {
        guard let palette = currentPalette as? ConsoleInterfacePalette else { return nil }
        return ConsoleStyle(preference: palette.preference)
    }
}

/// The shared library and pause style picker, shown when pause styles are enabled.
public struct AppInterfaceStylePicker: View {
    @AppStorage(ConsoleWidgetScope.defaultsKey) private var widgetScope = ConsoleWidgetScope.pause
    @AppStorage(PauseInterfaceStyle.defaultsKey) private var stored = PauseInterfaceStyle.classic.rawValue
    @ObservedObject private var stylesEnabled = PVFeatureFlagsManager.shared.flag(.pauseMenuStyles)
    /// Bind to the stored interface style.
    public init() {}

    /// Write Classic to the stored pause style key when choosing a native theme.
    public static func restoreClassic() {
        UserDefaults.standard.set(PauseInterfaceStyle.classic.rawValue, forKey: PauseInterfaceStyle.defaultsKey)
    }

    /// Lists the available styles when enabled.
    public var body: some View {
        if stylesEnabled.value {
            Picker("Interface Style", selection: $stored) {
                ForEach(PauseInterfaceStyle.allCases, id: \.rawValue) { style in
                    Text(style.title).tag(style.rawValue)
                }
            }
            .pickerStyle(.menu)
            .accessibilityHint("Applies to the library, settings and pause menu.")
            if PauseInterfaceStyle(storedValue: stored) != .classic {
                Picker("Custom Controls", selection: $widgetScope) {
                    ForEach(ConsoleWidgetScope.allCases, id: \.self) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityHint("General styling keeps standard controls. Choose custom controls for pause or throughout the app.")
            }
        }
    }
}

/// React to either a changed preference or a host replacing the active palette,
/// even if both palettes have the same light/dark appearance.
enum InterfacePaletteUpdate: Equatable {
    case unchanged
    case install(ConsoleInterfacePalette)
    case restoreSaved

    init(style: PauseInterfaceStyle, current: any UXThemePalette) {
        let active = current as? ConsoleInterfacePalette
        if active?.preference == style.rawValue, style != .classic {
            self = .unchanged
        } else if let desired = ConsoleInterfacePalette(style: style, dark: current.dark) {
            self = .install(desired)
        } else {
            self = active == nil ? .unchanged : .restoreSaved
        }
    }
}

private struct AppInterfaceStyle: ViewModifier {
    @AppStorage(PauseInterfaceStyle.defaultsKey) private var stored = PauseInterfaceStyle.classic.rawValue
    @ObservedObject private var stylesEnabled = PVFeatureFlagsManager.shared.flag(.pauseMenuStyles)
    @ObservedObject private var manager = ThemeManager.shared
    @Environment(\.skinKitWidgetTheme) private var inherited

    func body(content: Content) -> some View {
        let style = stylesEnabled.value ? PauseInterfaceStyle(storedValue: stored) : .classic
        let update = InterfacePaletteUpdate(style: style, current: manager.currentPalette)
        let deck = ConsoleStyle(style.theme)
        return content
            .environment(\.skinKitWidgetTheme, style.theme?.resolved(for: manager.currentPalette.dark ? .dark : .light) ?? inherited)
            .consoleAppWidgets(deck)
            .fontDesign(deck?.type)
            .tint(Color(manager.currentPalette.defaultTintColor))
            .onChange(of: update, initial: true) { _, action in
                switch action {
                case .unchanged: break
                case .install(let palette): manager.setCurrentPalette(palette)
                case .restoreSaved: ThemeManager.applySavedTheme()
                }
            }
    }
}

public extension View {
    /// Apply the chosen interface style and reconcile UIKit palette changes.
    func appInterfaceStyle() -> some View { modifier(AppInterfaceStyle()) }
}
