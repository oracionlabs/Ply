import AppKit
import ApplicationServices
import CoreGraphics

@_silgen_name("_AXUIElementGetWindow")
func PlyAXUIElementGetWindow(_ element: AXUIElement, _ windowID: UnsafeMutablePointer<CGWindowID>) -> AXError

enum WindowCensus {
    private static let noisyBundlePrefixes = [
        "com.omnissa",
        "com.vmware.horizon",
        "com.vmware.rtav",
        "com.sshwing",
        "io.sshwing",
    ]

    static func enumerate(
        settings: SettingsStore,
        frontAppOnly: Bool,
        excludeBundleID: String,
        activeScreen: NSScreen
    ) -> [WindowModel] {
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let forceFrontApp = frontAppOnly || settings.defaultFilter == .frontApp
        // Display/Space session filters live in the switcher so [ and ] can widen the list.
        let displayOnly = false
        var results: [WindowModel] = []
        var seen = Set<CGWindowID>()

        // Include off-screen windows for other Spaces and Stage Manager.
        let includeOffscreen = settings.includeOtherSpaces || StageManager.isEnabled
        let options: CGWindowListOption = includeOffscreen
            ? [.excludeDesktopElements]
            : [.optionOnScreenOnly, .excludeDesktopElements]

        guard let info = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            PlyLog.write("census: nil window list")
            return []
        }

        let activeFrame = activeScreen.frame

        for entry in info {
            guard let windowID = uint32(entry[kCGWindowNumber as String]),
                  let pidValue = int32(entry[kCGWindowOwnerPID as String]),
                  let layer = intValue(entry[kCGWindowLayer as String]),
                  layer == 0
            else { continue }

            let pid = pid_t(pidValue)
            guard let app = NSRunningApplication(processIdentifier: pid) else { continue }
            if app.bundleIdentifier == excludeBundleID { continue }
            if app.activationPolicy != .regular { continue }
            if settings.isBlacklisted(bundleID: app.bundleIdentifier) { continue }
            if forceFrontApp, let frontPID, pid != frontPID { continue }

            let alpha = doubleValue(entry[kCGWindowAlpha as String]) ?? 1
            if alpha < 0.05 { continue }

            let frame = rect(from: entry[kCGWindowBounds as String] as? [String: Any])
            if frame.width < 80 || frame.height < 60 { continue }

            let onScreen: Bool = {
                if let n = entry[kCGWindowIsOnscreen as String] as? NSNumber { return n.boolValue }
                if let b = entry[kCGWindowIsOnscreen as String] as? Bool { return b }
                return SpaceSwitcher.isOnCurrentSpace(windowID)
            }()
            let spaceOff = windowID < 0x8000_0000 && !SpaceSwitcher.isOnCurrentSpace(windowID)
            let onOtherSpace = !onScreen || spaceOff
            if onOtherSpace && !includeOffscreen { continue }

            let parkedOffDisplay = !NSScreen.screens.contains { $0.frame.intersects(frame) }
            if displayOnly && onScreen && !parkedOffDisplay {
                let center = CGPoint(x: frame.midX, y: frame.midY)
                // CGWindow bounds are in Cocoa-ish global space with origin bottom-left.
                if !activeFrame.contains(center) && !activeFrame.intersects(frame) {
                    continue
                }
            }

            let rawTitle = (entry[kCGWindowName as String] as? String ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let owner = entry[kCGWindowOwnerName as String] as? String ?? app.localizedName ?? "App"
            if shouldSkip(title: rawTitle, owner: owner, frame: frame, bundleID: app.bundleIdentifier) {
                continue
            }

            let hidden = app.isHidden
            if hidden && !settings.includeHidden { continue }

            let ax = AXUIElementCreateApplication(pid)
            let axWindow = bestAXWindow(in: ax, windowID: windowID, matching: frame, title: rawTitle)
            let axTitle = axWindow.flatMap { axString($0, kAXTitleAttribute) } ?? ""
            let title: String = {
                if !rawTitle.isEmpty { return rawTitle }
                if !axTitle.isEmpty { return axTitle }
                return owner
            }()
            if let axWindow, let role = axString(axWindow, kAXRoleAttribute), role == kAXSheetRole {
                continue
            }

            let document = axWindow.flatMap { axDocument($0) }
            let profile = BrowserProfile.resolvedProfile(
                title: title,
                axTitle: axTitle,
                document: document,
                bundleID: app.bundleIdentifier,
                axWindow: axWindow,
                pid: pid
            )
            let fullscreen = axWindow.map { axBool($0, "AXFullScreen") } ?? false
            let model = WindowModel(
                windowID: windowID,
                pid: pid,
                bundleID: app.bundleIdentifier,
                appName: BrowserProfile.displayName(
                    appName: owner,
                    title: title,
                    bundleID: app.bundleIdentifier,
                    profile: profile
                ),
                title: title,
                frame: frame,
                minimized: false,
                hidden: hidden,
                onOtherSpace: onOtherSpace || fullscreen && !onScreen,
                fullscreen: fullscreen,
                profileName: profile,
                screenName: DisplayInfo.name(for: frame),
                axElement: axWindow
            )
            seen.insert(windowID)
            results.append(model)
        }

        // CG sometimes omits other-Space / Stage Manager windows; fill from AX.
        if includeOffscreen {
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
                if app.bundleIdentifier == excludeBundleID { continue }
                if settings.isBlacklisted(bundleID: app.bundleIdentifier) { continue }
                if forceFrontApp, let frontPID, app.processIdentifier != frontPID { continue }
                if isNoisy(bundleID: app.bundleIdentifier) { continue }
                if app.isHidden && !settings.includeHidden { continue }
                let axApp = AXUIElementCreateApplication(app.processIdentifier)
                for axWindow in axWindows(in: axApp) {
                    if isMinimized(axWindow) { continue }
                    var liveID: CGWindowID = 0
                    guard PlyAXUIElementGetWindow(axWindow, &liveID) == .success, liveID != 0 else { continue }
                    if seen.contains(liveID) { continue }
                    let title = axString(axWindow, kAXTitleAttribute) ?? app.localizedName ?? "Window"
                    let frame = axFrame(axWindow)
                    let owner = app.localizedName ?? "App"
                    if shouldSkip(title: title, owner: owner, frame: frame, bundleID: app.bundleIdentifier) { continue }
                    if let role = axString(axWindow, kAXRoleAttribute), role == kAXSheetRole { continue }
                    let profile = BrowserProfile.resolvedProfile(
                        title: title,
                        axTitle: title,
                        document: axDocument(axWindow),
                        bundleID: app.bundleIdentifier,
                        axWindow: axWindow,
                        pid: app.processIdentifier
                    )
                    let model = WindowModel(
                        windowID: liveID,
                        pid: app.processIdentifier,
                        bundleID: app.bundleIdentifier,
                        appName: BrowserProfile.displayName(
                            appName: owner,
                            title: title,
                            bundleID: app.bundleIdentifier,
                            profile: profile
                        ),
                        title: title,
                        frame: frame,
                        minimized: false,
                        hidden: app.isHidden,
                        onOtherSpace: !SpaceSwitcher.isOnCurrentSpace(liveID),
                        fullscreen: axBool(axWindow, "AXFullScreen"),
                        profileName: profile,
                        screenName: DisplayInfo.name(for: frame),
                        axElement: axWindow
                    )
                    seen.insert(liveID)
                    results.append(model)
                }
            }
        }

        if settings.includeMinimized {
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
                if app.bundleIdentifier == excludeBundleID { continue }
                if settings.isBlacklisted(bundleID: app.bundleIdentifier) { continue }
                if forceFrontApp, let frontPID, app.processIdentifier != frontPID { continue }
                if isNoisy(bundleID: app.bundleIdentifier) { continue }
                let axApp = AXUIElementCreateApplication(app.processIdentifier)
                for axWindow in axWindows(in: axApp) {
                    guard isMinimized(axWindow) else { continue }
                    let title = axString(axWindow, kAXTitleAttribute) ?? app.localizedName ?? "Window"
                    var liveID: CGWindowID = 0
                    let realID = PlyAXUIElementGetWindow(axWindow, &liveID) == .success && liveID != 0 ? liveID : 0
                    var hasher = Hasher()
                    hasher.combine(app.processIdentifier)
                    hasher.combine(title)
                    let synthetic = realID != 0
                        ? realID
                        : CGWindowID(0x8000_0000)
                            | CGWindowID(UInt32(bitPattern: Int32(hasher.finalize() & 0x7FFF_FFFF)))
                    if seen.contains(synthetic) { continue }
                    seen.insert(synthetic)
                    let owner = app.localizedName ?? "App"
                    let profile = BrowserProfile.resolvedProfile(
                        title: title,
                        axTitle: title,
                        document: axDocument(axWindow),
                        bundleID: app.bundleIdentifier,
                        axWindow: axWindow,
                        pid: app.processIdentifier
                    )
                    let model = WindowModel(
                        windowID: synthetic,
                        pid: app.processIdentifier,
                        bundleID: app.bundleIdentifier,
                        appName: BrowserProfile.displayName(
                            appName: owner,
                            title: title,
                            bundleID: app.bundleIdentifier,
                            profile: profile
                        ),
                        title: title,
                        frame: axFrame(axWindow),
                        minimized: true,
                        hidden: app.isHidden,
                        onOtherSpace: false,
                        fullscreen: false,
                        profileName: profile,
                        screenName: DisplayInfo.name(for: axFrame(axWindow)),
                        axElement: axWindow
                    )
                    results.append(model)
                }
            }
        }

        let beforeDedupe = results.count
        results = collapseNoisyApps(results)
        results = dedupe(results)
        results = nameMiniPlayers(results)
        results.removeAll { settings.isWindowHidden($0) }
        PlyLog.write(
            "census: \(results.count) (from \(beforeDedupe), spaces=\(settings.includeOtherSpaces) displayOnly=\(displayOnly) front=\(forceFrontApp))"
        )
        return results
    }

    private static func shouldSkip(title: String, owner: String, frame: CGRect, bundleID: String?) -> Bool {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("Item-0") || t == "Focus Proxy" { return true }
        if t.lowercased().contains("touch bar") { return true }
        // Menubar / HUD / tiny chrome that CG reports as layer 0.
        if frame.height > 0, frame.height < 48, frame.width < 900 { return true }
        // Full-width Chromium titlebar / PiP chrome reported as its own layer-0 window.
        if BrowserProfile.isChromium(bundleID: bundleID), frame.height > 0, frame.height < 80, frame.width >= 600 {
            return true
        }
        // Common off-Space parking / shadow window.
        if abs(frame.width - 500) < 1, abs(frame.height - 500) < 1, abs(frame.minX) < 1, abs(frame.minY - 580) < 1 {
            return true
        }
        if t.isEmpty && frame.width * frame.height < 180_000 {
            // Stage Manager keeps parked windows off the visible desktop; don't drop them for a blank title.
            if StageManager.isEnabled, !NSScreen.screens.contains(where: { $0.frame.intersects(frame) }) {
                return false
            }
            return true
        }
        if isNoisy(bundleID: bundleID), (t.isEmpty || t == owner), frame.width < 500 || frame.height < 350 {
            return true
        }
        return false
    }

    private static func isNoisy(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        let lower = bundleID.lowercased()
        return noisyBundlePrefixes.contains { lower.hasPrefix($0) }
            || lower.contains("horizon")
            || lower.contains("sshwing")
            || lower.contains("omnissa")
    }

    private static func collapseNoisyApps(_ windows: [WindowModel]) -> [WindowModel] {
        var kept: [WindowModel] = []
        var noisyByApp: [String: [WindowModel]] = [:]
        for window in windows {
            let key = window.bundleID ?? "pid:\(window.pid)"
            if isNoisy(bundleID: window.bundleID) {
                noisyByApp[key, default: []].append(window)
            } else {
                kept.append(window)
            }
        }
        for (_, group) in noisyByApp {
            let sorted = group.sorted {
                ($0.frame.width * $0.frame.height) > ($1.frame.width * $1.frame.height)
            }
            kept.append(contentsOf: sorted.prefix(2))
        }
        let order = Dictionary(uniqueKeysWithValues: windows.enumerated().map { ($0.element.windowID, $0.offset) })
        return kept.sorted { (order[$0.windowID] ?? 0) < (order[$1.windowID] ?? 0) }
    }

    /// Collapse CG twins (Chrome/Electron/etc. often emit 2+ layer-0 windows per tab).
    private static func dedupe(_ windows: [WindowModel]) -> [WindowModel] {
        var out: [WindowModel] = []
        for window in windows {
            if let idx = out.firstIndex(where: { isSameVisualWindow($0, window) }) {
                if prefer(window, over: out[idx]) {
                    out[idx] = window
                }
                continue
            }
            out.append(window)
        }
        return out
    }

    private static func isSameVisualWindow(_ a: WindowModel, _ b: WindowModel) -> Bool {
        guard a.pid == b.pid else { return false }
        if a.windowID == b.windowID { return true }

        let ta = normalizedTitle(a.title, appName: a.appName)
        let tb = normalizedTitle(b.title, appName: b.appName)
        // Chrome emits a short overlay/titlebar CG window for the same real window.
        if framesOverlap(a.frame, b.frame), min(a.frame.height, b.frame.height) < 180 {
            return true
        }

        let profileA = a.profileName ?? BrowserProfile.name(from: a.title, bundleID: a.bundleID)
        let profileB = b.profileName ?? BrowserProfile.name(from: b.title, bundleID: b.bundleID)
        if profileA != profileB { return false }

        let aGeneric = ta.isEmpty || ta == normalizedTitle(a.appName, appName: "")
        let bGeneric = tb.isEmpty || tb == normalizedTitle(b.appName, appName: "")
        let distinctAX: Bool = {
            guard let axA = a.axElement, let axB = b.axElement else { return false }
            return !CFEqual(axA, axB)
        }()

        // Two real AX windows are different Chrome/profile windows, even if both say “New Tab”.
        if distinctAX, !aGeneric, !bGeneric { return false }
        // Mini players and secondary palettes overlap the main window without being CG twins.
        if distinctAX, !similarSize(a.frame, b.frame) { return false }

        // Same title is not enough on its own: profiles can share a tab title.
        if !ta.isEmpty, ta == tb, framesLikelySameWindow(a.frame, b.frame), (aGeneric || bGeneric || !distinctAX) {
            // If AX says they are different real windows, keep both.
            if distinctAX { return false }
            return true
        }

        // Overlapping frames: untitled twin, or app-name placeholder next to the real title.
        // Different-sized palettes (Music mini player) overlap the main window without being twins.
        if framesOverlap(a.frame, b.frame) {
            if (aGeneric || bGeneric), similarSize(a.frame, b.frame) { return true }
            if similarSize(a.frame, b.frame), !distinctAX { return true }
        }

        // Minimized synthetic vs live CG entry for the same title.
        if a.minimized != b.minimized, !ta.isEmpty, ta == tb { return true }

        return false
    }

    private static func prefer(_ a: WindowModel, over b: WindowModel) -> Bool {
        // Prefer real on-screen captures over minimized placeholders.
        if a.minimized != b.minimized { return !a.minimized }
        if a.onOtherSpace != b.onOtherSpace { return !a.onOtherSpace }

        let ta = normalizedTitle(a.title, appName: a.appName)
        let tb = normalizedTitle(b.title, appName: b.appName)
        let aGeneric = ta.isEmpty || ta == normalizedTitle(a.appName, appName: "")
        let bGeneric = tb.isEmpty || tb == normalizedTitle(b.appName, appName: "")
        if aGeneric != bGeneric { return !aGeneric }

        let areaA = a.frame.width * a.frame.height
        let areaB = b.frame.width * b.frame.height
        if abs(areaA - areaB) > 4_000 { return areaA > areaB }

        // Keep the first (frontmost / MRU) entry we already have.
        return false
    }

    private static func normalizedTitle(_ title: String, appName: String) -> String {
        var t = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if t.isEmpty { return "" }
        let app = appName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let owner = app.components(separatedBy: " · ").first ?? app
        if !app.isEmpty, t == app { return "" }
        if !owner.isEmpty, t == owner { return "" }
        // Strip common “ - AppName” suffixes so “Report - Chrome” ≈ “Report”.
        if !owner.isEmpty, t.hasSuffix(" - \(owner)") {
            t = String(t.dropLast(owner.count + 3)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return t
    }

    private static func framesOverlap(_ a: CGRect, _ b: CGRect) -> Bool {
        if a.isEmpty || b.isEmpty { return false }
        let inter = a.intersection(b)
        guard !inter.isNull, inter.width > 0, inter.height > 0 else { return false }
        let interArea = inter.width * inter.height
        let minArea = min(a.width * a.height, b.width * b.height)
        guard minArea > 1 else { return false }
        return interArea / minArea >= 0.55
    }

    private static func similarSize(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.width - b.width) <= 24 && abs(a.height - b.height) <= 24
    }

    private static func framesLikelySameWindow(_ a: CGRect, _ b: CGRect) -> Bool {
        if a.isEmpty || b.isEmpty { return true }
        if framesOverlap(a, b) { return true }
        return similarSize(a, b)
            && abs(a.minX - b.minX) <= 24
            && abs(a.minY - b.minY) <= 24
    }

    private static func nameMiniPlayers(_ windows: [WindowModel]) -> [WindowModel] {
        let music = windows.filter { ($0.bundleID ?? "") == "com.apple.Music" || $0.appName.caseInsensitiveCompare("Music") == .orderedSame }
        guard music.count >= 2 else { return windows }
        let largest = music.max { ($0.frame.width * $0.frame.height) < ($1.frame.width * $1.frame.height) }
        guard let largest else { return windows }
        return windows.map { window in
            guard music.contains(where: { $0.windowID == window.windowID && $0.pid == window.pid }) else { return window }
            if window.windowID == largest.windowID { return window }
            let title = window.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty || title.caseInsensitiveCompare("Music") == .orderedSame {
                return window.withTitle(L10n.t("Mini Player"))
            }
            return window
        }
    }

    static func resolveAXWindow(for window: WindowModel) -> AXUIElement? {
        if let existing = window.axElement {
            var liveID: CGWindowID = 0
            if PlyAXUIElementGetWindow(existing, &liveID) == .success, liveID == window.windowID {
                return existing
            }
        }
        let app = AXUIElementCreateApplication(window.pid)
        return bestAXWindow(
            in: app,
            windowID: window.windowID,
            matching: window.frame,
            title: window.title
        )
    }

    private static func uint32(_ value: Any?) -> UInt32? {
        if let n = value as? NSNumber { return n.uint32Value }
        if let u = value as? UInt32 { return u }
        if let i = value as? Int { return UInt32(i) }
        return nil
    }

    private static func int32(_ value: Any?) -> Int32? {
        if let n = value as? NSNumber { return n.int32Value }
        if let i = value as? Int32 { return i }
        if let i = value as? Int { return Int32(i) }
        return nil
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let n = value as? NSNumber { return n.intValue }
        if let i = value as? Int { return i }
        return nil
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        if let n = value as? NSNumber { return n.doubleValue }
        if let d = value as? Double { return d }
        return nil
    }

    private static func rect(from dict: [String: Any]?) -> CGRect {
        guard let dict else { return .zero }
        return CGRect(
            x: doubleValue(dict["X"]) ?? 0,
            y: doubleValue(dict["Y"]) ?? 0,
            width: doubleValue(dict["Width"]) ?? 0,
            height: doubleValue(dict["Height"]) ?? 0
        )
    }

    private static func axWindows(in app: AXUIElement) -> [AXUIElement] {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement]
        else { return [] }
        return windows
    }

    private static func bestAXWindow(
        in app: AXUIElement,
        windowID: CGWindowID,
        matching frame: CGRect,
        title: String
    ) -> AXUIElement? {
        let windows = axWindows(in: app)
        guard !windows.isEmpty else { return nil }

        for window in windows {
            var axID: CGWindowID = 0
            if PlyAXUIElementGetWindow(window, &axID) == .success, axID == windowID {
                return window
            }
        }

        if !frame.isEmpty {
            let framed = windows.filter { framesLikelySameWindow(axFrame($0), frame) && similarSize(axFrame($0), frame) }
            if framed.count == 1 { return framed[0] }
            if !title.isEmpty, let match = framed.first(where: { axString($0, kAXTitleAttribute) == title }) {
                return match
            }
        }

        if !title.isEmpty {
            let titled = windows.filter { axString($0, kAXTitleAttribute) == title }
            if titled.count == 1 { return titled[0] }
        }

        // Only fall back when the app truly has a single window of this size.
        if windows.count == 1, similarSize(axFrame(windows[0]), frame) || frame.isEmpty {
            return windows[0]
        }
        return nil
    }

    private static func axFrame(_ element: AXUIElement) -> CGRect {
        var posRef: AnyObject?
        var sizeRef: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef
        else { return .zero }
        var point = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(unsafeBitCast(posRef, to: AXValue.self), .cgPoint, &point)
        AXValueGetValue(unsafeBitCast(sizeRef, to: AXValue.self), .cgSize, &size)
        return CGRect(origin: point, size: size)
    }

    private static func axBool(_ element: AXUIElement, _ attribute: String) -> Bool {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return false
        }
        return (value as? Bool) ?? (value as? NSNumber)?.boolValue ?? false
    }

    private static func isMinimized(_ element: AXUIElement) -> Bool {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXMinimizedAttribute as CFString, &value) == .success,
              let number = value as? NSNumber
        else { return false }
        return number.boolValue
    }

    private static func axDocument(_ element: AXUIElement) -> String? {
        if let text = axString(element, kAXDocumentAttribute), !text.isEmpty { return text }
        var value: AnyObject?
        if AXUIElementCopyAttributeValue(element, kAXDocumentAttribute as CFString, &value) == .success {
            if let url = value as? URL { return url.path }
            if let url = value as? NSURL { return url.path }
        }
        return axString(element, "AXFilename")
    }

    private static func axString(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }
}

enum StageManager {
    static var isEnabled: Bool {
        let defaults = UserDefaults(suiteName: "com.apple.WindowManager")
        if defaults?.object(forKey: "GloballyEnabled") != nil {
            return defaults?.bool(forKey: "GloballyEnabled") ?? false
        }
        if defaults?.object(forKey: "StageManagerEnabled") != nil {
            return defaults?.bool(forKey: "StageManagerEnabled") ?? false
        }
        return false
    }
}
