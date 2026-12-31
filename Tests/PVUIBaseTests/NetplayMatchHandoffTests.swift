#if canImport(GameKit) && !os(watchOS)
import GameKit
import PVNetplay
import Testing
@testable import PVUIBase

@MainActor
struct NetplayMatchHandoffTests {
    @Test
    func failureBeforeSheetDismissalCannotRestartAddressExchange() {
        let coordinator = NetplayGKMatchCoordinator(gameName: "Game", coreIdentifier: "Core", localGameHash: "")
        let match = GKMatch()
        match.delegate = coordinator
        coordinator.failMatch(match, message: "Disconnected")
        coordinator.handleMatch(match)

        #expect(match.delegate == nil)
        #expect(coordinator.connectionError == "Disconnected")
        #expect(!coordinator.isExchangingAddresses)
    }

    @Test
    func disconnectDuringStartStopsOnlyTheSessionThatWasCreated() async throws {
        let coordinator = NetplayGKMatchCoordinator(gameName: "Game", coreIdentifier: "Core", localGameHash: "")
        let match = GKMatch()
        match.delegate = coordinator
        var connected = false
        var disconnected = false
        coordinator.onConnected = { connected = true }
        try await coordinator.startSession(for: match, start: {
            coordinator.failMatch(match, message: "Lost player")
            #expect(coordinator.isExchangingAddresses)
        }, disconnect: { disconnected = true })

        #expect(disconnected)
        #expect(!connected)
        #expect(!coordinator.isExchangingAddresses)
        #expect(coordinator.connectionError == "Lost player")
    }

    @Test
    func rejectedStartLeavesAnExistingSessionAlone() async {
        struct Rejected: Error {}
        let coordinator = NetplayGKMatchCoordinator(gameName: "Game", coreIdentifier: "Core", localGameHash: "")
        let match = GKMatch()
        match.delegate = coordinator
        var disconnected = false
        do {
            try await coordinator.startSession(for: match, start: { throw Rejected() }, disconnect: { disconnected = true })
            Issue.record("Expected the bridge to reject the request")
        } catch {
            #expect(error is Rejected)
        }
        #expect(!disconnected)
    }

    @Test
    func secondPacketCanSupplyFallbackWhileAJoinIsPending() async {
        struct Unreachable: Error {}
        let coordinator = NetplayGKMatchCoordinator(gameName: "Game", coreIdentifier: "Core", localGameHash: "")
        let match = GKMatch()
        match.delegate = coordinator
        var attempts: [String] = []
        var connected = false
        coordinator.onConnected = { connected = true }
        let first = NetplayJoinInfo(port: 55435, addresses: ["192.0.2.1"])
        let next = NetplayJoinInfo(port: 55435, addresses: ["192.0.2.2"])
        await coordinator.receiveJoinInfo(first, from: "Host", in: match) { room, _ in
            attempts.append(room.hostAddress)
            if attempts.count == 1 {
                await coordinator.receiveJoinInfo(next, from: "Host", in: match) { _, _ in
                    Issue.record("Only the original join loop should start the bridge")
                }
                throw Unreachable()
            }
        }
        #expect(connected)
        #expect(attempts == ["192.0.2.1", "192.0.2.2"])
    }

    @Test
    func duplicateMatchCannotReplaceTheBridgeOwnerWhileStarting() async throws {
        let coordinator = NetplayGKMatchCoordinator(gameName: "Game", coreIdentifier: "Core", localGameHash: "")
        let first = GKMatch()
        let second = GKMatch()
        first.delegate = coordinator
        second.delegate = coordinator
        var connected = false
        coordinator.onConnected = { connected = true }
        try await coordinator.startSession(for: first, start: {
            coordinator.handleMatch(second)
            #expect(second.delegate == nil)
            #expect(first.delegate === coordinator)
        }, disconnect: { Issue.record("The original match still owns the bridge") })
        #expect(connected)
        #expect(!coordinator.isExchangingAddresses)
    }
}
#endif
