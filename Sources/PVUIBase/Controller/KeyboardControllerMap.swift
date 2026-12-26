import Foundation
import GameController
import PVSettings
import Defaults

/// A remappable action on the virtual keyboard-controller.
public enum KeyboardControllerAction: String, CaseIterable, Codable {
    case dpadUp, dpadDown, dpadLeft, dpadRight
    case leftStickUp, leftStickDown, leftStickLeft, leftStickRight
    case rightStickUp, rightStickDown, rightStickLeft, rightStickRight
    case buttonA, buttonB, buttonX, buttonY
    case l1, l2, r1, r2, l3, r3
    case menu, options, select, start

    case pad0, pad1, pad2, pad3, pad4, pad5, pad6, pad7, pad8, pad9, padStar, padHash

    public static let keypad: [Self] = [.pad1, .pad2, .pad3, .pad4, .pad5, .pad6, .pad7, .pad8, .pad9, .padStar, .pad0, .padHash]

    func keypadToken(intellivision: Bool) -> String? {
        switch self {
        case .padStar: return intellivision ? "clear" : "*"
        case .padHash: return intellivision ? "enter" : "#"
        case .pad0, .pad1, .pad2, .pad3, .pad4, .pad5, .pad6, .pad7, .pad8, .pad9:
            return String(rawValue.suffix(1))
        default: return nil
        }
    }

    public var displayName: String {
        switch self {
        case .dpadUp: return "D-Pad Up"
        case .dpadDown: return "D-Pad Down"
        case .dpadLeft: return "D-Pad Left"
        case .dpadRight: return "D-Pad Right"
        case .leftStickUp: return "Left Stick Up"
        case .leftStickDown: return "Left Stick Down"
        case .leftStickLeft: return "Left Stick Left"
        case .leftStickRight: return "Left Stick Right"
        case .rightStickUp: return "Right Stick Up"
        case .rightStickDown: return "Right Stick Down"
        case .rightStickLeft: return "Right Stick Left"
        case .rightStickRight: return "Right Stick Right"
        case .buttonA: return "A"
        case .buttonB: return "B"
        case .buttonX: return "X"
        case .buttonY: return "Y"
        case .l1: return "L1"
        case .l2: return "L2"
        case .r1: return "R1"
        case .r2: return "R2"
        case .l3: return "L3"
        case .r3: return "R3"
        case .menu: return "Menu"
        case .options: return "Options"
        case .select: return "Select"
        case .start: return "Start"
        case .padStar: return "* / Clear"
        case .padHash: return "# / Enter"
        case .pad0, .pad1, .pad2, .pad3, .pad4, .pad5, .pad6, .pad7, .pad8, .pad9:
            return String(rawValue.suffix(1))
        }
    }
}

/// Keyboard→controller bindings, persisted to Defaults. Falls back to `standard`
/// for any action with no stored binding.
public struct KeyboardControllerMap {
    private var bindings: [KeyboardControllerAction: [GCKeyCode]]

    /// Arrow keys and ZX and QE face controls, with both number rows available to console keypads.
    public static let standard = KeyboardControllerMap(bindings: [
        .dpadUp: [.upArrow], .dpadDown: [.downArrow], .dpadLeft: [.leftArrow], .dpadRight: [.rightArrow],
        .leftStickUp: [.keyW], .leftStickDown: [.keyS], .leftStickLeft: [.keyA], .leftStickRight: [.keyD],
        .rightStickUp: [.keyI], .rightStickDown: [.keyK],
        .rightStickLeft: [.keyJ], .rightStickRight: [.keyL],
        .buttonA: [.keyX, .spacebar], .buttonB: [.keyZ, .keyF],
        .buttonX: [.keyQ], .buttonY: [.keyE],
        .l1: [.tab, .capsLock], .l2: [.leftShift],
        .r1: [.keyR], .r2: [.keyV],
        .l3: [.keyC], .r3: [.keyB],
        .menu: [.graveAccentAndTilde], .options: [.keyU],
        .select: [.slash], .start: [.returnOrEnter, .rightShift],
        .pad0: [.zero, .keypad0], .pad1: [.one, .keypad1], .pad2: [.two, .keypad2],
        .pad3: [.three, .keypad3], .pad4: [.four, .keypad4], .pad5: [.five, .keypad5],
        .pad6: [.six, .keypad6], .pad7: [.seven, .keypad7], .pad8: [.eight, .keypad8],
        .pad9: [.nine, .keypad9], .padStar: [.comma, .keypadAsterisk], .padHash: [.period, .keypadEnter]
    ])

    public init(bindings: [KeyboardControllerAction: [GCKeyCode]]) {
        self.bindings = bindings
    }

    /// The effective map: stored overrides merged over `standard`.
    public static var current: KeyboardControllerMap {
        let stored = Defaults[.keyboardControllerBindings]
        return applying(stored)
    }

    static func applying(_ stored: [String: [Int]]) -> Self {
        guard !stored.isEmpty else { return .standard }
        var merged = standard.bindings
        // A new default must never steal a key from an existing customization.
        let claimed = Set(stored.filter { KeyboardControllerAction(rawValue: $0.key) != nil }.values.joined())
        for action in KeyboardControllerAction.allCases {
            if let codes = stored[action.rawValue] {
                merged[action] = codes.map { GCKeyCode(rawValue: $0) }
            } else {
                merged[action]?.removeAll { claimed.contains($0.rawValue) }
            }
        }
        return KeyboardControllerMap(bindings: merged)
    }

    public func keys(for action: KeyboardControllerAction) -> [GCKeyCode] {
        bindings[action] ?? []
    }

    public mutating func set(keys: [GCKeyCode], for action: KeyboardControllerAction) {
        bindings[action] = keys
    }

    /// A physical key has one owner. Retain unrelated aliases, including numpad keys.
    public mutating func assign(_ codes: [GCKeyCode], to action: KeyboardControllerAction) {
        for other in KeyboardControllerAction.allCases where other != action {
            bindings[other]?.removeAll { codes.contains($0) }
        }
        bindings[action] = codes
    }

    /// Persist only the diff vs `standard` (so future default-map improvements reach users).
    public func save() {
        var diff: [String: [Int]] = [:]
        for (action, codes) in bindings where Self.standard.bindings[action] != codes {
            diff[action.rawValue] = codes.map { $0.rawValue }
        }
        Defaults[.keyboardControllerBindings] = diff
    }
}

/// Capture a full key pair. A release for a previously held control still belongs to gameplay.
struct KeyboardBindingCapture {
    enum Event: Equatable {
        case passThrough, consume, bind(GCKeyCode)
    }

    private var held = Set<GCKeyCode>()
    private var candidate: GCKeyCode?

    /// Keep consumed downs suppressed through key-up even if the editor disappears.
    mutating func cancel() {
        candidate = nil
    }

    func suppresses(_ code: GCKeyCode) -> Bool {
        held.contains(code)
    }

    mutating func handle(_ code: GCKeyCode, pressed: Bool, command: Bool) -> Event {
        if pressed {
            if held.insert(code).inserted, candidate == nil, !command, code != .leftGUI, code != .rightGUI {
                candidate = code
            }
            return .consume
        }
        guard held.remove(code) != nil else { return .passThrough }
        guard held.isEmpty, let candidate else { return .consume }
        self.candidate = nil
        return .bind(candidate)
    }
}
