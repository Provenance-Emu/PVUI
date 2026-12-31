#if os(iOS) && !targetEnvironment(macCatalyst) && canImport(PVJIT)
import Foundation
import Testing
@testable import PVUIBase

@Suite("JIT indicator notifications")
@MainActor
struct JITIndicatorTests {
    @Test("Acquisition is reflected before notification delivery returns")
    func acquired() {
        let center = NotificationCenter()
        let registry = PVIndicatorRegistry(notificationCenter: center)
        registry.remove(.jitStatus)
        center.post(name: Notification.Name("org.provenance-emu.provenance.jit-acquired"), object: nil)
        #expect(registry.state(for: .jitStatus) == PVJITIndicatorState.active.indicatorState)
    }

    @Test("Failure from a background poster rechecks the current JIT state on main")
    func failed() async {
        let center = NotificationCenter()
        let registry = PVIndicatorRegistry(notificationCenter: center)
        let alreadyActive = registry.state(for: .jitStatus) == PVJITIndicatorState.active.indicatorState
        registry.remove(.jitStatus)
        await Task.detached {
            center.post(name: Notification.Name("org.provenance-emu.provenance.jit-altjit-failure"), object: nil)
        }.value
        let unavailable: PVJITIndicatorState = JITContextualPromptManager.showsJITUI ? .failed : .notApplicable
        let expected: PVJITIndicatorState = alreadyActive ? .active : unavailable
        #expect(registry.state(for: .jitStatus) == expected.indicatorState)
    }
}
#endif
