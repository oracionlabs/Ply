import AppKit

enum PlyRuntime {
    static let delegate = AppDelegate()
}

let app = NSApplication.shared
app.delegate = PlyRuntime.delegate
app.setActivationPolicy(.accessory)
app.run()
