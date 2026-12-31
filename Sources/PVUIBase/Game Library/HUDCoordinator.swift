//
//  HUDCoordinator.swift
//  PVUI
//
//  Created by Joseph Mattiello on 11/1/24.
//

import Foundation
import PVLogging

public enum HudState: Sendable {
    case hidden
    case title(String, subtitle: String? =  nil)
    case titleAndProgress(title: String, subtitle: String? =  nil, progress: Float)
}

/// Coordinates HUD state updates
public actor HUDCoordinator {
    @Published
    public var hudState: HudState = .hidden
    private var isHidingHUD = false
    private var hideTask: Task<Void, Never>?

    /// Updates the HUD state and manages visibility
    public func updateHUD(_ newState: HudState, autoHide: Bool = false) async {
        DLOG("Updating HUD state to: \(newState)")

        if isHidingHUD {
            DLOG("HUD is currently hiding, skipping update")
            return
        }

        show(newState, hideAfter: autoHide ? .seconds(1) : nil)
        isHidingHUD = autoHide
    }

    /// A new operation may supersede extraction feedback while the import
    /// success message retains its existing minimum display time.
    func showExtraction(_ state: HudState, hideAfter delay: Duration?) {
        guard !isHidingHUD else { return }
        show(state, hideAfter: delay)
    }

    private func show(_ state: HudState, hideAfter delay: Duration?) {
        hideTask?.cancel()
        hideTask = nil
        hudState = state
        guard let delay else { return }
        hideTask = Task { [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            await self?.hideIfCurrent()
        }
    }

    private func hideIfCurrent() {
        // Check after re-entering the actor, in case a newer update won the race.
        guard !Task.isCancelled else { return }
        hudState = .hidden
        isHidingHUD = false
        hideTask = nil
    }

    /// Gets the current HUD state
    func getCurrentState() -> HudState {
        hudState
    }
}
