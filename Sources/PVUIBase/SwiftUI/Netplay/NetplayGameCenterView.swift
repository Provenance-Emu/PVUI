//
//  NetplayGameCenterView.swift
//  PVUI
//
//  Created by Joseph Mattiello on 3/27/26.
//  Copyright © 2026 Provenance Emu. All rights reserved.
//
//  Provides Game Center matchmaking for netplay. Game Center pairs the
//  players but never reveals their IP addresses, so once a GKMatch forms the
//  host sends its own addresses and port over the match (`NetplayJoinInfo`)
//  and the other player connects to them directly. That works on the same
//  network, or across the internet when the host's port is reachable.
//

#if !os(watchOS) && canImport(GameKit)
import SwiftUI
import GameKit
import PVNetplay
import PVLogging

// MARK: - GameKit Authenticator

/// Manages Game Center local player authentication state.
@MainActor
public final class PVGameKitManager: NSObject, ObservableObject {
    public static let shared = PVGameKitManager()

    @Published public private(set) var isAuthenticated = false
    @Published public private(set) var localPlayer: GKLocalPlayer?
    @Published public private(set) var authError: String?

    public override init() {
        super.init()
    }

    /// Authenticate the local player with Game Center.
    /// Safe to call multiple times — Game Center caches the result.
    public func authenticate() {
        let player = GKLocalPlayer.local
        player.authenticateHandler = { [weak self] viewController, error in
            guard let self else { return }
            if let error {
                self.authError = error.localizedDescription
                self.isAuthenticated = false
                ELOG("[GameKit] Auth error: \(error.localizedDescription)")
                return
            }
            if player.isAuthenticated {
                self.localPlayer = player
                self.isAuthenticated = true
                self.authError = nil
                ILOG("[GameKit] Authenticated as \(player.displayName)")
            } else if let vc = viewController {
                self.presentAuthController(vc)
            }
        }
    }

#if canImport(UIKit)
    private func presentAuthController(_ viewController: UIViewController) {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
              let rootVC = scene.keyWindow?.rootViewController else { return }
        rootVC.topmostPresentedViewController.present(viewController, animated: true)
    }
#else
    private func presentAuthController(_ viewController: NSViewController) {}
#endif
}

#if canImport(UIKit)
private extension UIViewController {
    var topmostPresentedViewController: UIViewController {
        presentedViewController?.topmostPresentedViewController ?? self
    }
}
#endif

// MARK: - Match Coordinator

/// Class-based coordinator that owns the GKMatch lifecycle and drives netplay connection.
/// Used as a `@StateObject` so its `@Published` properties can drive SwiftUI updates.
@MainActor
final class NetplayGKMatchCoordinator: NSObject, ObservableObject {

    @Published var isExchangingAddresses = false
    @Published var connectionError: String?

    var onConnected: (() -> Void)?

    private let gameName: String
    private let coreIdentifier: String
    private let localGameHash: String
    private var activeMatch: GKMatch?
    private var startingSession = false
    private var isHost = false
    private var joining = false
    private var pendingRooms: [NetplayRoom] = []

    init(gameName: String, coreIdentifier: String, localGameHash: String) {
        self.gameName = gameName
        self.coreIdentifier = coreIdentifier
        self.localGameHash = localGameHash
    }

    func failMatch(_ match: GKMatch, message: String) {
        guard match.delegate === self else { return }
        match.delegate = nil
        if activeMatch === match { activeMatch = nil }
        connectionError = message
        // A bridge already starting must finish and disconnect before another attempt.
        isExchangingAddresses = startingSession
    }

    func handleMatch(_ match: GKMatch) {
        // An early failure can detach the delegate before the sheet finishes dismissing.
        guard match.delegate === self, activeMatch !== match else { return }
        // The shared bridge accepts one session. A duplicate matchmaker callback
        // cannot replace the owner while its start or cleanup is suspended.
        guard !startingSession, !joining else {
            match.delegate = nil
            match.disconnect()
            return
        }
        activeMatch?.delegate = nil
        activeMatch = match
        isExchangingAddresses = true

        // The player with the lexicographically lower gamePlayerID becomes the host.
        let localID = GKLocalPlayer.local.gamePlayerID
        let remoteIDs = match.players.map(\.gamePlayerID)
        let allIDs = ([localID] + remoteIDs).sorted()
        isHost = allIDs.first == localID

        ILOG("[GameKit] Match established. isHost=\(isHost), players=\(allIDs)")

        if isHost {
            Task { await startAsHost(match: match) }
        }
        // Clients wait for delegate to fire with the host's port data.
    }

    /// Only a successful start belongs to this attempt. A rejected start can mean
    /// that a different player session already owns the shared manager.
    func startSession(
        for match: GKMatch,
        start: @MainActor () async throws -> Void,
        finish: @MainActor () throws -> Void = {},
        disconnect: @MainActor () async -> Void = { await ObservableNetplayManager.shared.disconnect() }
    ) async throws {
        guard match.delegate === self else { throw CancellationError() }
        guard !startingSession else { throw NetplayError.alreadyActive }
        startingSession = true
        defer {
            startingSession = false
            if match.delegate !== self { isExchangingAddresses = false }
        }
        try await start()
        guard match.delegate === self else {
            await disconnect()
            return
        }
        do {
            try finish()
        } catch {
            await disconnect()
            throw error
        }
        match.delegate = nil
        activeMatch = nil
        isExchangingAddresses = false
        onConnected?()
    }

    // MARK: - Host path

    private func startAsHost(match: GKMatch) async {
        do {
            guard activeMatch === match else { return }
            var settings = NetplaySettings.fromStoredDefaults(roomName: gameName)
            // The other player connects to our addresses directly.
            settings.relayServer = nil
            // "Any free port" can't be shared before hosting starts.
            if settings.port == 0 {
                settings.port = NetplayJoinRequest.defaultPort
            }
            try await startSession(for: match, start: {
                try await ObservableNetplayManager.shared.host(settings: settings)
            }, finish: {
                let addresses = NetplayLocalAddresses.current()
                guard !addresses.isEmpty else {
                    throw NetplayError.connectionFailed("This device has no network address to share.")
                }
                let info = NetplayJoinInfo(port: settings.port, addresses: addresses)
                try match.sendData(toAllPlayers: info.encoded(), with: .reliable)
                ILOG("[GameKit] Sent join info: \(addresses.joined(separator: ", ")) port \(settings.port)")
            })
        } catch {
            failMatch(match, message: error.localizedDescription)
            ELOG("[GameKit] Host start error: \(error)")
        }
    }

    // MARK: - Client path (called from GKMatchDelegate on main thread)

    func receiveJoinInfo(
        _ info: NetplayJoinInfo,
        from hostName: String,
        in match: GKMatch,
        join: @MainActor (NetplayRoom, NetplaySettings) async throws -> Void = { room, settings in
            try await ObservableNetplayManager.shared.join(room: room, settings: settings)
        }
    ) async {
        guard match.delegate === self, !isHost else { return }
        ILOG("[GameKit] Host \(hostName) is at \(info.addresses.joined(separator: ", ")) port \(info.port)")
        // The bridge can suspend while another packet offers fallback addresses.
        for address in info.addresses {
            guard !pendingRooms.contains(where: { $0.hostAddress == address && $0.port == info.port }) else { continue }
            pendingRooms.append(NetplayRoom(
                hostName: hostName,
                gameName: gameName,
                gameHash: localGameHash,
                coreIdentifier: coreIdentifier,
                maxPlayers: 2,
                currentPlayers: 1,
                isLAN: false,
                hostAddress: address,
                port: info.port,
                discoverySource: .manual
            ))
        }
        guard !joining else { return }
        joining = true
        defer {
            joining = false
            pendingRooms.removeAll()
        }

        var settings = NetplaySettings.fromStoredDefaults()
        settings.relayServer = nil
        var lastError: Error = NetplayError.connectionFailed("The host shared no addresses.")
        while let room = pendingRooms.first {
            guard match.delegate === self else { return }
            do {
                try await startSession(for: match, start: { try await join(room, settings) })
                return
            } catch {
                WLOG("[GameKit] Couldn't join \(room.hostAddress):\(room.port): \(error.localizedDescription)")
                lastError = error
                pendingRooms.removeFirst()
            }
        }
        failMatch(match, message: lastError.localizedDescription)
    }
}

// MARK: - GKMatchDelegate

extension NetplayGKMatchCoordinator: GKMatchDelegate {
    nonisolated func match(_ match: GKMatch, didReceive data: Data, fromRemotePlayer player: GKPlayer) {
        guard let info = NetplayJoinInfo.decode(data) else {
            WLOG("[GameKit] Unreadable join info (\(data.count) bytes) from \(player.displayName)")
            Task { @MainActor in
                self.failMatch(match, message: "\(player.displayName) is running a different version of Provenance. Update both devices and try again.")
            }
            return
        }
        Task { @MainActor in
            guard match.delegate === self else { return }
            self.handleMatch(match)
            await self.receiveJoinInfo(info, from: player.displayName, in: match)
        }
    }

    nonisolated func match(_ match: GKMatch, player: GKPlayer, didChange state: GKPlayerConnectionState) {
        switch state {
        case .disconnected:
            WLOG("[GameKit] Player '\(player.displayName)' disconnected from match")
            Task { @MainActor in
                self.failMatch(match, message: "\(player.displayName) disconnected")
            }
        case .connected:
            ILOG("[GameKit] Player '\(player.displayName)' connected to match")
        case .unknown:
            WLOG("[GameKit] Player '\(player.displayName)' connection state unknown")
        @unknown default:
            break
        }
    }

    nonisolated func match(_ match: GKMatch, didFailWithError error: Error?) {
        let message = error?.localizedDescription ?? "Unknown match error"
        ELOG("[GameKit] Match failed: \(message)")
        Task { @MainActor in
            self.failMatch(match, message: message)
        }
    }
}

// MARK: - GKMatchmakerViewController wrapper

#if !os(tvOS)
/// SwiftUI wrapper around `GKMatchmakerViewController`.
@MainActor
struct GKMatchmakerRepresentable: UIViewControllerRepresentable {

    let request: GKMatchRequest
    let matchDelegate: NetplayGKMatchCoordinator
    let onMatchFound: (GKMatch) -> Void
    let onCancelled: () -> Void
    let onError: (Error) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(matchDelegate: matchDelegate, onMatchFound: onMatchFound, onCancelled: onCancelled, onError: onError)
    }

    func makeUIViewController(context: Context) -> GKMatchmakerViewController {
        guard let vc = GKMatchmakerViewController(matchRequest: request) else {
            // GKMatchmakerViewController(matchRequest:) returns nil for invalid requests
            // (e.g. minPlayers < 2). Fire the cancel callback so the sheet is dismissed,
            // then return a valid placeholder — it will never be shown.
            // Deferred via Task to avoid mutating @State during a SwiftUI rendering pass.
            ELOG("[GameKit] GKMatchmakerViewController init returned nil — invalid GKMatchRequest")
            let cancel = onCancelled
            Task { @MainActor in cancel() }
            let fallbackRequest = GKMatchRequest()
            fallbackRequest.minPlayers = 2
            fallbackRequest.maxPlayers = 4
            // Force-unwrap is safe: hardcoded minPlayers=2/maxPlayers=4 always produce a
            // valid GKMatchmakerViewController. The returned controller is never displayed
            // because onCancelled() above already dismissed the presenting sheet.
            return GKMatchmakerViewController(matchRequest: fallbackRequest)!
        }
        vc.matchmakerDelegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: GKMatchmakerViewController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, GKMatchmakerViewControllerDelegate {
        nonisolated let matchDelegate: NetplayGKMatchCoordinator
        let onMatchFound: (GKMatch) -> Void
        let onCancelled: () -> Void
        let onError: (Error) -> Void

        init(matchDelegate: NetplayGKMatchCoordinator,
             onMatchFound: @escaping (GKMatch) -> Void,
             onCancelled: @escaping () -> Void,
             onError: @escaping (Error) -> Void) {
            self.matchDelegate = matchDelegate
            self.onMatchFound = onMatchFound
            self.onCancelled = onCancelled
            self.onError = onError
        }

        nonisolated func matchmakerViewControllerWasCancelled(_ viewController: GKMatchmakerViewController) {
            Task { @MainActor in
                viewController.dismiss(animated: true)
                onCancelled()
            }
        }

        nonisolated func matchmakerViewController(_ viewController: GKMatchmakerViewController, didFailWithError error: Error) {
            Task { @MainActor in
                viewController.dismiss(animated: true)
                onError(error)
                ELOG("[GameKit] Matchmaking error: \(error.localizedDescription)")
            }
        }

        nonisolated func matchmakerViewController(_ viewController: GKMatchmakerViewController, didFind match: GKMatch) {
            // The host can send its join data before a scheduled UI task gets a turn.
            match.delegate = matchDelegate
            Task { @MainActor in
                viewController.dismiss(animated: true)
                onMatchFound(match)
                ILOG("[GameKit] Match found with \(match.players.count) player(s)")
            }
        }
    }
}
#endif // !os(tvOS)

// MARK: - NetplayGameCenterView

/// A view that orchestrates Game Center matchmaking then hands off to netplay.
///
/// Flow:
/// 1. Authenticate with Game Center (auto-triggers on appear).
/// 2. User taps "Find Match via Game Center".
/// 3. GKMatchmakerViewController is presented (iOS/visionOS).
/// 4. On match, the host starts hosting and sends its addresses and port; the
///    other player connects to them directly.
@MainActor
public struct NetplayGameCenterView: View {

    let gameName: String
    let coreIdentifier: String
    let localGameHash: String

    @ObservedObject private var gkManager = PVGameKitManager.shared
    @StateObject private var coordinator: NetplayGKMatchCoordinator
    @Environment(\.dismiss) private var dismiss

    @State private var showMatchmaker = false

    public init(gameName: String, coreIdentifier: String, localGameHash: String = "") {
        self.gameName = gameName
        self.coreIdentifier = coreIdentifier
        self.localGameHash = localGameHash
        self._coordinator = StateObject(
            wrappedValue: NetplayGKMatchCoordinator(
                gameName: gameName,
                coreIdentifier: coreIdentifier,
                localGameHash: localGameHash
            )
        )
    }

    public var body: some View {
        NavigationStack {
            NetplayForm {
                authSection
                matchmakingSection
            }
            .netplayScreen()
            .netplayNavigationTitle("Game Center Match")
            #if !os(tvOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            // Touch-only form; on iOS a controller's B closes it (the screen under it stays still).
            .netplayControllerBack { dismiss() }
            .onAppear {
                coordinator.onConnected = { dismiss() }
                if !gkManager.isAuthenticated {
                    gkManager.authenticate()
                }
            }
            .pvAlert(item: $coordinator.connectionError) { message in
                PVAlert(title: "Connection Error", message: message, type: .error)
            }
        }
#if !os(tvOS)
        .netplayPresentation(isPresented: $showMatchmaker) {
            if gkManager.isAuthenticated {
                GKMatchmakerRepresentable(
                    request: makeMatchRequest(),
                    matchDelegate: coordinator,
                    onMatchFound: { match in
                        showMatchmaker = false
                        coordinator.handleMatch(match)
                    },
                    onCancelled: { showMatchmaker = false },
                    onError: { error in
                        showMatchmaker = false
                        coordinator.connectionError = error.localizedDescription
                    }
                )
                .ignoresSafeArea()
            }
        }
#endif
    }

    // MARK: - Sections

    private var authSection: some View {
        NetplayFormSection("Game Center") {
            HStack {
                Image(systemName: gkManager.isAuthenticated
                      ? "checkmark.circle.fill"
                      : "person.crop.circle.badge.questionmark")
                    .foregroundStyle(gkManager.isAuthenticated ? .green : .secondary)
                VStack(alignment: .leading, spacing: 2) {
                    if gkManager.isAuthenticated, let player = gkManager.localPlayer {
                        Text(player.displayName)
                            .font(.headline)
                        Text("Signed in to Game Center")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Not signed in")
                            .font(.headline)
                        if let error = gkManager.authError {
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.red)
                        } else {
                            Text("Sign in to use Game Center matchmaking")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                if !gkManager.isAuthenticated {
                    Button("Sign In") {
                        gkManager.authenticate()
                    }
                    .netplayButtonStyle()
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var matchmakingSection: some View {
        NetplayFormSection {
            VStack(alignment: .leading, spacing: 8) {
                Text("Find a partner via Game Center to play \"\(gameName)\" together.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                #if !os(tvOS)
                Button {
                    showMatchmaker = true
                } label: {
                    Label("Find Match via Game Center", systemImage: "person.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .netplayButtonStyle(prominent: true)
                .disabled(!gkManager.isAuthenticated || coordinator.isExchangingAddresses)
                #else
                Text("Game Center matchmaking requires the iOS or visionOS version of Provenance.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                #endif

                if coordinator.isExchangingAddresses {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Establishing connection…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Matchmaking")
        } footer: {
            Text("Game Center pairs two players, then Provenance connects them directly. This works on the same Wi-Fi, or over the internet if the host's netplay port is reachable.")
        }
    }

    // MARK: - Helpers

    private func makeMatchRequest() -> GKMatchRequest {
        let request = GKMatchRequest()
        request.minPlayers = 2
        request.maxPlayers = 2
        request.inviteMessage = "Join me for \(gameName) on Provenance!"
        return request
    }
}

// MARK: - Preview

#if DEBUG
#Preview {
    NetplayGameCenterView(gameName: "Super Mario World", coreIdentifier: "com.provenance.snes9x")
}
#endif

#endif // canImport(GameKit)
