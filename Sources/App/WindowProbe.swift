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
        for window in windows {
            PlyLog.write(
                "probe-windows window id=\(window.windowID) app=\(window.appName) space=\(window.onOtherSpace) full=\(window.fullscreen) screen=\(window.screenName ?? "-") “\(window.title)”"
            )
        }
        for window in windows where BrowserProfile.isSafari(bundleID: window.bundleID) {
            let names = SafariProfiles.profileNames(pid: window.pid).joined(separator: ",")
            PlyLog.write(
                "probe-safari id=\(window.windowID) profile=\(window.profileName ?? "-") app=\(window.appName) names=\(names) min=\(window.minimized) space=\(window.onOtherSpace) “\(window.title)”"
            )
        }
        for window in windows where (window.bundleID ?? "").localizedCaseInsensitiveContains("music")
            || window.appName.localizedCaseInsensitiveContains("Music") {
            var axID: CGWindowID = 0
            if let ax = WindowCensus.resolveAXWindow(for: window) {
                _ = PlyAXUIElementGetWindow(ax, &axID)
            }
            PlyLog.write(
                "probe-music id=\(window.windowID) ax=\(axID) min=\(window.minimized) space=\(window.onOtherSpace) “\(window.title)” frame=\(Int(window.frame.width))x\(Int(window.frame.height))@\(Int(window.frame.minX)),\(Int(window.frame.minY))"
            )
        }
        for window in windows where BrowserProfile.isChromium(bundleID: window.bundleID) || window.appName.localizedCaseInsensitiveContains("Chrome") {
            var axID: CGWindowID = 0
            let ax = WindowCensus.resolveAXWindow(for: window)
            if let ax {
                _ = PlyAXUIElementGetWindow(ax, &axID)
            }
            let profile = window.profileName ?? "default"
            PlyLog.write(
                "probe-windows chrome id=\(window.windowID) ax=\(axID) app=\(window.appName) profile=\(profile) “\(window.title)” frame=\(Int(window.frame.width))x\(Int(window.frame.height))@\(Int(window.frame.minX)),\(Int(window.frame.minY))"
            )
        }
    }
}
