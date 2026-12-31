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
}
#endif
