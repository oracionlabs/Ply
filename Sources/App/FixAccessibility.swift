import AppKit

enum FixAccessibility {
    static func run() {
        Permissions.requestAccessibility()
        Permissions.openAccessibilitySettings()

        let alert = NSAlert()
        alert.messageText = "Enable Accessibility to switch windows"
        alert.informativeText = """
        ⌘Tab can show Ply, but focusing a window needs Accessibility.

        1. Privacy & Security → Accessibility
        2. Remove old Ply rows, then + add /Applications/Ply.app → ON
        3. Relaunch Ply

        Required for dual-monitor setups so the chosen window actually comes forward.
        """
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
