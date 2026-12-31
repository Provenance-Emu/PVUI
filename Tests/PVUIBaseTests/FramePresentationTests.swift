import Foundation
import Testing
@testable import PVUIBase

@Suite("Frame presentation")
struct FramePresentationTests {
    @Test("Timing alone does not consume the first-frame notification")
    func timingOnly() {
        var state = FramePresentationState()
        state.trackInterval(at: 1)
        #expect(state.averageInterval == nil)
        let first = state.markPresented(at: 1.25)
        let second = state.markPresented(at: 1.75)
        #expect(first)
        #expect(!second)
        #expect(state.averageInterval == 0.375)
    }

    @Test("Only the most recent sixty intervals contribute to FPS")
    func slidingWindow() {
        var state = FramePresentationState()
        state.trackInterval(at: 1)
        for time in 10...70 {
            state.trackInterval(at: TimeInterval(time))
        }
        #expect(state.averageInterval == 1)
    }

    @MainActor
    @Test("Reset rearms the watchdog and the once-per-session notification")
    func reset() async {
        let controller = PVGPUViewController()
        await confirmation("First frames", expectedCount: 2) { presented in
            let token = NotificationCenter.default.addObserver(forName: .pvFirstFramePresented, object: controller, queue: nil) { _ in
                #expect(Thread.isMainThread)
                presented()
            }
            defer { NotificationCenter.default.removeObserver(token) }

            for _ in 0..<2 {
                controller.resetFirstFrameTracking()
                #expect(!controller.hasPresentedFirstFrame)
                controller.markFramePresented()
                controller.markFramePresented()
                #expect(controller.hasPresentedFirstFrame)
                // Drain the notifications enqueued by this session before resetting.
                await withCheckedContinuation { continuation in
                    DispatchQueue.main.async { continuation.resume() }
                }
            }
        }
    }
}
