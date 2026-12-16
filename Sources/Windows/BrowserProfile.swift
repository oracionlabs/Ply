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

    static func isFirefox(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        let lower = bundleID.lowercased()
        return lower.contains("mozilla") || lower.contains("firefox")
    }

    static func isSafari(bundleID: String?) -> Bool {
        bundleID == "com.apple.Safari" || bundleID == "com.apple.SafariTechnologyPreview"
    }

    static func usesProfiles(bundleID: String?) -> Bool {
        isChromium(bundleID: bundleID) || isFirefox(bundleID: bundleID) || isSafari(bundleID: bundleID)
    }

    static func displayName(appName: String, title: String, bundleID: String?, profile: String? = nil) -> String {
        guard usesProfiles(bundleID: bundleID) else { return appName }
        let label = profile
            ?? name(from: title, bundleID: bundleID)
            ?? (isChromium(bundleID: bundleID) ? ProfileCatalog.defaultDisplayName(bundleID: bundleID) : nil)
        guard let label, !label.isEmpty else { return appName }
        return "\(appName) · \(label)"
    }

    static func resolvedProfile(title: String, axTitle: String?, document: String?, bundleID: String?) -> String? {
        if isChromium(bundleID: bundleID) {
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
        if isFirefox(bundleID: bundleID) {
            if let document {
                let path = document.hasPrefix("file:") ? (URL(string: document)?.path ?? document) : document
                if let fromDoc = FirefoxProfiles.name(fromPath: path) { return fromDoc }
            }
            return FirefoxProfiles.defaultName
        }
        if isSafari(bundleID: bundleID) {
            return SafariProfiles.name(fromTitle: title) ?? SafariProfiles.name(fromTitle: axTitle ?? "")
        }
        return nil
    }
}

enum FirefoxProfiles {
    static var defaultName: String? {
        profiles().first(where: { $0.isDefault })?.name ?? profiles().first?.name
    }

    static func name(fromPath path: String) -> String? {
        let parts = path.split(separator: "/").map(String.init)
        guard let idx = parts.firstIndex(of: "Profiles"), idx + 1 < parts.count else { return nil }
        let folder = parts[idx + 1]
        return profiles().first(where: { $0.folder == folder || folder.hasSuffix($0.folder) })?.name
    }

    private static func profiles() -> [(name: String, folder: String, isDefault: Bool)] {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Firefox/profiles.ini")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        var result: [(String, String, Bool)] = []
        var name = ""
        var path = ""
        var isDefault = false
        func flush() {
            guard !name.isEmpty, !path.isEmpty else { return }
            let folder = path.split(separator: "/").last.map(String.init) ?? path
            result.append((name, folder, isDefault))
        }
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("[") {
                flush()
                name = ""; path = ""; isDefault = false
                continue
            }
            if line.hasPrefix("Name=") { name = String(line.dropFirst(5)) }
            if line.hasPrefix("Path=") { path = String(line.dropFirst(5)) }
            if line == "Default=1" { isDefault = true }
        }
        flush()
        return result
    }
}

enum SafariProfiles {
    static func name(fromTitle title: String) -> String? {
        let markers = [" — ", " - Safari - ", " – "]
        for marker in markers {
            if let range = title.range(of: marker, options: [.backwards]) {
                let tail = String(title[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !tail.isEmpty, tail.caseInsensitiveCompare("Safari") != .orderedSame {
                    return tail
                }
            }
        }
        return nil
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
