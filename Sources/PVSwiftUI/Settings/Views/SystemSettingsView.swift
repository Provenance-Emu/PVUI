//
//  SystemSettingsView.swift
//  PVUI
//
//  Created by Joseph Mattiello on 10/27/24.
//

import SwiftUI
import PVLibrary
import Defaults
import SkinKitWidgets
import RealmSwift
import PVPrimitives
import PVThemes
import PVSettings
import PVCoreBridge
import PVUIBase

struct SystemSettingsView: View {
    @ObservedResults(PVSystem.self) private var systems
    @ObservedResults(PVCore.self, sortDescriptor: RealmSwift.SortDescriptor(keyPath: "projectName")) private var projects
    @State private var searchText = ""
    @Default(.unsupportedCores) private var unsupportedCores

    /// Observe the forward links so a core edit refreshes search, counts and open disclosures together.
    private func coresBySystem(_ visibility: EmulatorCatalogVisibility) -> [String: [PVCore]] {
        var index: [String: [PVCore]] = [:]
        for core in projects where visibility.includes(core) {
            for system in core.supportedSystems {
                index[system.identifier, default: []].append(core)
            }
        }
        return index
    }

    var body: some View {
        let visibility = EmulatorCatalogVisibility(isAppStore: AppState.shared.isAppStore, unsupportedCores: unsupportedCores)
        let index = coresBySystem(visibility)
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let results = systems.filter { system in
            guard !visibility.isAppStore || !system.appStoreDisabled else { return false }
            let cores = index[system.identifier] ?? []
            guard !cores.isEmpty || unsupportedCores else { return false }
            return query.isEmpty || system.name.localizedStandardContains(query) ||
                system.manufacturer.localizedStandardContains(query) ||
                cores.contains { $0.projectName.localizedStandardContains(query) } ||
                system.BIOSes?.contains { $0.descriptionText.localizedStandardContains(query) || $0.expectedFilename.localizedStandardContains(query) } == true
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        EmulatorCatalog(title: "Systems", prompt: "Search systems, cores or BIOS files", searchText: $searchText, resultCount: results.count) {
            ForEach(results, id: \.identifier) { system in
                SystemSection(system: system, cores: index[system.identifier] ?? [], visibility: visibility)
            }
        }
    }
}

private struct SystemSection: View {
    let system: PVSystem
    let cores: [PVCore]
    let visibility: EmulatorCatalogVisibility
    @Default(.controllerLayoutVariantsBySystem) private var variantsBySystem

    var body: some View {
        let level = system.coreSupportLevel(isAppStore: visibility.isAppStore, unsupportedCores: visibility.unsupportedCores)
        CatalogEntry {
            CatalogSystemIcon(system: system).padding(7)
        } summary: {
            Text(system.name).font(.headline)
            HStack(spacing: 10) {
                Label(system.games.count == 1 ? "1 game" : "\(system.games.count) games", systemImage: "gamecontroller")
                Label(cores.count == 1 ? "1 core" : "\(cores.count) cores", systemImage: "cpu")
            }
            .font(.subheadline)
            .opacity(0.8)
            if level != .fullySupported {
                Label(level.label, systemImage: level.icon).font(.caption.bold())
            }
        } details: {
            if level != .fullySupported {
                Text(level.explanation).font(.footnote)
            }
            if !cores.isEmpty {
                Text("Emulator cores").font(.subheadline.bold()).consoleSectionLabel()
                ForEach(cores, id: \.identifier) { core in
                    HStack {
                        if core.isLibretroCore {
                            #if os(tvOS)
                            LibretroCoreBadge(size: 36)
                            #else
                            LibretroCoreBadge()
                            #endif
                        } else {
                            Image(systemName: "cpu").accessibilityHidden(true)
                        }
                        Text(core.displayName)
                        if core.disabled {
                            Text("Disabled").font(.caption.bold())
                        }
                    }
                    .font(.callout)
                    #if os(tvOS)
                    .modifier(CatalogDetailButton(
                        title: core.displayName,
                        message: [
                            core.isLibretroCore ? "Libretro core" : "Native core",
                            core.projectVersion.isEmpty ? "" : "Version \(core.projectVersion)",
                            core.projectURL
                        ].filter { !$0.isEmpty }.joined(separator: "\n")
                    ))
                    #endif
                }
            }
            controllerVariantSection
            if let files = system.BIOSes, !files.isEmpty {
                Text("BIOS files").font(.subheadline.bold()).consoleSectionLabel()
                ForEach(files) { bios in
                    Divider()
                    BIOSRow(bios: bios)
                }
            }
        }
    }

    /// Controller layout variant picker — only shown for systems with multiple layouts
    @ViewBuilder
    private var controllerVariantSection: some View {
        if let sysID = SystemIdentifier(rawValue: system.identifier),
           let variants = sysID.availableControllerLayoutVariants,
           variants.count > 1 {
            let storedVariantID = variantsBySystem[system.identifier]
            let normalizedVariantID: String = {
                if let storedVariantID, variants.contains(where: { $0.id == storedVariantID }) {
                    return storedVariantID
                }
                return variants[0].id
            }()

            ControllerLayoutVariantPicker(
                variants: variants,
                selectedVariantID: normalizedVariantID
            ) { newVariantID in
                if newVariantID == variants[0].id {
                    Defaults.setControllerLayoutVariant(nil, forSystemID: system.identifier)
                } else {
                    Defaults.setControllerLayoutVariant(newVariantID, forSystemID: system.identifier)
                }
            }
            .task(id: storedVariantID) {
                if let stale = storedVariantID,
                   !variants.contains(where: { $0.id == stale }) {
                    Defaults.setControllerLayoutVariant(nil, forSystemID: system.identifier)
                }
            }
        }
    }
}

struct BIOSRow: View {
    let bios: PVBIOS
    @State private var biosStatus: BIOSStatus?
    @State private var showCopiedAlert = false

    /// Offer the expected checksum only when the BIOS needs attention.
    private var isMatched: Bool {
        if case .match = biosStatus?.state { return true }
        return false
    }

    #if os(tvOS)
    /// Keep the alert from inserting a hyphen into a long hexadecimal value.
    private var checksumLines: String {
        let checksum = bios.expectedMD5.uppercased()
        guard checksum.count == 32 else { return checksum }
        return "\(checksum.prefix(16))\n\(checksum.suffix(16))"
    }
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(bios.descriptionText).font(.callout.bold())
            Text(bios.expectedFilename).font(.footnote.monospaced())
            if let status = biosStatus {
                statusIndicator(for: status).font(.footnote.weight(.medium))
            } else {
                Text("Checking…").font(.footnote)
            }
            #if !os(tvOS)
            Text("\(bios.expectedSize) bytes").font(.caption)
            Text(bios.expectedMD5.uppercased()).font(.caption.monospaced())
                .fixedSize(horizontal: false, vertical: true)
            #endif
            #if os(iOS) || os(visionOS)
            if biosStatus != nil, !isMatched {
                Button {
                    UIPasteboard.general.string = bios.expectedMD5.uppercased()
                    showCopiedAlert = true
                } label: {
                    Label("Copy MD5", systemImage: "doc.on.doc")
                        .font(.footnote.bold()).frame(minHeight: 44).consoleToolLabel()
                }
                .controllerButtonStyle(.plain)
            }
            #endif
        }
        #if os(tvOS)
        .modifier(CatalogDetailButton(
            title: bios.descriptionText,
            message: "\(bios.expectedFilename)\n\(bios.expectedSize) bytes\n\nMD5\n\(checksumLines)",
            hint: "Show the expected file size and MD5 checksum"
        ))
        #endif
        .task {
            biosStatus = (bios as BIOSStatusProvider).status
        }
        .pvAlert(isPresented: $showCopiedAlert) {
            PVAlert(
                title: "MD5 Copied",
                message: "The MD5 for \(bios.expectedFilename) has been copied to the pasteboard"
            )
        }
    }

    @ViewBuilder
    private func statusIndicator(for status: BIOSStatus) -> some View {
        switch status.state {
        case .match:
            Label("Verified", systemImage: "checkmark.circle.fill")
        case .missing:
            Label(status.required ? "Required file missing" : "Optional file missing",
                  systemImage: status.required ? "exclamationmark.triangle.fill" : "minus.circle")
        case let .mismatch(mismatches):
            Label("Mismatch", systemImage: "exclamationmark.circle.fill")
            Text(mismatches.map { $0.description }.joined(separator: ", "))
        }
    }
}
