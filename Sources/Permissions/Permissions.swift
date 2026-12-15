import AppKit
import ApplicationServices
import CoreGraphics

enum Permissions {
    static var accessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Input Monitoring — required to intercept ⌘Tab via CGEvent tap.
    static var listenEventAllowed: Bool {
        CGPreflightListenEventAccess()
    }

    static var screenCaptureAllowed: Bool {
        CGPreflightScreenCaptureAccess()
    }

    /// Hotkey works with Input Monitoring. Accessibility improves per-window focus.
    static var canInstallTap: Bool {
        listenEventAllowed || accessibilityTrusted
    }

    static func requestAccessibility() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func requestListenEvent() {
        _ = CGRequestListenEventAccess()
    }

    static func requestScreenCapture() {
        _ = CGRequestScreenCaptureAccess()
    }

    static func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    static func openListenEventSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
    }

    static func openScreenCaptureSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
    }

    private static func open(_ urlString: String) {
        guard let url = URL(string: urlString) else { return }
        NSWorkspace.shared.open(url)
    }
}
