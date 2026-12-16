import Foundation

enum BrowserProfile {
    private static let chromiumHints = [
        "chrome", "chromium", "edgemac", "microsoft.edge", "brave", "vivaldi",
        "thebrowser", "opera", "arc",
    ]

    private static let titleMarkers = [
        " - Google Chrome - ",
        " - Chromium - ",
        " - Microsoft Edge - ",
        " - Brave - ",
        " - Vivaldi - ",
        " - Opera - ",
        " - Arc - ",
    ]

    static func isChromium(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        let lower = bundleID.lowercased()
        return chromiumHints.contains { lower.contains($0) }
    }

    /// Profile label from a Chromium window title, if the browser appended one.
    static func name(from title: String, bundleID: String?) -> String? {
        guard isChromium(bundleID: bundleID) else { return nil }
        for marker in titleMarkers {
            if let range = title.range(of: marker, options: [.caseInsensitive]) {
                let profile = String(title[range.upperBound...])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !profile.isEmpty { return profile }
            }
        }
        return nil
    }

    static func groupingKey(bundleID: String?, pid: pid_t, title: String) -> String {
        let base = bundleID ?? "pid:\(pid)"
        if let profile = name(from: title, bundleID: bundleID) {
            return "\(base)|\(profile.lowercased())"
        }
        if isChromium(bundleID: bundleID) {
            return "\(base)|default"
        }
        return base
    }

    static func displayName(appName: String, title: String, bundleID: String?) -> String {
        if let profile = name(from: title, bundleID: bundleID) {
            return "\(appName) · \(profile)"
        }
        return appName
    }
}
