//
//  CoreProjectsView.swift
//  PVUI
//
//  Created by Joseph Mattiello on 10/27/24.
//

import SwiftUI
import Defaults
import RealmSwift
import PVLibrary
import PVSettings
import PVUIBase

/// Apply the same visibility rules to search, counts and expanded rows in both catalogs.
struct EmulatorCatalogVisibility {
    let isAppStore: Bool
    let unsupportedCores: Bool

    func includes(_ core: PVCore) -> Bool {
        (!core.disabled || unsupportedCores) && !(isAppStore && core.appStoreDisabled)
    }

    func systems(for core: PVCore) -> [PVSystem] {
        core.supportedSystems.filter { !(isAppStore && $0.appStoreDisabled) }
    }
}

struct CoreProjectsView: View {
    @ObservedResults(PVCore.self, sortDescriptor: RealmSwift.SortDescriptor(keyPath: "projectName")) private var cores
    @Default(.unsupportedCores) private var unsupportedCores
    @State private var searchText = ""

    var body: some View {
        let visibility = EmulatorCatalogVisibility(isAppStore: AppState.shared.isAppStore, unsupportedCores: unsupportedCores)
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let results: [PVCore] = cores.filter { core in
            visibility.includes(core) && (query.isEmpty || core.projectName.localizedStandardContains(query) ||
                visibility.systems(for: core).contains { $0.name.localizedStandardContains(query) })
        }
        EmulatorCatalog(title: "Emulator Cores", prompt: "Search cores or systems", searchText: $searchText, resultCount: results.count) {
            ForEach(results, id: \.identifier) { core in
                CoreSection(core: core, systems: visibility.systems(for: core))
            }
        }
    }
}
