import AppKit
import Carbon

/// Text Input Source lookups must run on the main queue. The ⌘Tab event tap
/// does not, so hotkey code only reads this cache.
enum IMEKeyboardCache {
    private static let lock = NSLock()
    private static var cached = false
    private static var started = false
    private static var observer: NSObjectProtocol?
    private static var timer: Timer?

    static var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cached
    }

    static func start() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { start() }
            return
        }
        guard !started else { return }
        started = true
        refresh()
        observer = DistributedNotificationCenter.default.addObserver(
            forName: Notification.Name("com.apple.Carbon.TISNotifySelectedKeyboardInputSourceChanged"),
            object: nil,
            queue: .main
        ) { _ in
            refresh()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { _ in
            refresh()
        }
    }

    static func refresh() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { refresh() }
            return
        }
        let next = currentSourceIsIME()
        lock.lock()
        cached = next
        lock.unlock()
    }

    private static func currentSourceIsIME() -> Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return false }
        let ptr = TISGetInputSourceProperty(source, kTISPropertyInputSourceType)
        let type = ptr.map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String } ?? ""
        if type == (kTISTypeKeyboardInputMode as String) { return true }
        let idPtr = TISGetInputSourceProperty(source, kTISPropertyInputSourceID)
        let ident = idPtr.map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String } ?? ""
        let lower = ident.lowercased()
        return lower.contains("kotoeri")
            || lower.contains("japanese")
            || lower.contains("pinyin")
            || lower.contains("zhuyin")
            || lower.contains("hangul")
            || lower.contains("korean")
            || lower.contains("ime")
    }
}
