//
//  SettingsView.swift
//  UITesting
//
//  Created by Joseph Mattiello on 11/22/24.
//

import SwiftUI
import PVThemes
import PVUIBase
import PVLibrary
import UniformTypeIdentifiers
import PVLogging
#if canImport(FreemiumKit)
import FreemiumKit
#endif

/// Menu delegate for the standalone Settings screen (TV Media and single-page UIs).
///
/// Library actions (Scan ROMs, Update Metadata, Reset Library) use the default
/// `PVMenuDelegate` implementations, which post the notifications `PVAppDelegate`
/// observes. `PVSettingsView` never invokes the side-menu navigation callbacks,
/// so those are intentionally no-ops (#3672).
private final class SettingsLibraryMenuDelegate: PVMenuDelegate {
    static let shared = SettingsLibraryMenuDelegate()

    func didTapImports() {}
    func didTapSettings() {}
    func didTapHome() {}
    func didTapAddGames() {}
    func didTapConsole(with consoleId: String) {}
    func didTapCollection(with collection: Int) {}
    func closeMenu() {}
}

struct SettingsWrapperView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var themeManager: ThemeManager
    #if os(tvOS)
    @Binding var canPop: Bool
    #endif
    #if !os(tvOS)
    /// False where the host has its own way to Help (the tvOS-style layout's side menu).
    private let showsHelp: Bool
    @State private var showingDocumentPicker = false
    #endif
    @State private var importMessage: String? = nil
    @State private var showingImportMessage = false
    @State private var showingSettings = true

    /// Stable across re-renders — must NOT be created inside `body` or SwiftUI
    /// will re-instantiate it on every render cycle, causing an init→observer→
    /// state-change→re-render infinite loop.
    @StateObject private var conflictsController = PVGameLibraryUpdatesController(
        gameImporter: GameImporter.shared
    )
    /// `PVSettingsViewModel` holds its delegate weakly, so it must outlive this
    /// (frequently re-created) view struct — hence the shared instance.
    private let menuDelegate = SettingsLibraryMenuDelegate.shared

    #if os(tvOS)
    init(canPop: Binding<Bool> = .constant(false)) {
        _canPop = canPop
    }
    #else
    init(showsHelp: Bool = true) {
        self.showsHelp = showsHelp
    }
    #endif

    var body: some View {
        // PVSettingsView already contains its own NavigationStack.
        // Do NOT wrap it in another NavigationStack here — nested stacks
        // prevent NavigationLink activation on tvOS.
        settingsView
#if canImport(FreemiumKit)
        .environmentObject(FreemiumKit.shared)
#endif
        #if !os(tvOS)
        .sheet(isPresented: $showingDocumentPicker) {
            DocumentPicker(onImport: importFiles)
        }
        #endif
        .retroAlert("Import Result",
                    message: importMessage ?? "",
                    isPresented: $showingImportMessage) {
            Button("OK", role: .cancel) {}
        }
        #if os(tvOS)
        .toggleStyle(.automatic)
        #else
        .toggleStyle(.button)
        #endif
    }

    @ViewBuilder
    private var settingsView: some View {
        #if os(tvOS)
        PVSettingsView(
            conflictsController: conflictsController,
            menuDelegate: menuDelegate,
            showsDoneButton: false,
            onSubpagePushChanged: { pushed in canPop = pushed }
        ) {
            showingSettings = false
        }
        .navigationBarHidden(true)
        #else
        PVSettingsView(
            conflictsController: conflictsController,
            menuDelegate: menuDelegate,
            showsDoneButton: false,
            showsHelpButton: showsHelp
        ) {
            showingSettings = false
        }
        .navigationBarHidden(true)
        #endif
    }

    private func importFiles(urls: [URL]) {
        ILOG("SettingsView: Importing \(urls.count) files")

        guard let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            ELOG("SettingsView: Could not access documents directory")
            importMessage = "Error: Could not access documents directory"
            showingImportMessage = true
            return
        }

        let importsDirectory = documentsDirectory.appendingPathComponent("Imports", isDirectory: true)

        // Create Imports directory if it doesn't exist
        do {
            try FileManager.default.createDirectory(at: importsDirectory, withIntermediateDirectories: true)
        } catch {
            ELOG("SettingsView: Error creating Imports directory: \(error.localizedDescription)")
            importMessage = "Error creating Imports directory: \(error.localizedDescription)"
            showingImportMessage = true
            return
        }

        var successCount = 0
        var errorMessages = [String]()

        for url in urls {
            let destinationURL = importsDirectory.appendingPathComponent(url.lastPathComponent)

            do {
                // If file already exists, remove it first
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    try FileManager.default.removeItem(at: destinationURL)
                }

                // Copy file to Imports directory
                try FileManager.default.copyItem(at: url, to: destinationURL)
                ILOG("SettingsView: Successfully copied \(url.lastPathComponent) to Imports directory")
                successCount += 1
            } catch {
                ELOG("SettingsView: Error copying file \(url.lastPathComponent): \(error.localizedDescription)")
                errorMessages.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }

        // Prepare result message
        if successCount == urls.count {
            importMessage = "Successfully imported \(successCount) file(s). The game importer will process them shortly."
        } else if successCount > 0 {
            importMessage = "Imported \(successCount) of \(urls.count) file(s). Some files could not be imported."
        } else {
            importMessage = "Failed to import any files. \(errorMessages.first ?? "Unknown error")"
        }

        showingImportMessage = true
    }
}
