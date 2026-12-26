#if !os(tvOS)
import Combine
import SwiftUI
import GameController
import PVUIBase

/// Remap the physical keyboard without replacing the assigned virtual gamepad.
public struct KeyboardMappingView: View {
    @State private var map = KeyboardControllerMap.current
    @State private var capture: KeyboardControllerAction?
    @State private var connected = GCKeyboard.coalesced?.keyboardInput != nil
    @State private var request = UUID()
    @Environment(\.scenePhase) private var phase

    public init() {}

    public var body: some View {
        List {
            Section {
                if !connected {
                    Text("Connect a hardware keyboard to remap controls.")
                } else if let capture {
                    Button("Cancel mapping for \(capture.displayName)") { cancel() }
                }
            } footer: {
                Text("Select a control, then press and release a key. A key moves from its previous control. Use the menu beside a control to add another key, clear it or restore its defaults.")
            }
            controls("D-pad", [.dpadUp, .dpadDown, .dpadLeft, .dpadRight])
            controls("Buttons", [.buttonA, .buttonB, .buttonX, .buttonY, .start, .select, .menu, .options])
            controls("Shoulders and triggers", [.l1, .r1, .l2, .r2])
            controls("Left stick", [.leftStickUp, .leftStickDown, .leftStickLeft, .leftStickRight, .l3])
            controls("Right stick", [.rightStickUp, .rightStickDown, .rightStickLeft, .rightStickRight, .r3])
            controls("ColecoVision and Intellivision keypad", KeyboardControllerAction.keypad)
            Button("Reset All to Defaults", role: .destructive) {
                cancel()
                map = .standard
                map.save()
            }
        }
        .navigationTitle("Keyboard Mapping")
        .onDisappear { cancel() }
        .onChange(of: phase) { _, phase in if phase != .active { cancel() } }
        .onReceive(NotificationCenter.default.publisher(for: .GCKeyboardDidConnect)
            .merge(with: NotificationCenter.default.publisher(for: .GCKeyboardDidDisconnect))
            .receive(on: DispatchQueue.main)) { _ in
                cancel()
                connected = GCKeyboard.coalesced?.keyboardInput != nil
            }
    }

    private func controls(_ title: LocalizedStringKey, _ actions: [KeyboardControllerAction]) -> some View {
        Section(title) {
            ForEach(actions, id: \.rawValue) { action in
                HStack {
                    Button {
                        if capture == action { cancel() } else { begin(action) }
                    } label: {
                        HStack {
                            Text(action.displayName)
                            Spacer()
                            Text(capture == action ? "Press a key…" : names(action))
                                .foregroundStyle(capture == action ? Color.accentColor : Color.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!connected)
                    Menu {
                        Button("Add Key") { begin(action, adding: true) }.disabled(!connected)
                        Button("Clear") { assign([], to: action) }
                        Button("Restore Default") { assign(KeyboardControllerMap.standard.keys(for: action), to: action) }
                    } label: {
                        Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("More options for \(action.displayName)")
                }
            }
        }
    }

    private func names(_ action: KeyboardControllerAction) -> String {
        let keys = map.keys(for: action)
        return keys.isEmpty ? "Unassigned" : keys.map { code in
            let button = GCKeyboard.coalesced?.keyboardInput?.button(forKeyCode: code)
            return button?.localizedName ?? button?.aliases.sorted().first ?? "Key \(code.rawValue)"
        }.joined(separator: ", ")
    }

    private func assign(_ keys: [GCKeyCode], to action: KeyboardControllerAction) {
        cancel()
        map.assign(keys, to: action)
        map.save()
    }

    private func begin(_ action: KeyboardControllerAction, adding: Bool = false) {
        cancel()
        let id = request
        capture = action
        PVControllerManager.shared.beginKeyCapture(id) { key in
            guard id == request, capture == action else { return }
            let aliases = adding ? map.keys(for: action).filter { $0 != key } : []
            assign(aliases + [key], to: action)
        }
    }

    private func cancel() {
        PVControllerManager.shared.endKeyCapture(request)
        request = UUID()
        capture = nil
    }
}
#endif
