import AppKit

enum FixCmdTab {
    static func run(afterUpdate: Bool = false) {
        Permissions.requestListenEvent()
        Permissions.requestAccessibility()
        Permissions.openListenEventSettings()

        let alert = NSAlert()
        alert.messageText = afterUpdate ? L10n.t("Re-bind ⌘Tab after this update") : L10n.t("Enable ⌘Tab takeover")
        if afterUpdate {
            alert.informativeText = L10n.t("This Ply build is new, so macOS may still show Input Monitoring as on while ⌘Tab stays with the system switcher.\n\n1. Privacy & Security → Input Monitoring\n2. Turn Ply OFF, then ON again\n3. If ⌘Tab still uses the macOS strip: remove Ply (−), + add /Applications/Ply.app, turn ON\n4. Confirm Accessibility is on for Ply\n5. Quit Ply, then open /Applications/Ply.app again\n\n⌥Tab keeps working while you do this.")
        } else {
            alert.informativeText = L10n.t("Native Command-Tab stays active until Input Monitoring is bound to this signed Ply build (same issue Screen Recording had).\n\n1. Privacy & Security → Input Monitoring\n2. Remove every Ply row (−)\n3. + add /Applications/Ply.app → turn ON\n4. Also turn on Accessibility for Ply (helps the key tap)\n5. Quit Ply, then open /Applications/Ply.app again\n\nMenu should say “Ready · ⌘Tab switcher”. Then Command-Tab uses Ply, not the macOS strip.")
        }
        alert.alertStyle = .informational
        alert.addButton(withTitle: L10n.t("OK"))
        alert.runModal()
    }
}
