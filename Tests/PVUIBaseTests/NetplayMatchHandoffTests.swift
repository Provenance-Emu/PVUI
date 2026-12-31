#if canImport(GameKit) && !os(watchOS)
import GameKit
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
}
#endif
