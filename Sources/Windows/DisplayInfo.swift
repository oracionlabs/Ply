import AppKit
import CoreGraphics

enum DisplayInfo {
    static func name(for frame: CGRect) -> String? {
        guard !frame.isEmpty else { return nil }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let screen = NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) }
            ?? NSScreen.screens.first { $0.frame.intersects(frame) }
        return screen?.localizedName
    }

    static func switcherTitle(for window: WindowModel, among windows: [WindowModel]) -> String {
        let base = window.title.isEmpty ? window.appName : window.title
        let twins = windows.filter {
            $0.appName == window.appName && $0.title == window.title
        }
        guard twins.count > 1 else {
            if NSScreen.screens.count > 1, let screen = window.screenName, !screen.isEmpty {
                return "\(base) · \(screen)"
            }
            return base
        }
        var parts = [base]
        if let screen = window.screenName, !screen.isEmpty {
            parts.append(screen)
        }
        if let idx = twins.firstIndex(where: { $0.windowID == window.windowID }) {
            parts.append("\(idx + 1)/\(twins.count)")
        }
        return parts.joined(separator: " · ")
    }
}
