import AppKit

enum FixAccessibility {
    static func run() {
        Permissions.requestAccessibility()
        Permissions.openAccessibilitySettings()

        let alert = NSAlert()
        alert.messageText = L10n.t("Enable Accessibility to switch windows")
        alert.informativeText = L10n.t("⌘Tab can show Ply, but focusing a window needs Accessibility.\n\n1. Privacy & Security → Accessibility\n2. Remove old Ply rows, then + add /Applications/Ply.app → ON\n3. Relaunch Ply\n\nRequired for dual-monitor setups so the chosen window actually comes forward.")
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.t("OK"))
        alert.runModal()
    }
}
