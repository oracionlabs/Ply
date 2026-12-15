import AppKit
import ApplicationServices
import CoreGraphics

/// Most-recently-focused window order (AltTab-style). Index 0 = current.
final class WindowHistory {
    static let shared = WindowHistory()

    /// Most recent first.
    private var order: [CGWindowID] = []
    private var observer: NSObjectProtocol?
    private let limit = 64

    private init() {}

    func start() {
        guard observer == nil else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            // Ignore Ply itself — accessory activations shouldn't scramble history.
            if app.bundleIdentifier == Bundle.main.bundleIdentifier { return }
            self?.recordFrontmostWindow(of: app)
        }
        // Seed with whatever is front now.
        if let app = NSWorkspace.shared.frontmostApplication {
            recordFrontmostWindow(of: app)
        }
        PlyLog.write("window history tracking on")
    }

    func stop() {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        observer = nil
    }

    func record(_ window: WindowModel) {
        bump(window.windowID)
    }

    func record(windowID: CGWindowID) {
        guard windowID != 0 else { return }
        bump(windowID)
    }

    /// Put the live frontmost window at the head, then order the rest by history.
    func ranked(_ windows: [WindowModel]) -> [WindowModel] {
        guard !windows.isEmpty else { return windows }

        if let front = Self.frontmost(in: windows) {
            bump(front.windowID)
        }

        prune(keeping: Set(windows.map(\.windowID)))

        var remaining = Dictionary(uniqueKeysWithValues: windows.map { ($0.windowID, $0) })
        var ranked: [WindowModel] = []
        for id in order {
            if let window = remaining.removeValue(forKey: id) {
                ranked.append(window)
            }
        }
        // Preserve CG z-order for anything never seen in history.
        for window in windows where remaining[window.windowID] != nil {
            ranked.append(window)
            remaining.removeValue(forKey: window.windowID)
        }
        return ranked
    }

    // MARK: - Private

    private func bump(_ id: CGWindowID) {
        guard id != 0 else { return }
        order.removeAll { $0 == id }
        order.insert(id, at: 0)
        if order.count > limit {
            order = Array(order.prefix(limit))
        }
    }

    private func prune(keeping ids: Set<CGWindowID>) {
        order.removeAll { !ids.contains($0) }
    }

    private func recordFrontmostWindow(of app: NSRunningApplication) {
        let pid = app.processIdentifier
        if let id = Self.cgFrontWindowID(pid: pid) {
            bump(id)
            return
        }
        if let id = Self.axFocusedWindowID(pid: pid) {
            bump(id)
        }
    }

    private static func frontmost(in windows: [WindowModel]) -> WindowModel? {
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if let frontPID, let id = cgFrontWindowID(pid: frontPID),
           let match = windows.first(where: { $0.windowID == id }) {
            return match
        }
        if let frontPID, let match = windows.first(where: { $0.pid == frontPID && !$0.minimized }) {
            return match
        }
        return windows.first
    }

    private static func cgFrontWindowID(pid: pid_t) -> CGWindowID? {
        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]]
        else { return nil }

        for entry in info {
            let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue ?? -1
            guard layer == 0 else { continue }
            let owner = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
            guard owner == pid else { continue }
            if let n = entry[kCGWindowNumber as String] as? NSNumber {
                return n.uint32Value
            }
        }
        return nil
    }

    /// Best-effort: match AX focused window title/bounds against CG list.
    private static func axFocusedWindowID(pid: pid_t) -> CGWindowID? {
        let app = AXUIElementCreateApplication(pid)
        var focused: AnyObject?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &focused) == .success,
              let focused,
              CFGetTypeID(focused as CFTypeRef) == AXUIElementGetTypeID()
        else { return cgFrontWindowID(pid: pid) }

        let ax = unsafeBitCast(focused, to: AXUIElement.self)
        var titleRef: AnyObject?
        let title: String?
        if AXUIElementCopyAttributeValue(ax, kAXTitleAttribute as CFString, &titleRef) == .success {
            title = titleRef as? String
        } else {
            title = nil
        }

        guard let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]]
        else { return nil }

        var fallback: CGWindowID?
        for entry in info {
            let layer = (entry[kCGWindowLayer as String] as? NSNumber)?.intValue ?? -1
            guard layer == 0 else { continue }
            let owner = (entry[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
            guard owner == pid else { continue }
            let id = (entry[kCGWindowNumber as String] as? NSNumber)?.uint32Value
            guard let id else { continue }
            if fallback == nil { fallback = id }
            let name = entry[kCGWindowName as String] as? String
            if let title, !title.isEmpty, name == title {
                return id
            }
        }
        return fallback
    }
}
