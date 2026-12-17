import AppKit
import ApplicationServices
import CoreGraphics

/// Hold-⌘ Tab window switcher (replaces the system app switcher chord).
final class HotkeyTap: @unchecked Sendable {
    var onSessionStart: ((SwitcherMode) -> Void)?
    var onCycle: ((Int) -> Void)?
    /// ⌘` while a session is already open — cycle windows inside the selected app.
    var onCycleWithinApp: ((Int) -> Void)?
    var onCommit: (() -> Void)?
    var onCancel: (() -> Void)?
    var onInstalled: (() -> Void)?
    var onSearchChar: ((String) -> Void)?
    /// Return true when the key was handled as an action / jump.
    var onSessionKey: ((UInt16, Bool) -> Void)?
    var shouldPassThroughTakeover: (() -> Bool)?
    /// When true, letter keys go to the search field so IME can compose.
    var shouldPassTyping: (() -> Bool)?
    var searchIsEmpty: (() -> Bool)?
    var imeIsComposing: (() -> Bool)?
    var imeKeyboardActive: (() -> Bool)?

    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?
    private var tapThread: Thread?
    private var holdDown = false
    private var sessionActive = false
    private var retryTimer: Timer?
    private var installAttempts = 0
    private var didRequestListen = false
    private var started = false

    private var takeover = HotkeyChord.cmdTab
    private var withinAppKey: UInt16 = HotkeyChord.grave

    private let keyEscape: CGKeyCode = 53

    func apply(takeover: HotkeyChord, withinAppKey: UInt16) {
        self.takeover = takeover
        self.withinAppKey = withinAppKey
    }

    var isInstalled: Bool {
        guard let tap else { return false }
        return CFMachPortIsValid(tap)
    }

    func start() {
        started = true
        tick()
        retryTimer?.invalidate()
        // Watchdog: grant can arrive later, and the tap can die after sleep or timeout.
        retryTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    func stop() {
        started = false
        retryTimer?.invalidate()
        retryTimer = nil
        tearDownTap()
        reset()
    }

    func abortSession() {
        sessionActive = false
    }

    /// Re-enable or reinstall after sleep, user-input disable, or a stale port.
    func tick() {
        guard started else { return }
        if let tap {
            if CFMachPortIsValid(tap) {
                if !CGEvent.tapIsEnabled(tap: tap) {
                    CGEvent.tapEnable(tap: tap, enable: true)
                    PlyLog.write("event tap was disabled — re-enabled")
                }
                return
            }
            PlyLog.write("event tap invalid — reinstalling")
            tearDownTap()
        }
        installTapIfPossible()
    }

    private func installTapIfPossible() {
        guard tap == nil else { return }
        installAttempts += 1

        let mask =
            (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        let port =
            CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: CGEventMask(mask),
                callback: HotkeyTap.callback,
                userInfo: userInfo
            )
            ?? CGEvent.tapCreate(
                tap: .cgAnnotatedSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: CGEventMask(mask),
                callback: HotkeyTap.callback,
                userInfo: userInfo
            )
            ?? CGEvent.tapCreate(
                tap: .cghidEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: CGEventMask(mask),
                callback: HotkeyTap.callback,
                userInfo: userInfo
            )

        guard let port else {
            if installAttempts == 1 || installAttempts % 15 == 0 {
                PlyLog.write(
                    "⌘Tab waiting — listen=\(CGPreflightListenEventAccess()) ax=\(AXIsProcessTrusted()) cdhash=\(CodeIdentity.cdHash.prefix(12)) changed=\(CodeIdentity.buildChangedSinceBind) (enable Input Monitoring for /Applications/Ply.app)"
                )
                if !didRequestListen {
                    didRequestListen = true
                    _ = CGRequestListenEventAccess()
                }
            }
            return
        }

        tap = port
        CodeIdentity.markBound()

        let thread = Thread { [weak self] in
            guard let self else { return }
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
            let rl = CFRunLoopGetCurrent()
            self.runLoop = rl
            CFRunLoopAddSource(rl, source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            PlyLog.write("⌘Tab event tap installed — system switcher overridden")
            DispatchQueue.main.async { self.onInstalled?() }
            CFRunLoopRun()
        }
        thread.name = "ply.eventtap"
        thread.qualityOfService = .userInteractive
        tapThread = thread
        thread.start()
    }

    private func tearDownTap() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let runLoop {
            CFRunLoopStop(runLoop)
        }
        runLoop = nil
        tap = nil
        tapThread = nil
    }

    private func reset() {
        holdDown = false
        sessionActive = false
    }

    private func handle(event: CGEvent, type: CGEventType) -> Unmanaged<CGEvent>? {
        let flags = event.flags
        let shift = flags.contains(.maskShift)
        let keycode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        let holding = takeover.holdSatisfied(flags)

        if type == .flagsChanged {
            if holding && !holdDown {
                holdDown = true
            } else if !holding && holdDown {
                holdDown = false
                if sessionActive {
                    sessionActive = false
                    let commit = onCommit
                    DispatchQueue.main.async { commit?() }
                }
            }
            return Unmanaged.passUnretained(event)
        }

        guard holdDown || holding || sessionActive else {
            return Unmanaged.passUnretained(event)
        }

        if type == .keyDown {
            if keycode == keyEscape, sessionActive {
                sessionActive = false
                let cancel = onCancel
                DispatchQueue.main.async { cancel?() }
                return nil
            }

            if takeover.matches(event) {
                if !sessionActive, shouldPassThroughTakeover?() == true {
                    return Unmanaged.passUnretained(event)
                }
                // Swallow so a ⌘Tab takeover never shows the macOS strip.
                if !sessionActive {
                    sessionActive = true
                    holdDown = true
                    PlyLog.write("\(takeover.display) session start")
                    let start = onSessionStart
                    DispatchQueue.main.async { start?(.all) }
                }
                let delta = shift ? -1 : 1
                let cycle = onCycle
                DispatchQueue.main.async { cycle?(delta) }
                return nil
            }

            if UInt16(keycode) == withinAppKey, holding || holdDown {
                let delta = shift ? -1 : 1
                if !sessionActive {
                    sessionActive = true
                    holdDown = true
                    PlyLog.write("\(takeover.display)+\(HotkeyChord.keyName(withinAppKey)) session start")
                    let start = onSessionStart
                    DispatchQueue.main.async { start?(.frontApp) }
                    let cycle = onCycle
                    DispatchQueue.main.async { cycle?(delta) }
                } else {
                    let within = onCycleWithinApp ?? onCycle
                    DispatchQueue.main.async { within?(delta) }
                }
                return nil
            }

            if sessionActive, flags.contains(.maskCommand), keycode == 9 {
                if shouldPassTyping?() == true {
                    return Unmanaged.passUnretained(event)
                }
                let paste = NSPasteboard.general.string(forType: .string) ?? ""
                let search = onSearchChar
                DispatchQueue.main.async { search?(paste) }
                return nil
            }

            if sessionActive, Self.isNavKey(keycode) {
                let action = onSessionKey
                DispatchQueue.main.async { action?(UInt16(keycode), shift) }
                return nil
            }

            if sessionActive, Self.isFilterKey(keycode) {
                let action = onSessionKey
                DispatchQueue.main.async { action?(UInt16(keycode), shift) }
                return nil
            }

            let composing = imeIsComposing?() == true
            let imeKeys = imeKeyboardActive?() == true
            let passTyping = shouldPassTyping?() == true
            if sessionActive, !shift, Self.isSessionAction(keycode), searchIsEmpty?() != false, !composing {
                if imeKeys, Self.isLetterAction(keycode) {
                    return Unmanaged.passUnretained(event)
                }
                let action = onSessionKey
                DispatchQueue.main.async { action?(UInt16(keycode), false) }
                return nil
            }

            if sessionActive, passTyping || composing {
                return Unmanaged.passUnretained(event)
            }

            if sessionActive, let ch = Self.searchCharacter(keycode: keycode, shift: shift) {
                let search = onSearchChar
                DispatchQueue.main.async { search?(ch) }
                return nil
            }
        }

        if type == .keyUp, sessionActive, UInt16(keycode) == takeover.keyCode || UInt16(keycode) == withinAppKey {
            return nil
        }

        return Unmanaged.passUnretained(event)
    }

    static func isSessionAction(_ keycode: CGKeyCode) -> Bool {
        if isLetterAction(keycode) { return true }
        switch keycode {
        case 18, 19, 20, 21, 23, 22, 26, 28, 25: return true // 1-9
        default: return isNavKey(keycode) || isFilterKey(keycode)
        }
    }

    static func isLetterAction(_ keycode: CGKeyCode) -> Bool {
        switch keycode {
        case 13, 12, 46, 4, 3, 7: return true // W Q M H F X
        default: return false
        }
    }

    static func isNavKey(_ keycode: CGKeyCode) -> Bool {
        switch keycode {
        case 123, 124, 125, 126, 115, 119, 116, 121: return true
        default: return false
        }
    }

    /// `[` current Space, `]` current display.
    static func isFilterKey(_ keycode: CGKeyCode) -> Bool {
        keycode == 33 || keycode == 30
    }

    private static func searchCharacter(keycode: CGKeyCode, shift: Bool) -> String? {
        if keycode == 51 { return "\u{8}" } // delete
        let letters: [CGKeyCode: String] = [
            0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x", 8: "c", 9: "v",
            11: "b", 12: "q", 13: "w", 14: "e", 15: "r", 16: "y", 17: "t", 31: "o", 32: "u",
            34: "i", 35: "p", 37: "l", 38: "j", 40: "k", 45: "n", 46: "m",
            18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 25: "9", 26: "7", 28: "8", 29: "0",
            49: " ",
        ]
        guard var ch = letters[keycode] else { return nil }
        if shift, ch.count == 1, let scalar = ch.unicodeScalars.first, CharacterSet.letters.contains(scalar) {
            ch = ch.uppercased()
        }
        return ch
    }

    private static let callback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else {
            return Unmanaged.passUnretained(event)
        }
        let tapObj = Unmanaged<HotkeyTap>.fromOpaque(refcon).takeUnretainedValue()

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            PlyLog.write("event tap disabled — re-enabling")
            if let port = tapObj.tap {
                CGEvent.tapEnable(tap: port, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        return tapObj.handle(event: event, type: type)
    }
}
