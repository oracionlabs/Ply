import AppKit

enum FixCmdTab {
    static func run() {
        Permissions.requestListenEvent()
        Permissions.requestAccessibility()
        Permissions.openListenEventSettings()

        let alert = NSAlert()
        alert.messageText = "Enable ⌘Tab takeover"
        alert.informativeText = """
        Native Command-Tab stays active until Input Monitoring is bound to this signed Ply build (same issue Screen Recording had).

        1. Privacy & Security → Input Monitoring
        2. Remove every Ply row (−)
        3. + add /Applications/Ply.app → turn ON
        4. Also turn on Accessibility for Ply (helps the key tap)
        5. Quit Ply, then open /Applications/Ply.app again

        Menu should say “⌘Tab takeover: On”. Then Command-Tab uses Ply, not the macOS strip.
        """
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
