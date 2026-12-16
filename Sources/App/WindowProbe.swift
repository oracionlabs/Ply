import AppKit
import ApplicationServices
import CoreGraphics

enum WindowProbe {
    static func run() {
        let settings = SettingsStore()
        let windows = WindowCensus.enumerate(
            settings: settings,
            frontAppOnly: false,
            excludeBundleID: Bundle.main.bundleIdentifier ?? "com.oracionlabs.Ply",
            activeScreen: SwitcherPanel.activeScreen()
        )
        PlyLog.write("probe-windows: \(windows.count) census entries")
        for window in windows where BrowserProfile.isChromium(bundleID: window.bundleID) || window.appName.localizedCaseInsensitiveContains("Chrome") {
            var axID: CGWindowID = 0
            let ax = WindowCensus.resolveAXWindow(for: window)
            if let ax {
                _ = PlyAXUIElementGetWindow(ax, &axID)
            }
            let profile = BrowserProfile.name(from: window.title, bundleID: window.bundleID) ?? "default"
            PlyLog.write(
                "probe-windows chrome id=\(window.windowID) ax=\(axID) profile=\(profile) “\(window.title)” frame=\(Int(window.frame.width))x\(Int(window.frame.height))@\(Int(window.frame.minX)),\(Int(window.frame.minY))"
            )
        }
    }
}
