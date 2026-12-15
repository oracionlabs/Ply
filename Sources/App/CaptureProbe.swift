import AppKit
import ScreenCaptureKit

enum CaptureProbe {
    static func run() {
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(
                    false,
                    onScreenWindowsOnly: true
                )
                guard let window = content.windows.first(where: { $0.isOnScreen && $0.frame.width > 100 }) else {
                    PlyLog.write("probe: no on-screen window to capture")
                    return
                }
                let filter = SCContentFilter(desktopIndependentWindow: window)
                let config = SCStreamConfiguration()
                config.width = 320
                config.height = 200
                config.showsCursor = false
                if #available(macOS 14.0, *) {
                    config.scalesToFit = true
                }
                let image = try await SCScreenshotManager.captureImage(
                    contentFilter: filter,
                    configuration: config
                )
                PlyLog.write("probe: capture OK \(image.width)x\(image.height) from “\(window.title ?? "?")”")
            } catch {
                PlyLog.write("probe: capture FAILED — \(error.localizedDescription)")
            }
        }
    }
}
