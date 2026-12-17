import AppKit
import ApplicationServices
import Darwin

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
        if let ax = WindowCensus.resolveAXWindow(for: window) {
            let appEl = AXUIElementCreateApplication(window.pid)
            AXUIElementSetAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, ax)
            AXUIElementPerformAction(ax, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(ax, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(ax, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(appEl, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            return
        }
        if raiseWithoutAX(window) { return }
        PlyLog.write("raise missed AX for \(window.appName) id=\(window.windowID)")
    }

    /// Music publishes no AX windows, so front the chosen CG window another way.
    private static func raiseWithoutAX(_ window: WindowModel) -> Bool {
        NSRunningApplication(processIdentifier: window.pid)?.activate()
        frontProcess(pid: window.pid, windowID: window.windowID)
        if (window.bundleID ?? "") == "com.apple.Music" {
            return raiseMusicWindow(window)
        }
        return NSWorkspace.shared.frontmostApplication?.processIdentifier == window.pid
    }

    private static func raiseMusicWindow(_ window: WindowModel) -> Bool {
        let windowID = window.windowID
        guard musicAutomationAllowed(ask: false) else {
            PlyLog.write("Music raise needs Automation permission id=\(windowID)")
            return NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.Music"
        }
        let frame = window.frame
        let source = """
        tell application "Music"
          set targetWindow to missing value
          repeat with w in windows
            set b to bounds of w
            set leftEdge to item 1 of b
            set topEdge to item 2 of b
            set winWidth to (item 3 of b) - leftEdge
            set winHeight to (item 4 of b) - topEdge
            if (leftEdge - \(Int(frame.minX.rounded()))) is less than or equal to 8 and (leftEdge - \(Int(frame.minX.rounded()))) is greater than or equal to -8 then
              if (topEdge - \(Int(frame.minY.rounded()))) is less than or equal to 8 and (topEdge - \(Int(frame.minY.rounded()))) is greater than or equal to -8 then
                if (winWidth - \(Int(frame.width.rounded()))) is less than or equal to 8 and (winWidth - \(Int(frame.width.rounded()))) is greater than or equal to -8 then
                  if (winHeight - \(Int(frame.height.rounded()))) is less than or equal to 8 and (winHeight - \(Int(frame.height.rounded()))) is greater than or equal to -8 then
                    set targetWindow to w
                  end if
                end if
              end if
            end if
          end repeat
          if targetWindow is not missing value then
            set visible of targetWindow to true
          end if
          activate
        end tell
        """
        var error: NSDictionary?
        let script = NSAppleScript(source: source)
        _ = script?.executeAndReturnError(&error)
        if let error {
            PlyLog.write("Music raise script failed id=\(windowID) \(error)")
            return false
        }
        return true
    }

    static func musicAutomationAllowed(ask: Bool) -> Bool {
        var target = AEAddressDesc()
        let bundle = "com.apple.Music"
        let created = bundle.withCString { ptr -> OSErr in
            AECreateDesc(DescType(typeApplicationBundleID), ptr, bundle.utf8.count, &target)
        }
        guard created == noErr else { return false }
        defer { AEDisposeDesc(&target) }
        let status = AEDeterminePermissionToAutomateTarget(&target, typeWildCard, typeWildCard, ask)
        return status == noErr
    }

    private static func frontProcess(pid: pid_t, windowID: CGWindowID) {
        var psn = ProcessSerialNumber()
        typealias GetPSN = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
        guard let getSym = dlsym(dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY), "GetProcessForPID") else { return }
        guard unsafeBitCast(getSym, to: GetPSN.self)(pid, &psn) == noErr else { return }
        guard let sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let frontSym = dlsym(sky, "SLPSSetFrontProcessWithOptions")
        else { return }
        typealias Front = @convention(c) (UnsafePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> OSStatus
        _ = unsafeBitCast(frontSym, to: Front.self)(&psn, windowID, 0x200)
        guard let postSym = dlsym(sky, "SLPSPostEventRecordTo") else { return }
        typealias Post = @convention(c) (UnsafePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> OSStatus
        let post = unsafeBitCast(postSym, to: Post.self)
        var bytes = [UInt8](repeating: 0, count: 0xf8)
        bytes[0x04] = 0xf8
        bytes[0x3a] = 0x10
        var wid = windowID
        withUnsafeBytes(of: &wid) { raw in
            for (i, b) in raw.enumerated() { bytes[0x3c + i] = b }
        }
        bytes[0x08] = 0x01
        _ = bytes.withUnsafeMutableBufferPointer { post(&psn, $0.baseAddress!) }
        bytes[0x08] = 0x02
        _ = bytes.withUnsafeMutableBufferPointer { post(&psn, $0.baseAddress!) }
    }
}
