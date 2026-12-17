import AppKit
import ApplicationServices

enum Activator {
    static func focus(_ window: WindowModel) {
        PlyLog.write("focus → \(window.appName) “\(window.title)” id=\(window.windowID)")

        if let app = NSRunningApplication(processIdentifier: window.pid), app.isHidden {
            app.unhide()
        }
        if window.minimized { deminimize(window) }
        if window.onOtherSpace || window.fullscreen {
            deminimize(window)
            SpaceSwitcher.moveToSpace(of: window)
        }

        guard let app = NSRunningApplication(processIdentifier: window.pid) else {
            raise(window)
            return
        }

        // Activate first: Chromium otherwise restores the already-open window.
        _ = app.activate()
        raise(window)
        DispatchQueue.main.async {
            _ = app.activate()
            raise(window)
        }
        let delays: [Double] = (window.onOtherSpace || window.fullscreen) ? [0.05, 0.16, 0.35, 0.55, 0.8] : [0.05, 0.16]
        for delay in delays {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                if window.onOtherSpace || window.fullscreen {
                    SpaceSwitcher.moveToSpace(of: window)
                }
                _ = app.activate()
                raise(window)
            }
        }
    }

    static func peek(_ window: WindowModel, switchSpace: Bool = true) {
        guard Permissions.accessibilityTrusted else { return }
        if window.minimized {
            deminimize(window)
        }
        if switchSpace, window.onOtherSpace || window.fullscreen || !SpaceSwitcher.isOnCurrentSpace(window.windowID) {
            SpaceSwitcher.moveToSpace(of: window)
        }
        raise(window)
    }

    static func minimize(_ window: WindowModel) {
        guard let ax = WindowCensus.resolveAXWindow(for: window) else { return }
        AXUIElementSetAttributeValue(ax, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
    }

    static func deminimize(_ window: WindowModel) {
        guard let ax = WindowCensus.resolveAXWindow(for: window) else { return }
        AXUIElementSetAttributeValue(ax, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
    }

    static func zoom(_ window: WindowModel) {
        toggleFullscreen(window)
    }

    static func toggleFullscreen(_ window: WindowModel) {
        guard let ax = WindowCensus.resolveAXWindow(for: window) else { return }
        var current: AnyObject?
        let isFull: Bool = {
            guard AXUIElementCopyAttributeValue(ax, "AXFullScreen" as CFString, &current) == .success else {
                return false
            }
            return (current as? Bool) ?? (current as? NSNumber)?.boolValue ?? false
        }()
        let next: CFBoolean = isFull ? kCFBooleanFalse : kCFBooleanTrue
        if AXUIElementSetAttributeValue(ax, "AXFullScreen" as CFString, next) == .success {
            return
        }
        var button: AnyObject?
        if AXUIElementCopyAttributeValue(ax, kAXZoomButtonAttribute as CFString, &button) == .success,
           CFGetTypeID(button as CFTypeRef) == AXUIElementGetTypeID() {
            AXUIElementPerformAction(unsafeBitCast(button, to: AXUIElement.self), kAXPressAction as CFString)
        }
    }

    static func hideApp(_ window: WindowModel) {
        NSRunningApplication(processIdentifier: window.pid)?.hide()
    }

    static func quitApp(_ window: WindowModel) {
        guard window.bundleID != Bundle.main.bundleIdentifier else { return }
        NSRunningApplication(processIdentifier: window.pid)?.terminate()
    }

    static func close(_ window: WindowModel) {
        guard let ax = WindowCensus.resolveAXWindow(for: window) else { return }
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
    }

    private static func raise(_ window: WindowModel) {
        guard let ax = WindowCensus.resolveAXWindow(for: window) else {
            PlyLog.write("raise missed AX for \(window.appName) id=\(window.windowID)")
            return
        }
        let appEl = AXUIElementCreateApplication(window.pid)
        AXUIElementSetAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, ax)
        AXUIElementPerformAction(ax, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(ax, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(ax, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(appEl, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }
}
