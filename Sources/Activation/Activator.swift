import AppKit
import ApplicationServices

enum Activator {
    static func focus(_ window: WindowModel) {
        PlyLog.write("focus → \(window.appName) “\(window.title)”")

        if let app = NSRunningApplication(processIdentifier: window.pid), app.isHidden {
            app.unhide()
        }
        if window.minimized { deminimize(window) }
        raise(window)

        guard let app = NSRunningApplication(processIdentifier: window.pid) else { return }
        if !app.activate() {
            DispatchQueue.main.async {
                _ = app.activate()
                raise(window)
            }
        } else {
            DispatchQueue.main.async { raise(window) }
        }
    }

    static func peek(_ window: WindowModel) {
        guard Permissions.accessibilityTrusted else { return }
        if window.minimized { return }
        raise(window)
    }

    static func minimize(_ window: WindowModel) {
        guard let ax = window.axElement else { return }
        AXUIElementSetAttributeValue(ax, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
    }

    static func deminimize(_ window: WindowModel) {
        guard let ax = window.axElement else { return }
        AXUIElementSetAttributeValue(ax, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
    }

    static func zoom(_ window: WindowModel) {
        guard let ax = window.axElement else { return }
        var button: AnyObject?
        if AXUIElementCopyAttributeValue(ax, kAXZoomButtonAttribute as CFString, &button) == .success,
           CFGetTypeID(button as CFTypeRef) == AXUIElementGetTypeID() {
            AXUIElementPerformAction(unsafeBitCast(button, to: AXUIElement.self), kAXPressAction as CFString)
            return
        }
        // Fallback: toggle full-screen-ish via AXZoom
        AXUIElementSetAttributeValue(ax, "AXFullScreen" as CFString, kCFBooleanTrue)
    }

    static func hideApp(_ window: WindowModel) {
        NSRunningApplication(processIdentifier: window.pid)?.hide()
    }

    static func quitApp(_ window: WindowModel) {
        guard window.bundleID != Bundle.main.bundleIdentifier else { return }
        NSRunningApplication(processIdentifier: window.pid)?.terminate()
    }

    static func close(_ window: WindowModel) {
        guard let ax = window.axElement else { return }
        var button: AnyObject?
        if AXUIElementCopyAttributeValue(ax, kAXCloseButtonAttribute as CFString, &button) == .success,
           CFGetTypeID(button as CFTypeRef) == AXUIElementGetTypeID() {
            AXUIElementPerformAction(unsafeBitCast(button, to: AXUIElement.self), kAXPressAction as CFString)
            return
        }
        AXUIElementSetAttributeValue(
            AXUIElementCreateApplication(window.pid),
            kAXFocusedWindowAttribute as CFString,
            ax
        )
        // Last resort: Cmd+W via ignored — skip to avoid typing into wrong app.
    }

    private static func raise(_ window: WindowModel) {
        guard let ax = window.axElement else { return }
        AXUIElementPerformAction(ax, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(ax, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(ax, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        let appEl = AXUIElementCreateApplication(window.pid)
        AXUIElementSetAttributeValue(appEl, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }
}
