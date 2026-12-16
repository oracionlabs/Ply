import AppKit
import Carbon
import CoreGraphics

struct HotkeyChord: Equatable, Codable {
    var keyCode: UInt16
    var command: Bool
    var option: Bool
    var control: Bool
    var shift: Bool

    static let cmdTab = HotkeyChord(keyCode: 48, command: true, option: false, control: false, shift: false)
    static let optionTab = HotkeyChord(keyCode: 48, command: false, option: true, control: false, shift: false)
    static let grave: UInt16 = 50

    var hasHoldModifier: Bool { command || option || control }

    var display: String {
        var parts = ""
        if control { parts += "⌃" }
        if option { parts += "⌥" }
        if shift { parts += "⇧" }
        if command { parts += "⌘" }
        return parts + Self.keyName(keyCode)
    }

    var carbonModifiers: UInt32 {
        var mods: UInt32 = 0
        if command { mods |= UInt32(cmdKey) }
        if option { mods |= UInt32(optionKey) }
        if control { mods |= UInt32(controlKey) }
        if shift { mods |= UInt32(shiftKey) }
        return mods
    }

    func withShiftToggled() -> HotkeyChord {
        var copy = self
        copy.shift.toggle()
        return copy
    }

    func holdSatisfied(command cmd: Bool, option opt: Bool, control ctrl: Bool) -> Bool {
        (!command || cmd) && (!option || opt) && (!control || ctrl) && hasHoldModifier
    }

    func matches(
        keyCode code: UInt16,
        command cmd: Bool,
        option opt: Bool,
        control ctrl: Bool,
        ignoreShift: Bool = true
    ) -> Bool {
        guard code == keyCode else { return false }
        guard command == cmd, option == opt, control == ctrl else { return false }
        if ignoreShift { return true }
        return shift == false
    }

    func matches(_ event: CGEvent, ignoreShift: Bool = true) -> Bool {
        let flags = event.flags
        let code = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        return matches(
            keyCode: code,
            command: flags.contains(.maskCommand),
            option: flags.contains(.maskAlternate),
            control: flags.contains(.maskControl),
            ignoreShift: ignoreShift
        )
    }

    func matches(_ event: NSEvent, ignoreShift: Bool = true) -> Bool {
        matches(
            keyCode: event.keyCode,
            command: event.modifierFlags.contains(.command),
            option: event.modifierFlags.contains(.option),
            control: event.modifierFlags.contains(.control),
            ignoreShift: ignoreShift
        )
    }

    func holdSatisfied(_ flags: CGEventFlags) -> Bool {
        holdSatisfied(
            command: flags.contains(.maskCommand),
            option: flags.contains(.maskAlternate),
            control: flags.contains(.maskControl)
        )
    }

    func holdSatisfied(_ flags: NSEvent.ModifierFlags) -> Bool {
        holdSatisfied(
            command: flags.contains(.command),
            option: flags.contains(.option),
            control: flags.contains(.control)
        )
    }

    static func from(_ event: NSEvent) -> HotkeyChord? {
        let chord = HotkeyChord(
            keyCode: event.keyCode,
            command: event.modifierFlags.contains(.command),
            option: event.modifierFlags.contains(.option),
            control: event.modifierFlags.contains(.control),
            shift: event.modifierFlags.contains(.shift)
        )
        guard chord.hasHoldModifier else { return nil }
        guard event.keyCode != 53 else { return nil } // escape
        return chord
    }

    static func keyName(_ code: UInt16) -> String {
        switch code {
        case 48: return "Tab"
        case 50: return "`"
        case 49: return "Space"
        case 36: return "Return"
        case 51: return "Delete"
        case 53: return "Esc"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        case 122: return "F1"
        case 120: return "F2"
        case 99: return "F3"
        case 118: return "F4"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        default:
            let letters: [UInt16: String] = [
                0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
                11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 31: "O", 32: "U",
                34: "I", 35: "P", 37: "L", 38: "J", 40: "K", 45: "N", 46: "M",
                18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 25: "9", 26: "7", 28: "8", 29: "0",
                27: "-", 24: "=", 33: "[", 30: "]", 42: "\\", 41: ";", 39: "'", 43: ",", 47: ".", 44: "/",
            ]
            return letters[code] ?? "Key \(code)"
        }
    }
}
