import AppKit

enum FixCmdTab {
    static func run(afterUpdate: Bool = false) {
        Permissions.requestListenEvent()
        Permissions.requestAccessibility()
        Permissions.openListenEventSettings()

        let alert = NSAlert()
        alert.messageText = afterUpdate ? "Re-bind ⌘Tab after this update" : "Enable ⌘Tab takeover"
        if afterUpdate {
            alert.informativeText = """
            This Ply build is new, so macOS may still show Input Monitoring as on while ⌘Tab stays with the system switcher.

            1. Privacy & Security → Input Monitoring
            2. Turn Ply OFF, then ON again
            3. If ⌘Tab still uses the macOS strip: remove Ply (−), + add /Applications/Ply.app, turn ON
            4. Confirm Accessibility is on for Ply
            5. Quit Ply, then open /Applications/Ply.app again

            ⌥Tab keeps working while you do this.
            """
        } else {
            alert.informativeText = """
            Native Command-Tab stays active until Input Monitoring is bound to this signed Ply build (same issue Screen Recording had).

            1. Privacy & Security → Input Monitoring
            2. Remove every Ply row (−)
            3. + add /Applications/Ply.app → turn ON
            4. Also turn on Accessibility for Ply (helps the key tap)
            5. Quit Ply, then open /Applications/Ply.app again

            Menu should say “Ready · ⌘Tab replaces macOS switcher”. Then Command-Tab uses Ply, not the macOS strip.
            """
        }
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
