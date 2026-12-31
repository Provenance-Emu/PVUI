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

    struct Project {
        let core: PVCore
        let systems: [PVSystem]
    }

    /// App Store projects need at least one visible system, even for a direct name match.
    func project(for core: PVCore, matching query: String) -> Project? {
        guard includes(core) else { return nil }
        let systems: [PVSystem] = core.supportedSystems.filter { !(isAppStore && $0.appStoreDisabled) }
        guard !isAppStore || !systems.isEmpty else { return nil }
        guard query.isEmpty || core.projectName.localizedStandardContains(query) ||
            systems.contains(where: { $0.name.localizedStandardContains(query) }) else { return nil }
        return Project(core: core, systems: systems)
    }
}

struct CoreProjectsView: View {
    @ObservedResults(PVCore.self, sortDescriptor: RealmSwift.SortDescriptor(keyPath: "projectName")) private var cores
    @Default(.unsupportedCores) private var unsupportedCores
    @State private var searchText = ""

    var body: some View {
        let visibility = EmulatorCatalogVisibility(isAppStore: AppState.shared.isAppStore, unsupportedCores: unsupportedCores)
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let results: [EmulatorCatalogVisibility.Project] = cores.compactMap { visibility.project(for: $0, matching: query) }
        EmulatorCatalog(title: "Emulator Cores", prompt: "Search cores or systems", searchText: $searchText, resultCount: results.count) {
            ForEach(results, id: \.core.identifier) { project in
                CoreSection(core: project.core, systems: project.systems)
            }
        }
    }
}
