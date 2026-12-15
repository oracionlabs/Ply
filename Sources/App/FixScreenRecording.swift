import AppKit

enum FixScreenRecording {
    /// Settings / menu only — never call from the ⌘Tab capture path.
    static func run() {
        Permissions.requestScreenCapture()
        Permissions.openScreenCaptureSettings()
        PlyLog.write("opened Screen Recording settings — enable Ply, then wait for auto-relaunch")
    }
}
