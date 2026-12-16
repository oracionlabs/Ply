import Foundation

enum BrowserProfile {
    private static let chromiumTokens: Set<String> = [
        "chrome", "chromium", "edgemac", "brave", "vivaldi",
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
        if lower.contains("microsoft.edge") || lower.contains("google.chrome") {
            return true
        }
        let tokens = lower.split { $0 == "." || $0 == "-" || $0 == "_" }.map(String.init)
        return tokens.contains { chromiumTokens.contains($0) }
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

    static func displayName(appName: String, title: String, bundleID: String?, profile: String? = nil) -> String {
        guard isChromium(bundleID: bundleID) else { return appName }
        let label = profile ?? name(from: title, bundleID: bundleID) ?? ProfileCatalog.defaultDisplayName(bundleID: bundleID)
        return "\(appName) · \(label)"
    }

    static func resolvedProfile(title: String, axTitle: String?, document: String?, bundleID: String?) -> String? {
        guard isChromium(bundleID: bundleID) else { return nil }
        if let fromTitle = name(from: title, bundleID: bundleID) {
            return ProfileCatalog.displayName(bundleID: bundleID, profile: fromTitle)
        }
        if let axTitle, let fromAX = name(from: axTitle, bundleID: bundleID) {
            return ProfileCatalog.displayName(bundleID: bundleID, profile: fromAX)
        }
        if let document {
            let path = document.hasPrefix("file:") ? (URL(string: document)?.path ?? document) : document
            if let fromDoc = ProfileCatalog.profileKey(fromPath: path) {
                return ProfileCatalog.displayName(bundleID: bundleID, profile: fromDoc)
            }
        }
        return ProfileCatalog.defaultDisplayName(bundleID: bundleID)
    }
}

enum ProfileCatalog {
    private static var cache: [String: [String: String]] = [:]

    static func defaultDisplayName(bundleID: String?) -> String {
        displayName(bundleID: bundleID, profile: "Default")
    }

    static func displayName(bundleID: String?, profile: String) -> String {
        let map = names(for: bundleID)
        if let named = map[profile] { return named }
        if let named = map.values.first(where: { $0.caseInsensitiveCompare(profile) == .orderedSame }) {
            return named
        }
        if profile == "Default", let named = map["Default"] { return named }
        return profile
    }

    static func profileKey(fromPath path: String) -> String? {
        let parts = path.split(separator: "/").map(String.init)
        if let idx = parts.firstIndex(where: { $0 == "Default" || $0.hasPrefix("Profile ") }) {
            return parts[idx]
        }
        return nil
    }

    private static func names(for bundleID: String?) -> [String: String] {
        let key = bundleID ?? ""
        if let cached = cache[key] { return cached }
        var map: [String: String] = [:]
        if let url = localStateURL(bundleID: bundleID),
           let data = try? Data(contentsOf: url),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let profile = json["profile"] as? [String: Any],
           let info = profile["info_cache"] as? [String: Any] {
            for (profileKey, value) in info {
                if let dict = value as? [String: Any] {
                    let name = (dict["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let name, !name.isEmpty {
                        map[profileKey] = name
                    }
                }
            }
        }
        cache[key] = map
        return map
    }

    private static func localStateURL(bundleID: String?) -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let support = home.appendingPathComponent("Library/Application Support")
        let relative: String?
        switch bundleID {
        case "com.google.Chrome": relative = "Google/Chrome/Local State"
        case "com.google.Chrome.canary": relative = "Google/Chrome Canary/Local State"
        case "com.microsoft.edgemac": relative = "Microsoft Edge/Local State"
        case "com.brave.Browser": relative = "BraveSoftware/Brave-Browser/Local State"
        case "com.vivaldi.Vivaldi": relative = "Vivaldi/Local State"
        case "company.thebrowser.Browser": relative = "Arc/User Data/Local State"
        default: relative = nil
        }
        guard let relative else { return nil }
        return support.appendingPathComponent(relative)
    }
}
