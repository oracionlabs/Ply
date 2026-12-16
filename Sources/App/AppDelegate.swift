import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let controller = AppController.shared
    private var lastListen = false
    private var lastScreen = false
    private var didAutoRelaunch = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Accessory: do not compete with target apps for frontmost status (critical on multi-display).
        NSApp.setActivationPolicy(.accessory)
        lastListen = Permissions.listenEventAllowed
        lastScreen = Permissions.screenCaptureAllowed
        controller.start()
        installStatusItem()
        PlyLog.write(
            "ready carbon=\(controller.carbonReady) cmdTab=\(controller.cmdTabReady) listen=\(lastListen) ax=\(Permissions.accessibilityTrusted) screen=\(lastScreen) screens=\(NSScreen.screens.count)"
        )
        for (i, screen) in NSScreen.screens.enumerated() {
            PlyLog.write("screen\(i) \(screen.localizedName) \(Int(screen.frame.width))x\(Int(screen.frame.height)) origin=(\(Int(screen.frame.minX)),\(Int(screen.frame.minY)))")
        }

        if CommandLine.arguments.contains("--fix-screen-recording") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                FixScreenRecording.run()
            }
        }
        if CommandLine.arguments.contains("--probe-capture") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                CaptureProbe.run()
            }
        }
        if CommandLine.arguments.contains("--probe-windows") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                WindowProbe.run()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { controller.showSettings() }
        return true
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = Brand.menuBarImage(warning: false)
            button.toolTip = "\(Brand.name) — \(Brand.tagline)"
        }
        item.menu = makeMenu()
        statusItem = item

        Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.pollPermissionGrants()
            self.statusItem?.menu = self.makeMenu()
            self.updateStatusIcon()
        }
    }

    private func pollPermissionGrants() {
        let listen = Permissions.listenEventAllowed
        let screen = Permissions.screenCaptureAllowed
        if !didAutoRelaunch, !lastListen, listen {
            didAutoRelaunch = true
            PlyLog.write("Input Monitoring granted — relaunching for ⌘Tab tap")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                Self.relaunch()
            }
        } else if !didAutoRelaunch, !lastScreen, screen {
            didAutoRelaunch = true
            PlyLog.write("Screen Recording granted — relaunching so captures bind")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                Self.relaunch()
            }
        }
        lastListen = listen
        lastScreen = screen
    }

    private func updateStatusIcon() {
        let ok = controller.cmdTabReady
        statusItem?.button?.image = Brand.menuBarImage(warning: !ok)
        statusItem?.button?.toolTip = ok
            ? "\(Brand.name) — \(Brand.tagline)"
            : "\(Brand.name) — enable Input Monitoring for ⌘Tab"
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()

        let brand = NSMenuItem(
            title: "\(Brand.name)  ·  \(Brand.productLine)",
            action: nil,
            keyEquivalent: ""
        )
        brand.isEnabled = false
        menu.addItem(brand)

        let takeover = controller.settings.takeoverChord.display
        let fallback = controller.settings.fallbackChord.display
        if controller.cmdTabReady {
            menu.addItem(NSMenuItem(title: "Ready · \(takeover) switcher", action: nil, keyEquivalent: ""))
        } else {
            let fix = NSMenuItem(title: "Fix \(takeover) (Input Monitoring)…", action: #selector(fixCmdTab), keyEquivalent: "")
            fix.target = self
            menu.addItem(fix)
            menu.addItem(NSMenuItem(title: "\(fallback) still works as fallback", action: nil, keyEquivalent: ""))
        }

        menu.addItem(.separator())

        let test = NSMenuItem(title: "Test Switcher", action: #selector(testSwitcher), keyEquivalent: "t")
        test.target = self
        menu.addItem(test)

        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        let onboard = NSMenuItem(title: "Setup / Permissions…", action: #selector(openOnboarding), keyEquivalent: "")
        onboard.target = self
        menu.addItem(onboard)

        let site = NSMenuItem(title: "Product Page…", action: #selector(openSite), keyEquivalent: "")
        site.target = self
        menu.addItem(site)

        menu.addItem(.separator())

        let listen = NSMenuItem(title: "Open Input Monitoring…", action: #selector(openListen), keyEquivalent: "")
        listen.target = self
        menu.addItem(listen)

        let axTitle = Permissions.accessibilityTrusted ? "Accessibility: On" : "Fix Accessibility (focus)…"
        let ax = NSMenuItem(title: axTitle, action: Permissions.accessibilityTrusted ? nil : #selector(openAX), keyEquivalent: "")
        ax.target = self
        menu.addItem(ax)

        let scTitle = Permissions.screenCaptureAllowed
            ? "Screen Recording: On"
            : "Fix Screen Recording (previews)…"
        let sc = NSMenuItem(
            title: scTitle,
            action: Permissions.screenCaptureAllowed ? nil : #selector(openSC),
            keyEquivalent: ""
        )
        sc.target = self
        menu.addItem(sc)

        menu.addItem(.separator())

        let relaunch = NSMenuItem(title: "Relaunch Ply", action: #selector(relaunchClicked), keyEquivalent: "r")
        relaunch.target = self
        menu.addItem(relaunch)

        let login = NSMenuItem(
            title: LaunchAtLogin.isEnabled ? "Launch at Login: On" : "Launch at Login: Off",
            action: #selector(toggleLogin),
            keyEquivalent: ""
        )
        login.target = self
        menu.addItem(login)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit Ply", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        return menu
    }

    @objc private func testSwitcher() { controller.testSwitcher() }
    @objc private func openSettings() { controller.showSettings() }
    @objc private func openOnboarding() { controller.showOnboarding() }
    @objc private func fixCmdTab() { FixCmdTab.run(afterUpdate: CodeIdentity.buildChangedSinceBind) }
    @objc private func openAX() {
        FixAccessibility.run()
    }
    @objc private func openSC() { FixScreenRecording.run() }
    @objc private func openSite() { NSWorkspace.shared.open(Brand.siteURL) }
    @objc private func openListen() {
        Permissions.requestListenEvent()
        Permissions.openListenEventSettings()
    }
    @objc private func relaunchClicked() { Self.relaunch() }
    @objc private func toggleLogin() {
        LaunchAtLogin.toggle()
        statusItem?.menu = makeMenu()
    }

    static func relaunch() {
        let url = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
