#if os(iOS) && !targetEnvironment(macCatalyst) && canImport(PVJIT)
import Foundation
import Combine
import XCTest
@testable import PVUIBase

final class JITIndicatorTests: XCTestCase {
    @MainActor
    func testAcquisitionUpdatesBeforeNotificationDeliveryReturns() {
        let center = NotificationCenter()
        let registry = PVIndicatorRegistry(notificationCenter: center)
        registry.remove(.jitStatus)
        center.post(name: Notification.Name("org.provenance-emu.provenance.jit-acquired"), object: nil)
        XCTAssertEqual(registry.state(for: .jitStatus), PVJITIndicatorState.active.indicatorState)
    }

    @MainActor
    func testBackgroundFailureRechecksJITOnMain() async {
        let center = NotificationCenter()
        let registry = PVIndicatorRegistry(notificationCenter: center)
        let alreadyActive = registry.state(for: .jitStatus) == PVJITIndicatorState.active.indicatorState
        registry.remove(.jitStatus)
        let updated = expectation(description: "JIT state published on main")
        let subscription = registry.$indicators.compactMap { $0[.jitStatus] }.first().sink { _ in
            XCTAssertTrue(Thread.isMainThread)
            updated.fulfill()
        }
        defer { subscription.cancel() }
        let poster = Task.detached {
            center.post(name: Notification.Name("org.provenance-emu.provenance.jit-altjit-failure"), object: nil)
        }
        defer { poster.cancel() }
        await fulfillment(of: [updated], timeout: 3)
        let unavailable: PVJITIndicatorState = JITContextualPromptManager.showsJITUI ? .failed : .notApplicable
        let expected: PVJITIndicatorState = alreadyActive ? .active : unavailable
        XCTAssertEqual(registry.state(for: .jitStatus), expected.indicatorState)
    }
}
#endif
