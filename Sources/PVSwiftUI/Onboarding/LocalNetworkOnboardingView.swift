// Shared setup and release notes, presented once the library has finished booting.

import PVOnboarding
import PVOnboardingCore
import SwiftUI
import PVLogging
import PVSettings
import PVPrimitives

#if canImport(PVUIBase)
import PVUIBase
#endif

// MARK: - Defaults wrapper

@MainActor
public enum LocalNetworkOnboarding {

    /// Whether the alert should be presented for the active platform/session.
    public static var shouldPresent: Bool {
        #if os(iOS) || targetEnvironment(macCatalyst)
        guard !LaunchArgument.screenshotMode.isEnabled else { return false }
        return !Defaults[.localNetworkOnboardingShown]
        #else
        return false
        #endif
    }

    /// Persist the "user has been informed" flag.
    public static func markShown() {
        Defaults[.localNetworkOnboardingShown] = true
    }
}

// MARK: - View modifier

public extension View {
    /// Attach to the root view. Presents the setup page once
    /// per install (iOS / Catalyst only) when `bootCompleted` flips true.
    func localNetworkOnboarding(bootCompleted: Bool) -> some View {
        modifier(LocalNetworkOnboardingModifier(bootCompleted: bootCompleted))
    }
}

private struct LocalNetworkOnboardingModifier: ViewModifier {
    let bootCompleted: Bool
    @State private var session: FlowCoordinator?

    func body(content: Content) -> some View {
        #if os(iOS) || os(tvOS) || targetEnvironment(macCatalyst)
        content
            .task(id: bootCompleted) {
                guard bootCompleted, session == nil, FlowEngine.shouldPresentAutomatically(),
                      !LaunchArgument.screenshotMode.isEnabled else { return }
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                #if os(tvOS)
                let firstRun = !Defaults[.localNetworkOnboardingShown]
                #else
                let firstRun = LocalNetworkOnboarding.shouldPresent
                #endif
                let engine = FlowEngine.setup(
                    steps: [FlowStep(id: "localNetwork", kind: .onboarding)] + WhatsNewLoader.releaseSteps,
                    prefix: "Provenance.setup", legacyKey: "localNetworkOnboardingShown", hasPriorData: !firstRun)
                if engine.isPresenting { session = FlowCoordinator(engine) }
            }
            .fullScreenCover(isPresented: Binding(
                get: { session != nil },
                set: { if !$0 { session = nil } }
            )) {
                if let session {
                    FlowHost(session, onFinish: {
                        LocalNetworkOnboarding.markShown()
                        self.session = nil
                    }) { step, flow in
                        if step.id == "localNetwork" {
                            FlowPage(flow, symbol: "wifi", title: "Local Network Access",
                                     detail: "Allow local network access to transfer games, BIOS files and saves from another device on the same Wi-Fi using Web Uploader or WebDAV.",
                                     primary: "Got It") {
                                Label("You can still play games without local network access.", systemImage: "gamecontroller")
                                #if os(iOS)
                                Label("Change access in Settings → Provenance → Local Network.", systemImage: "gear")
                                #endif
                            }
                        } else {
                            WhatsNewLoader.releasePage(step, flow: flow)
                        }
                    }
                }
            }
        #else
        content
        #endif
    }
}
