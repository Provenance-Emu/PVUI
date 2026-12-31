//
//  RemoteLibraryView.swift
//  PVSwiftUI
//
//  A content server's games on iPhone, iPad and Mac, laid out like the local library:
//  a page of covers per system, the same system selector, in the same system order.
//  tvOS shows a server through `TVMediaRemoteLibraryView` from the sidebar instead.
//

#if os(iOS)
import Defaults
import PVLibrary
import PVLibrarySharing
import PVRemoteLibraryUI
import PVSettings
import RealmSwift
import PVRealm
import PVSystems
import PVThemes
import PVUIBase
import SwiftUI

private struct LibraryFileCheck: Equatable {
    let paths: [LibraryCopyID: [String]]
    let transfer: String?
    let phase: ScenePhase
}

@available(iOS 17.0, *)
struct RemoteLibraryView: View {
    let model: NearbyPeerLibraryModel
    /// The local library's system order, so both libraries list systems the same way.
    var sortAscending = true
    var includesLocal = false

    @Environment(\.librarySourceMenu) private var sourceMenu
    @StateObject private var localGames = CombinedLibraryGames()

    private func localID(_ game: PVGame) -> LibraryCopyID? {
        LibraryCopyID(system: game.systemIdentifier, hash: game.md5Hash)
    }

    private func remoteID(_ item: RemoteLibraryItem) -> LibraryCopyID? {
        LibraryCopyID(system: item.systemIdentifier?.rawValue, hash: item.md5, importedID: model.importedGameIDs[item.id])
    }

    @State private var missingFiles: Set<LibraryCopyID> = []
    @Environment(\.scenePhase) private var scenePhase

    /// Pass just relative paths to the worker. Realm objects stay on the UI thread.
    private func checkFiles(_ request: LibraryFileCheck) async {
        guard request.phase == .active else { return }
        guard !request.paths.isEmpty else {
            missingFiles = []
            return
        }
        let missing = await withTaskGroup(of: Set<LibraryCopyID>.self) { group in
            group.addTask(priority: .utility) { [paths = request.paths] in
                var result = Set<LibraryCopyID>()
                let resolver = FileLocationResolver.shared
                for (id, files) in paths {
                    if Task.isCancelled { break }
                    let incomplete = CombinedLibraryCopies.isIncomplete(files) { path in
                        FileManager.default.fileExists(atPath: resolver.bestURL(for: path).path)
                    }
                    if incomplete { result.insert(id) }
                }
                return result
            }
            return await group.next() ?? []
        }
        if !Task.isCancelled { missingFiles = missing }
    }

    @Environment(\.libraryBottomSafeAreaInset) private var bottomSafeAreaInset
    @ObservedObject private var themeManager = ThemeManager.shared
    @State private var showingConnection = false
    @State private var offlineSearch: String?

    // Server searches restart the catalogue request. Keep typing local while
    // the existing connection or pairing attempt is in progress.
    private var searchText: Binding<String> {
        Binding {
            offlineSearch ?? model.searchText
        } set: { query in
            if model.phase == .loaded {
                offlineSearch = nil
                model.searchText = query
            } else {
                offlineSearch = query
            }
        }
    }

    @State private var selectedTab = Self.allTab
    private var selectorMetrics = SystemSelectorMetrics()
    @State private var tabs: [RemoteSystemTab] = []
    @State private var downloadSelection: RemoteLibraryItem?

    static let allTab = "all"

    private var isServer: Bool { model.peer.app == .contentServer }

    var body: some View {
        Group {
            if includesLocal || model.phase == .loaded {
                library
            } else {
                // Keep the Nearby screen's existing sign-in, pairing and recovery flow.
                NearbyPeerLibraryView(model: model, managesLifetime: false)
                    .safeAreaInset(edge: .bottom) {
                        sourceMenu?.padding(.bottom, LibraryLayout.systemSelectorBottomGap + bottomSafeAreaInset)
                    }
            }
        }
        .onAppear { model.appear() }
        .onChange(of: includesLocal ? searchText.wrappedValue : nil, initial: true) { _, search in
            localGames.observe(search: search)
        }
        .onChange(of: includesLocal) { _, combined in
            if !combined { offlineSearch = nil }
        }
        .onDisappear {
            localGames.observe(search: nil)
            model.cancel()
        }
        .sheet(isPresented: $showingConnection) {
            NavigationStack {
                NearbyPeerLibraryView(model: model, managesLifetime: false)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showingConnection = false }
                        }
                    }
            }
        }
        .onChange(of: model.phase) { _, phase in
            guard phase == .loaded else { return }
            showingConnection = false
            if let query = offlineSearch {
                offlineSearch = nil
                model.searchText = query
            }
        }
        .alert(
            downloadSelection?.title ?? "Play Game",
            isPresented: Binding(get: { downloadSelection != nil }, set: { if !$0 { downloadSelection = nil } }),
            presenting: downloadSelection
        ) { item in
            Button("Play Temporarily") { model.copy(item, temporarily: true) }
            Button("Download and Run") { model.copy(item, playAfterImport: true) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Play with a temporary copy or keep the game in your library.")
        }
    }

    // MARK: - Library

    private var library: some View {
        let visible = includesLocal ? localGames.snapshot : CombinedLibraryGames.Snapshot()
        let remote = model.phase == .loaded ? model.allItems : []
        let remoteIDs: Set<LibraryCopyID> = visible.paths.isEmpty ? [] : Set(remote.compactMap { remoteID($0) })
        let copies = CombinedLibraryCopies(visible: visible.paths, remote: remoteIDs, missing: missingFiles)
        let fileCheck = LibraryFileCheck(paths: copies.matches, transfer: model.activeServerGame?.id, phase: scenePhase)
        let local = copies.missing.isEmpty ? visible.games : visible.games.filter { copies.showsLocal(localID($0)) }
        let localBySystem = copies.missing.isEmpty ? visible.bySystem : Dictionary(grouping: local, by: \.systemIdentifier)
        let all = copies.matches.isEmpty ? remote : remote.filter { copies.showsRemote(remoteID($0)) }
        let bySystem = Dictionary(grouping: all) { $0.systemIdentifier?.rawValue ?? "" }
        let systems = Set(localBySystem.keys).union(bySystem.keys).sorted().compactMap { SystemIdentifier(rawValue: $0) }
        let clearance = selectorMetrics.clearance + bottomSafeAreaInset
        return VStack(spacing: 0) {
            header(gameCount: all.count + local.count)
            TabView(selection: $selectedTab) {
                RemoteLibraryPage(
                    model: model, localGames: local, items: all, emptyText: emptyText, footer: unsupportedText,
                    bottomClearance: clearance, status: status(for:), perform: perform(on:)
                )
                .tag(Self.allTab)
                ForEach(tabs) { tab in
                    RemoteLibraryPage(
                        model: model, localGames: localBySystem[tab.id] ?? [], items: bySystem[tab.id] ?? [],
                        emptyText: emptyText, footer: nil,
                        bottomClearance: clearance, status: status(for:), perform: perform(on:)
                    )
                    .tag(tab.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .overlay(alignment: .bottom) {
            FloatingSystemSelector(items: selectorItems, selection: $selectedTab)
                .padding(.bottom, LibraryLayout.systemSelectorBottomGap + bottomSafeAreaInset)
        }
        .safeAreaInset(edge: .top, spacing: 0) { transferBanner }
        .onChange(of: systems, initial: true) { _, value in updateTabs(value) }
        .onChange(of: sortAscending) { _, _ in updateTabs(systems) }
        .task(id: fileCheck) { await checkFiles(fileCheck) }
    }

    private func header(gameCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label(model.title, systemImage: NearbyPeerSymbol.symbol(for: model.peer.app))
                    .font(.headline)
                    .lineLimit(1)
                Text(LibraryLayout.gameCountText(gameCount))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                if model.isLoadingRest {
                    // The whole library is read up front; this shows while the rest of it arrives.
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Loading the rest of the library")
                }
                Spacer(minLength: 0)
                if model.phase == .loaded && model.serverLibraries.count > 1 {
                    libraryMenu
                }
            }
            if model.phase != .loaded {
                Button { showingConnection = true } label: {
                    connectionStatus
                        .font(.subheadline)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityHint("Open server connection details")
            }
            if isServer {
                TextField(
                    "Search games",
                    text: searchText
                )
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .frame(maxWidth: 360)
            }
            if let message = model.pageError {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
        .foregroundStyle(Color(themeManager.currentPalette.gameLibraryText))
        .padding(.horizontal, LibraryGrid.spacing * 1.6)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var connectionStatus: some View {
        switch model.phase {
        case .idle, .loading:
            HStack {
                ProgressView().controlSize(.small)
                Text("Connecting to server…")
            }
        case .failed:
            Label("Server connection details", systemImage: "exclamationmark.triangle")
        case .needsPairing, .enteringCode, .confirmingCode:
            Label("Pair with server", systemImage: "key")
        case .loaded:
            EmptyView()
        }
    }

    private var libraryMenu: some View {
        Menu {
            Picker("Library", selection: Binding(get: { model.selectedLibraryID }, set: { model.selectLibrary($0) })) {
                Text("All libraries").tag("")
                ForEach(model.serverLibraries) { library in
                    Text(library.name).tag(library.id)
                }
            }
        } label: {
            Label(libraryName, systemImage: "books.vertical")
                .lineLimit(1)
        }
        .disabled(model.activeServerGame != nil)
    }

    private var libraryName: String {
        let id = model.selectedLibraryID
        return id.isEmpty ? "All libraries" : (model.serverLibraries.first { $0.id == id }?.name ?? id)
    }

    @ViewBuilder
    private var transferBanner: some View {
        if let current = model.activeServerGame {
            TransferBanner(
                title: current.title, state: model.copies[current.id]?.transferState ?? .queued,
                onCancel: { model.cancelCopy(current) }
            )
            .tint(Color.retroPink)
            .padding(.horizontal, LibraryGrid.spacing)
        }
    }

    private var emptyText: String {
        if includesLocal && model.phase != .loaded {
            return searchText.wrappedValue.isEmpty ? "No local games." : "No local games match your search."
        }
        if model.isLoadingRest { return "Loading games…" }
        return model.searchText.isEmpty
            ? "\(model.title) isn't sharing any games Provenance can play."
            : "No games match your search."
    }

    private var unsupportedText: String? {
        guard model.phase == .loaded else { return nil }
        let count = model.unsupportedCount
        guard count > 0 else { return nil }
        return "\(count) more game\(count == 1 ? " isn't" : "s aren't") supported by Provenance."
    }

    // MARK: - Systems

    private var selectorItems: [FloatingSystemSelectorItem] {
        [FloatingSystemSelectorItem(id: Self.allTab, title: "All", icon: Image(systemName: "square.grid.2x2"))]
            + tabs.map { FloatingSystemSelectorItem(id: $0.id, title: $0.shortName, icon: $0.icon) }
    }

    /// One tab per system the server has games for, named and ordered as the local library does.
    private func updateTabs(_ systems: [SystemIdentifier]) {
        let named = systems.map(RemoteSystemTab.init(system:))
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        tabs = sortAscending ? named : named.reversed()
        if selectedTab != Self.allTab, !tabs.contains(where: { $0.id == selectedTab }) {
            selectedTab = Self.allTab
        }
    }

    // MARK: - Actions

    private func action(for item: RemoteLibraryItem) -> NearbyItemAction {
        let missing = model.isMissingFile(item) || (includesLocal && remoteID(item).map(missingFiles.contains) == true)
        return NearbyItemAction(
            copyState: model.copies[item.id],
            inLibrary: model.isInLibrary(item),
            missingFile: missing,
            canPlay: isServer && !missing && model.canPlay(item),
            isContentServer: isServer
        )
    }

    private func status(for item: RemoteLibraryItem) -> TVMediaRemoteGameStatus {
        // The game on screen for a server is the one being copied even before its first progress report.
        let copy = model.activeServerGame?.id == item.id ? (model.copies[item.id] ?? .preparing(.connecting)) : model.copies[item.id]
        return TVMediaRemoteGameStatus(action: action(for: item), transfer: copy?.transferState)
    }

    private func perform(on item: RemoteLibraryItem) {
        guard !isServer || model.activeServerGame == nil || model.activeServerGame?.id == item.id else { return }
        switch action(for: item) {
        case .stop: model.cancelCopy(item)
        case .play: model.play(item)
        case .downloadAndPlay: downloadSelection = item
        case .retry where isServer: downloadSelection = item
        case .copy, .getFile, .retry: model.copy(item)
        case .importing, .inLibrary: break
        }
    }
}

/// A system in the remote library's selector, with the local library's name, short name and icon.
private struct RemoteSystemTab: Identifiable {
    let id: String
    let name: String
    let shortName: String
    let icon: Image

    @MainActor private static var icons: [String: Image] = [:]

    @MainActor
    init(system: SystemIdentifier) {
        let local = system.system
        id = system.rawValue
        name = local?.name ?? system.fullName
        shortName = local?.shortName ?? system.fullName
        icon = Self.icon(named: local?.iconName ?? "")
    }

    @MainActor
    private static func icon(named name: String) -> Image {
        if let cached = icons[name] { return cached }
        let image = UIImage(named: name, in: PVUIBase.BundleLoader.myBundle, compatibleWith: nil)
            .map { Image(uiImage: $0).renderingMode(.template) } ?? Image(systemName: "gamecontroller")
        if !name.isEmpty { icons[name] = image }
        return image
    }
}

/// One page of the remote library: the library's own game cells in the library's grid.
@available(iOS 17.0, *)
private struct RemoteLibraryPage: View {
    let model: NearbyPeerLibraryModel
    let localGames: [PVGame]
    let items: [RemoteLibraryItem]
    let emptyText: String
    let footer: String?
    let bottomClearance: CGFloat
    let status: (RemoteLibraryItem) -> TVMediaRemoteGameStatus
    let perform: (RemoteLibraryItem) -> Void

    @Default(.libraryGridColumnAdjustment) private var columnAdjustment: Int
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @ObservedObject private var themeManager = ThemeManager.shared
    @State private var gridWidth: CGFloat = 0

    private var columns: [GridItem] {
        let count = LibraryGrid.columns(forWidth: gridWidth, adjustment: columnAdjustment, compactHeight: verticalSizeClass == .compact)
        return Array(repeating: GridItem(.flexible(), spacing: LibraryGrid.spacing, alignment: .top), count: count)
    }

    var body: some View {
        ScrollView {
            if items.isEmpty && localGames.isEmpty {
                Text(emptyText)
                    .font(.callout)
                    .foregroundStyle(Color(themeManager.currentPalette.gameLibraryText).opacity(0.7))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            }
            LazyVGrid(columns: columns, spacing: LibraryGrid.spacing) {
                ForEach(localGames, id: \.md5Hash) { game in
                    GameItemView(game: game, constrainHeight: false, sectionContext: .allGames) {
                        SceneCoordinator.shared.launchGame(game.freeze())
                    }
                    .onDrag { game.romDragProvider() }
                    .accessibilityHint("Play local game")
                }
                ForEach(items) { item in
                    let game = model.libraryGame(for: item)
                    let itemStatus = status(item)
                    // A content server copies one game at a time, so the others wait until it finishes.
                    let waiting = model.peer.app == .contentServer
                        && model.activeServerGame.map { $0.id != item.id } == true
                    GameItemView(game: game, constrainHeight: false, sectionContext: .allGames) { perform(item) }
                        .overlay(alignment: .topLeading) {
                            TVMediaRemoteGameBadge(status: itemStatus, iconOnly: true)
                                .padding(6)
                                .allowsHitTesting(false)
                        }
                        .contextMenu {
                            Button(itemStatus.action.title, systemImage: itemStatus.action.systemImage) { perform(item) }
                                .disabled(!itemStatus.action.isActionable || waiting)
                        }
                        .accessibilityHint(waiting ? "Available after the current copy finishes" : itemStatus.action.title)
                        // The cell reads its cover once; a new view picks up a cover that arrived later.
                        .id(game.id + "|" + game.customArtworkURL)
                        .task(id: NearbyPeerLibraryModel.artworkRequestKey(for: item)) { await model.loadArtwork(for: item) }
                }
            }
            .padding(.horizontal, LibraryGrid.spacing)
            if let footer {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(Color(themeManager.currentPalette.gameLibraryText).opacity(0.6))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)
            }
            Color.clear.frame(height: bottomClearance)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width.rounded() } action: { gridWidth = $0 }
        .libraryPinch(width: gridWidth)
        .refreshable { model.load(keepCatalogue: true) }
    }
}
#endif
