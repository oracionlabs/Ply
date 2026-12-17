import AppKit
import Carbon
import CoreGraphics

/// Option-Tab hotkeys via Carbon — works without Input Monitoring.
/// Hold ⌥, tap Tab to cycle; release ⌥ to focus the selected window.
final class CarbonHotkeys {
    var onOpenAll: (() -> Void)?
    var onOpenFrontApp: (() -> Void)?
    var onCycle: ((Int) -> Void)?
    var onCommit: (() -> Void)?
    var onCancel: (() -> Void)?
    var onSearchChar: ((String) -> Void)?
    var onSessionKey: ((UInt16, Bool) -> Void)?
    var shouldPassTyping: (() -> Bool)?
    var searchIsEmpty: (() -> Bool)?
    var imeIsComposing: (() -> Bool)?
    var imeKeyboardActive: (() -> Bool)?

    private var handlerRef: EventHandlerRef?
    private var hotKeyAll: EventHotKeyRef?
    private var hotKeyAllReverse: EventHotKeyRef?
    private var hotKeyFront: EventHotKeyRef?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var sessionOpen = false
    private var holdDown = false
    private var fallback = HotkeyChord.optionTab
    private var withinAppKey: UInt16 = HotkeyChord.grave

    private let sig: OSType = 0x504C5954 // 'PLYT'

    var isRegistered: Bool { hotKeyAll != nil }

    func apply(fallback: HotkeyChord, withinAppKey: UInt16) {
        self.fallback = fallback
        self.withinAppKey = withinAppKey
    }

    func start() {
        guard handlerRef == nil else { return }

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { (_, event, userData) -> OSStatus in
                guard let userData, let event else { return noErr }
                let obj = Unmanaged<CarbonHotkeys>.fromOpaque(userData).takeUnretainedValue()
                return obj.handle(event: event)
            },
            1,
            &eventType,
            userData,
            &handlerRef
        )

        if status != noErr {
            PlyLog.write("Carbon InstallEventHandler failed: \(status)")
            return
        }

        hotKeyAll = register(id: 1, key: UInt32(fallback.keyCode), mods: fallback.carbonModifiers)
        let reverse = fallback.withShiftToggled()
        hotKeyAllReverse = register(id: 2, key: UInt32(reverse.keyCode), mods: reverse.carbonModifiers)
        hotKeyFront = register(id: 3, key: UInt32(withinAppKey), mods: fallback.carbonModifiers)

        if isRegistered {
            PlyLog.write("Carbon hotkeys registered (\(fallback.display) — release modifiers to focus)")
        } else {
            PlyLog.write("Carbon hotkey registration failed")
        }
    }

    func stop() {
        endMonitors()
        if let hotKeyAll { UnregisterEventHotKey(hotKeyAll) }
        if let hotKeyAllReverse { UnregisterEventHotKey(hotKeyAllReverse) }
        if let hotKeyFront { UnregisterEventHotKey(hotKeyFront) }
        hotKeyAll = nil
        hotKeyAllReverse = nil
        hotKeyFront = nil
        if let handlerRef { RemoveEventHandler(handlerRef) }
        handlerRef = nil
        sessionOpen = false
        holdDown = false
    }

    func noteSessionEnded() {
        sessionOpen = false
        holdDown = false
        endMonitors()
    }

    private func register(id: UInt32, key: UInt32, mods: UInt32) -> EventHotKeyRef? {
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: sig, id: id)
        let err = RegisterEventHotKey(key, mods, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        if err != noErr {
            PlyLog.write("RegisterEventHotKey id=\(id) failed: \(err)")
            return nil
        }
        return ref
    }

    private func handle(event: EventRef) -> OSStatus {
        var hotKeyID = EventHotKeyID()
        GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )
        guard hotKeyID.signature == sig else { return noErr }

        DispatchQueue.main.async { [weak self] in
            self?.fire(id: hotKeyID.id)
        }
        return noErr
    }

    private func fire(id: UInt32) {
        holdDown = true
        if !sessionOpen {
            sessionOpen = true
            beginMonitors()
            if id == 3 {
                onOpenFrontApp?()
            } else {
                onOpenAll?()
            }
            onCycle?(id == 2 ? -1 : 1)
            return
        }

        switch id {
        case 2: onCycle?(-1)
        case 3: onCycle?(1)
        default: onCycle?(1)
        }
    }

    private func beginMonitors() {
        endMonitors()

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            self?.handleMonitorEvent(event)
            // Swallow Tab/Esc while switcher is up; let flagsChanged through.
            if event.type == .keyDown {
                let code = event.keyCode
                let composing = self?.imeIsComposing?() == true
                let imeKeys = self?.imeKeyboardActive?() == true
                let empty = self?.searchIsEmpty?() != false
                let letterOnIME = imeKeys && HotkeyTap.isLetterAction(CGKeyCode(code))
                if code == 53 || code == self?.fallback.keyCode || code == self?.withinAppKey
                    || code == 36 || code == 76
                    || HotkeyTap.isNavKey(CGKeyCode(code))
                    || HotkeyTap.isFilterKey(CGKeyCode(code))
                    || (!composing && empty && !letterOnIME && !event.modifierFlags.contains(.shift)
                        && HotkeyTap.isSessionAction(CGKeyCode(code))) {
                    return nil
                }
            }
            return event
        }

        // Global flags monitor so ⌥ release is seen even if focus isn't in Ply.
        // May no-op without Accessibility; local monitor still covers key-window case.
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { [weak self] event in
            self?.handleMonitorEvent(event)
        }
    }

    private func handleMonitorEvent(_ event: NSEvent) {
        guard sessionOpen else { return }

        if event.type == .flagsChanged {
            let holding = fallback.holdSatisfied(event.modifierFlags)
            if holdDown && !holding {
                holdDown = false
                sessionOpen = false
                endMonitors()
                onCommit?()
                return
            }
            holdDown = holding
            return
        }

        if event.type == .keyDown {
            if event.keyCode == 53 { // escape
                sessionOpen = false
                holdDown = false
                endMonitors()
                onCancel?()
                return
            }
            if event.keyCode == 36 || event.keyCode == 76 { // enter still works
                sessionOpen = false
                holdDown = false
                endMonitors()
                onCommit?()
                return
            }
            if event.keyCode == fallback.keyCode {
                onCycle?(event.modifierFlags.contains(.shift) ? -1 : 1)
                return
            }
            if event.keyCode == withinAppKey {
                onCycle?(event.modifierFlags.contains(.shift) ? -1 : 1)
                return
            }
            if event.modifierFlags.contains(.command), event.keyCode == 9 {
                if shouldPassTyping?() != true {
                    onSearchChar?(NSPasteboard.general.string(forType: .string) ?? "")
                }
                return
            }
            if HotkeyTap.isNavKey(CGKeyCode(event.keyCode)) || HotkeyTap.isFilterKey(CGKeyCode(event.keyCode)) {
                onSessionKey?(event.keyCode, event.modifierFlags.contains(.shift))
                return
            }
            let composing = imeIsComposing?() == true
            let imeKeys = imeKeyboardActive?() == true
            if !event.modifierFlags.contains(.shift),
               HotkeyTap.isSessionAction(CGKeyCode(event.keyCode)),
               searchIsEmpty?() != false,
               !composing {
                if imeKeys, HotkeyTap.isLetterAction(CGKeyCode(event.keyCode)) {
                    return
                }
                onSessionKey?(event.keyCode, false)
                return
            }
            if shouldPassTyping?() == true || composing {
                return
            }
            if let chars = event.charactersIgnoringModifiers, chars.count == 1 {
                onSearchChar?(chars)
                return
            }
            if event.keyCode == 51 {
                onSearchChar?("\u{8}")
                return
            }
        }
    }

    private func endMonitors() {
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
        }
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
        }
        localMonitor = nil
        globalMonitor = nil
    }
}
