import GameController
import Testing
@testable import PVUIBase

struct HardwareKeyboardBindingTests {
    @Test func defaultKeysHaveOneOwner() {
        let keys = KeyboardControllerAction.allCases.flatMap { KeyboardControllerMap.standard.keys(for: $0) }
        #expect(keys.count == Set(keys).count)
        #expect(KeyboardControllerMap.standard.keys(for: .start).contains(.returnOrEnter))
        #expect(!KeyboardControllerMap.standard.keys(for: .options).contains(.one))
    }

    @Test func bothNumberRowsMapToAllDigits() {
        let digits: [GCKeyCode] = [.zero, .one, .two, .three, .four, .five, .six, .seven, .eight, .nine]
        let numeric: [GCKeyCode] = [.keypad0, .keypad1, .keypad2, .keypad3, .keypad4, .keypad5, .keypad6, .keypad7, .keypad8, .keypad9]
        for index in digits.indices {
            let action = KeyboardControllerAction.keypad.first { $0.keypadToken(intellivision: false) == String(index) }
            #expect(action.map { KeyboardControllerMap.standard.keys(for: $0) } == [digits[index], numeric[index]])
        }
        #expect(KeyboardControllerAction.padStar.keypadToken(intellivision: false) == "*")
        #expect(KeyboardControllerAction.padHash.keypadToken(intellivision: false) == "#")
        #expect(KeyboardControllerAction.padStar.keypadToken(intellivision: true) == "clear")
        #expect(KeyboardControllerAction.padHash.keypadToken(intellivision: true) == "enter")
        #expect(KeyboardControllerAction.buttonA.keypadToken(intellivision: false) == nil)
    }

    @Test func reassignPreservesOtherAliasesAndStoredOverrides() {
        var map = KeyboardControllerMap.applying(["buttonA": [GCKeyCode.one.rawValue], "buttonB": []])
        #expect(map.keys(for: .pad1) == [.keypad1])
        #expect(map.keys(for: .buttonB).isEmpty)
        map.assign([.keypad1, .deleteOrBackspace], to: .buttonX)
        #expect(map.keys(for: .buttonX) == [.keypad1, .deleteOrBackspace])
        #expect(map.keys(for: .pad1).isEmpty)
        #expect(map.keys(for: .buttonA) == [.one])
    }

    @Test func captureWaitsForReleaseAndIgnoresRepeatAndShortcuts() {
        var capture = KeyboardBindingCapture()
        #expect(capture.handle(.keyA, pressed: false, command: false) == .passThrough)
        #expect(capture.handle(.keyQ, pressed: true, command: true) == .consume)
        #expect(capture.handle(.keyQ, pressed: false, command: false) == .consume)
        #expect(capture.handle(.deleteOrBackspace, pressed: true, command: false) == .consume)
        #expect(capture.handle(.deleteOrBackspace, pressed: true, command: false) == .consume)
        #expect(capture.handle(.deleteOrBackspace, pressed: false, command: false) == .bind(.deleteOrBackspace))
    }

    @Test func preheldReleaseCannotLeakCapturedKeyIntoGameplay() {
        var capture = KeyboardBindingCapture()
        #expect(capture.handle(.keyX, pressed: true, command: false) == .consume)
        #expect(capture.handle(.upArrow, pressed: false, command: false) == .passThrough)
        #expect(capture.suppresses(.keyX))
        #expect(!capture.suppresses(.upArrow))
        capture.cancel()
        #expect(capture.suppresses(.keyX))
        #expect(capture.handle(.keyX, pressed: false, command: false) == .consume)
        #expect(!capture.suppresses(.keyX))
    }
}
