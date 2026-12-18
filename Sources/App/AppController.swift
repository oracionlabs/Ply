import AppKit
import SwiftUI

final class AppController: NSObject, NSWindowDelegate {
    static let shared = AppController()

    let settings = SettingsStore()
    private let carbon = CarbonHotkeys()
    private let eventTap = HotkeyTap()
    private let switcher = SwitcherController()
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var didPromptCmdTab = false
    private var wakeObserver: NSObjectProtocol?

    private override init() {
        super.init()
    }

    var hotkeyInstalled: Bool { carbon.isRegistered || eventTap.isInstalled }
    var carbonReady: Bool { carbon.isRegistered }
    var cmdTabReady: Bool { eventTap.isInstalled }

    func start() {
        PlyLog.write(
            "start ax=\(Permissions.accessibilityTrusted) listen=\(Permissions.listenEventAllowed) screen=\(Permissions.screenCaptureAllowed)"
        )

        WindowHistory.shared.start()
        IMEKeyboardCache.start()

        carbon.onOpenAll = { [weak self] in self?.beginSession(frontAppOnly: false) }
        carbon.onOpenFrontApp = { [weak self] in self?.beginSession(frontAppOnly: true) }
        carbon.onCycle = { [weak self] delta in self?.switcher.cycle(by: delta) }
        carbon.onCommit = { [weak self] in
            self?.switcher.commit()
            self?.carbon.noteSessionEnded()
        }
        carbon.onCancel = { [weak self] in
            self?.switcher.cancel()
            self?.carbon.noteSessionEnded()
        }
        carbon.onSearchChar = { [weak self] ch in self?.switcher.appendSearch(ch) }
        carbon.onSessionKey = { [weak self] code, shift in self?.switcher.handleSessionKey(code, shift: shift) }
        carbon.apply(fallback: settings.fallbackChord, withinAppKey: settings.withinAppKey)
        if settings.enableOptionTab { carbon.start() }

        eventTap.onSessionStart = { [weak self] mode in
            self?.beginSession(frontAppOnly: mode == .frontApp)
        }
        eventTap.onCycle = { [weak self] delta in self?.switcher.cycle(by: delta) }
        eventTap.onCycleWithinApp = { [weak self] delta in self?.switcher.cycleWithinApp(by: delta) }
        eventTap.onCommit = { [weak self] in self?.switcher.commit() }
        eventTap.onCancel = { [weak self] in self?.switcher.cancel() }
        eventTap.onSearchChar = { [weak self] ch in self?.switcher.appendSearch(ch) }
        eventTap.onSessionKey = { [weak self] code, shift in self?.switcher.handleSessionKey(code, shift: shift) }
        eventTap.shouldPassThroughTakeover = { [weak self] in
            let bid = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            return self?.settings.isCmdTabExcepted(bundleID: bid) == true
        }
        eventTap.shouldPassTyping = { [weak self] in self?.switcher.shouldPassTyping == true }
        eventTap.searchIsEmpty = { [weak self] in self?.switcher.searchIsEmpty ?? true }
        eventTap.imeIsComposing = { [weak self] in self?.switcher.imeIsComposing == true }
        eventTap.imeKeyboardActive = { SwitcherPanel.usesIMEKeyboard() }
        carbon.shouldPassTyping = { [weak self] in self?.switcher.shouldPassTyping == true }
        carbon.searchIsEmpty = { [weak self] in self?.switcher.searchIsEmpty ?? true }
        carbon.imeIsComposing = { [weak self] in self?.switcher.imeIsComposing == true }
        carbon.imeKeyboardActive = { SwitcherPanel.usesIMEKeyboard() }
        eventTap.onInstalled = {
            CodeIdentity.markBound()
            PlyLog.write("⌘Tab ready cdhash=\(CodeIdentity.cdHash.prefix(12))")
        }
        eventTap.apply(takeover: settings.takeoverChord, withinAppKey: settings.withinAppKey)
        if settings.enableCmdTab { eventTap.start() }

        if wakeObserver == nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                PlyLog.write("wake — checking ⌘Tab tap")
                self?.eventTap.tick()
            }
        }

        switcher.onSessionEnded = { [weak self] in
            self?.carbon.noteSessionEnded()
        }

        // Screen Recording must be requested from this process so TCC binds to /Applications/Ply.app.
        if !Permissions.screenCaptureAllowed {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                Permissions.requestScreenCapture()
            }
        }

        if !settings.onboardingDone {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.showOnboarding()
            }
        } else if settings.enableCmdTab && !eventTap.isInstalled && !didPromptCmdTab {
            didPromptCmdTab = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                guard let self, self.settings.enableCmdTab, !self.eventTap.isInstalled else { return }
                if CodeIdentity.shouldPromptRebind {
                    CodeIdentity.markPrompted()
                }
                FixCmdTab.run(afterUpdate: CodeIdentity.buildChangedSinceBind)
            }
        } else if eventTap.isInstalled && !Permissions.accessibilityTrusted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                FixAccessibility.run()
            }
        }
    }

    func stop() {
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        carbon.stop()
        eventTap.stop()
        switcher.cancel()
        WindowHistory.shared.stop()
    }

    func testSwitcher() {
        beginSession(frontAppOnly: false)
    }

    func showSettings() {
        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        let root = SettingsView(
            store: settings,
            carbonReady: { [weak self] in self?.carbon.isRegistered ?? false },
            cmdTabReady: { [weak self] in self?.eventTap.isInstalled ?? false },
            onRequestAX: { Permissions.requestAccessibility() },
            onRequestListen: { Permissions.requestListenEvent() },
            onRequestSC: { Permissions.requestScreenCapture() },
            onOpenAXSettings: { Permissions.openAccessibilitySettings() },
            onOpenListenSettings: { Permissions.openListenEventSettings() },
            onOpenSCSettings: { Permissions.openScreenCaptureSettings() },
            onFixCmdTab: { FixCmdTab.run() },
            onTest: { [weak self] in self?.testSwitcher() },
            onRestartHotkeys: { [weak self] in self?.restartHotkeys() },
            onShortcutRecording: { [weak self] recording in
                if recording {
                    self?.carbon.stop()
                    self?.eventTap.stop()
                } else {
                    self?.restartHotkeys()
                }
            }
        )
        let hosting = NSHostingController(rootView: root)
        let window = NSWindow(contentViewController: hosting)
        window.title = L10n.t("Ply Settings")
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 820, height: 600))
        window.minSize = NSSize(width: 720, height: 480)
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        settingsWindow = window
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === settingsWindow {
            window.contentViewController = nil
            window.delegate = nil
            settingsWindow = nil
        }
        if window === onboardingWindow {
            window.contentViewController = nil
            window.delegate = nil
            onboardingWindow = nil
        }
    }

    func showOnboarding() {
        if onboardingWindow != nil { return }
        let root = OnboardingView(
            store: settings,
            onDone: { [weak self] in
                self?.settings.onboardingDone = true
                self?.onboardingWindow?.close()
                self?.onboardingWindow = nil
                self?.showSettings()
            }
        )
        let hosting = NSHostingController(rootView: root)
        let window = NSWindow(contentViewController: hosting)
        window.title = L10n.t("Welcome to Ply")
        window.styleMask = [.titled, .closable]
        window.setContentSize(NSSize(width: 480, height: 420))
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        onboardingWindow = window
    }

    private func restartHotkeys() {
        carbon.stop()
        eventTap.stop()
        carbon.apply(fallback: settings.fallbackChord, withinAppKey: settings.withinAppKey)
        eventTap.apply(takeover: settings.takeoverChord, withinAppKey: settings.withinAppKey)
        if settings.enableOptionTab { carbon.start() }
        if settings.enableCmdTab { eventTap.start() }
    }

    private func beginSession(frontAppOnly: Bool) {
        let raw = WindowCensus.enumerate(
            settings: settings,
            frontAppOnly: frontAppOnly,
            excludeBundleID: Bundle.main.bundleIdentifier ?? "com.oracionlabs.Ply",
            activeScreen: SwitcherPanel.activeScreen()
        )
        let windows = WindowHistory.shared.ranked(raw)
        guard !windows.isEmpty else {
            PlyLog.write("beginSession: no windows")
            carbon.noteSessionEnded()
            eventTap.abortSession()
            return
        }
        switcher.begin(windows: windows, settings: settings)
    }
}

enum SwitcherMode {
    case all
    case frontApp
}
