//
//  CoreSection.swift
//  PVUI
//
//  Created by Joseph Mattiello on 10/27/24.
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif
import PVThemes
import PVLibrary
import PVUIBase
import SkinKitWidgets

/// Shared search and results surface for the two views of the emulator catalog.
struct EmulatorCatalog<Rows: View>: View {
    let title: String
    let prompt: String
    @Binding var searchText: String
    let resultCount: Int
    @ViewBuilder let rows: () -> Rows
    @ObservedObject private var manager = ThemeManager.shared
    @Environment(\.appConsoleStyle) private var console
    #if os(iOS)
    @FocusState private var searchFocused: Bool
    #endif

    var body: some View {
        let palette = manager.currentPalette
        VStack(spacing: 0) {
            Group {
                if let console {
                    ConsoleSearchField(console, text: $searchText) { searchField }
                } else {
                    HStack {
                        Image(systemName: "magnifyingglass").accessibilityHidden(true)
                        searchField
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill").frame(minWidth: 44, minHeight: 44)
                            }
                            .accessibilityLabel("Clear search")
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 48)
                    .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    Text(resultCount == 1 ? "1 result" : "\(resultCount) results")
                        .font(.subheadline.bold())
                        .consoleSectionLabel()
                        .accessibilityAddTraits(.isHeader)
                    if resultCount == 0 {
                        if searchText.isEmpty {
                            ContentUnavailableView("Nothing available", systemImage: "tray")
                        } else {
                            ContentUnavailableView.search(text: searchText)
                        }
                    }
                    rows()
                }
                .padding()
            }
            #if os(tvOS)
            .focusSection()
            #endif
        }
        .frame(maxWidth: 960)
        .frame(maxWidth: .infinity)
        .tvOSSettingsHorizontalPadding()
        .foregroundStyle(console?.ink ?? Color(palette.settingsCellText ?? palette.gameLibraryText))
        .tint(console?.accent ?? Color(palette.defaultTintColor))
        .consoleScreen("Provenance")
        .background(Color(palette.gameLibraryBackground).ignoresSafeArea())
        #if os(tvOS)
        .tvOSNavigationSupport(title: title)
        .catalogToolbarTitle(title, color: console?.ink ?? Color(palette.gameLibraryText))
        #else
        .navigationTitle(title)
        #endif
        .settingsSubpageTracking()
    }

    private var searchField: some View {
        let palette = manager.currentPalette
        let ink = console?.ink ?? Color(palette.settingsCellText ?? palette.gameLibraryText)
        return TextField(prompt, text: $searchText, prompt: Text(prompt).foregroundColor(ink.opacity(0.78)))
            .autocorrectionDisabled()
            .accessibilityLabel(prompt)
            #if os(iOS)
            .focused($searchFocused)
            .frame(minHeight: 44)
            .contentShape([.interaction, .accessibility], Rectangle())
            .simultaneousGesture(TapGesture().onEnded { searchFocused = true })
            #endif
    }
}

#if os(tvOS)
/// Long disclosures need focus stops for scrolling. Select opens the full details at each stop.
struct CatalogDetailButton: ViewModifier {
    let title: String
    let message: String
    var hint: LocalizedStringKey = "Show details"
    @State private var showingDetails = false

    func body(content: Content) -> some View {
        Button {
            showingDetails = true
        } label: {
            HStack(spacing: 16) {
                content
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "info.circle")
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
            }
            .padding(12)
            .contentShape(Rectangle())
        }
        .catalogButtonStyle()
        .accessibilityHint(hint)
        .alert(Text(verbatim: title), isPresented: $showingDetails) {
            Button("Done", role: .cancel) {}
        } message: {
            Text(verbatim: message)
        }
        // The native alert always highlights Done in white, even on dark palettes.
        .tint(.blue)
    }
}

private struct CatalogFocusStyle: ViewModifier {
    @Environment(\.appConsoleStyle) private var console
    @ObservedObject private var manager = ThemeManager.shared

    func body(content: Content) -> some View {
        let accent = console?.accent ?? Color(manager.currentPalette.defaultTintColor)
        content
            .tint(accent)
            .retroFocusButtonStyle(focusScale: 1.02, primaryColor: accent, secondaryColor: accent, showGlow: false)
    }
}
#endif

extension View {
    #if os(tvOS)
    /// The default tvOS title dims while focus is in the list, even on dark palettes.
    func catalogToolbarTitle(_ title: String, color: Color) -> some View {
        toolbar {
            ToolbarItem(placement: .principal) {
                Text(title)
                    .font(.title2.bold())
                    .foregroundStyle(color)
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }
    #endif

    /// Use the catalog tint for remote focus while retaining controller navigation on iOS.
    @ViewBuilder
    func catalogButtonStyle() -> some View {
        #if os(tvOS)
        self.modifier(CatalogFocusStyle())
        #else
        self.controllerButtonStyle(.plain)
        #endif
    }
}

/// Keep the disclosure button separate from links, copy actions and layout choices.
struct CatalogEntry<Icon: View, Summary: View, Details: View>: View {
    @ViewBuilder let icon: () -> Icon
    @ViewBuilder let summary: () -> Summary
    @ViewBuilder let details: () -> Details
    @State private var expanded = false
    @ObservedObject private var manager = ThemeManager.shared
    @Environment(\.appConsoleStyle) private var console
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    #if os(tvOS)
    @ScaledMetric private var iconSize: CGFloat = 72
    #else
    @ScaledMetric private var iconSize: CGFloat = 44
    #endif

    var body: some View {
        let palette = manager.currentPalette
        let accent = console?.accent ?? Color(palette.defaultTintColor)
        VStack(alignment: .leading, spacing: 0) {
            Button { expanded.toggle() } label: {
                HStack(spacing: 12) {
                    if !dynamicTypeSize.isAccessibilitySize {
                        icon()
                            .foregroundStyle(accent)
                            .frame(width: iconSize, height: iconSize)
                            .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        summary()
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.footnote.bold()).foregroundStyle(accent)
                        .accessibilityHidden(true)
                }
                .padding(12)
                .contentShape(Rectangle())
            }
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            .catalogButtonStyle()
            if expanded {
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    details()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
        }
        .background {
            if console == nil {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(palette.settingsCellBackground ?? palette.gameLibraryBackground))
                    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.12)))
            }
        }
        .consoleWidget(.row)
    }
}

struct CoreSection: View {
    let core: PVCore
    let systems: [PVSystem]

    var body: some View {
        CatalogEntry {
            if core.isLibretroCore {
                #if os(tvOS)
                LibretroCoreBadge(size: 54)
                #else
                LibretroCoreBadge(size: 26)
                #endif
            } else {
                #if os(tvOS)
                Image(systemName: "cpu").font(.title3)
                #else
                Image(systemName: "cpu").font(.title2)
                #endif
            }
        } summary: {
            Text(core.projectName).font(.headline)
            Text(systems.count == 1 ? "1 system" : "\(systems.count) systems")
                .font(.subheadline).opacity(0.8)
            if core.isDeprecated {
                Label("Deprecated", systemImage: "exclamationmark.triangle").font(.caption.bold())
            }
            if core.disabled {
                Label("Disabled", systemImage: "nosign").font(.caption.bold())
            }
        } details: {
            if !core.projectVersion.isEmpty {
                Text("Version \(core.projectVersion)").font(.subheadline.monospacedDigit())
            }
            #if os(tvOS)
            if !core.projectURL.isEmpty {
                Label(core.projectURL, systemImage: "link").font(.footnote)
            }
            #else
            if let url = URL(string: core.projectURL), let scheme = url.scheme?.lowercased(),
               ["https", "http"].contains(scheme), url.host != nil {
                Link(destination: url) {
                    Label("Project website", systemImage: "arrow.up.right.square")
                        .frame(minHeight: 44).consoleToolLabel()
                }
            }
            #endif
            Text("Supported systems").font(.subheadline.bold()).consoleSectionLabel()
            if systems.isEmpty {
                Text("No available systems").font(.footnote)
            }
            ForEach(systems.sorted { $0.name < $1.name }, id: \.identifier) { system in
                HStack {
                    CatalogSystemIcon(system: system).frame(width: 24, height: 24)
                    Text(system.name)
                }
                .font(.callout)
                #if os(tvOS)
                .modifier(CatalogDetailButton(
                    title: system.name,
                    message: [
                        system.manufacturer,
                        system.releaseYear > 0 ? String(system.releaseYear) : "",
                        system.games.count == 1 ? "1 game" : "\(system.games.count) games"
                    ].filter { !$0.isEmpty }.joined(separator: " · ")
                ))
                #endif
            }
        }
    }
}

struct CatalogSystemIcon: View {
    let system: PVSystem

    private var icon: Image {
        #if canImport(UIKit)
        if let image = UIImage(named: system.iconName, in: PVUIBase.BundleLoader.myBundle, compatibleWith: nil) {
            return Image(uiImage: image)
        }
        return Image(systemName: "gamecontroller")
        #else
        return Image(system.iconName, bundle: PVUIBase.BundleLoader.myBundle)
        #endif
    }

    var body: some View {
        icon
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .accessibilityHidden(true)
    }
}
