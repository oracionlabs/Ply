import ApplicationServices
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
            return SafariProfiles.name(fromTitle: title)
                ?? SafariProfiles.name(fromTitle: axTitle ?? "")
        }
        return nil
    }

    static func resolvedProfile(
        title: String,
        axTitle: String?,
        document: String?,
        bundleID: String?,
        axWindow: AXUIElement?,
        pid: pid_t
    ) -> String? {
        if let base = resolvedProfile(title: title, axTitle: axTitle, document: document, bundleID: bundleID) {
            return base
        }
        if isSafari(bundleID: bundleID) {
            return SafariProfiles.name(for: axWindow, pid: pid)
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
    private static var cachedNames: [String] = []
    private static var cachedAt: Date?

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

    static func name(for window: AXUIElement?, pid: pid_t) -> String? {
        if let window, let fromAX = nameFromAX(window) { return fromAX }
        let names = profileNames(pid: pid)
        if names.count == 1 { return names[0] }
        if names.contains(where: { $0.caseInsensitiveCompare("Personal") == .orderedSame }) {
            return "Personal"
        }
        return names.first
    }

    static func profileNames(pid: pid_t) -> [String] {
        if let cachedAt, Date().timeIntervalSince(cachedAt) < 4, !cachedNames.isEmpty {
            return cachedNames
        }
        var names: [String] = []
        let app = AXUIElementCreateApplication(pid)
        var menuRef: AnyObject?
        if AXUIElementCopyAttributeValue(app, kAXMenuBarAttribute as CFString, &menuRef) == .success,
           let menuRef,
           CFGetTypeID(menuRef) == AXUIElementGetTypeID() {
            collectFileMenuProfiles(unsafeBitCast(menuRef, to: AXUIElement.self), into: &names)
        }
        if names.isEmpty { names = ["Personal"] }
        cachedNames = names
        cachedAt = Date()
        return names
    }

    private static func nameFromAX(_ window: AXUIElement) -> String? {
        var queue: [(AXUIElement, Int)] = [(window, 0)]
        while !queue.isEmpty {
            let (el, depth) = queue.removeFirst()
            if depth > 5 { continue }
            let ident = axString(el, kAXIdentifierAttribute) ?? ""
            let desc = axString(el, kAXDescriptionAttribute) ?? ""
            let title = axString(el, kAXTitleAttribute) ?? ""
            let help = axString(el, kAXHelpAttribute) ?? ""
            if ident.localizedCaseInsensitiveContains("profile") {
                if let parsed = parseProfileToken(ident) { return parsed }
            }
            for text in [desc, title, help] {
                if let parsed = parseProfilePhrase(text) { return parsed }
            }
            var children: AnyObject?
            if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &children) == .success,
               let kids = children as? [AXUIElement] {
                for kid in kids.prefix(48) {
                    queue.append((kid, depth + 1))
                }
            }
        }
        return nil
    }

    private static func collectFileMenuProfiles(_ menuBar: AXUIElement, into names: inout [String]) {
        var children: AnyObject?
        guard AXUIElementCopyAttributeValue(menuBar, kAXChildrenAttribute as CFString, &children) == .success,
              let items = children as? [AXUIElement]
        else { return }
        for item in items {
            let title = axString(item, kAXTitleAttribute) ?? ""
            guard title == "File" else { continue }
            var menus: AnyObject?
            guard AXUIElementCopyAttributeValue(item, kAXChildrenAttribute as CFString, &menus) == .success,
                  let menuKids = menus as? [AXUIElement]
            else { continue }
            for menu in menuKids {
                var entries: AnyObject?
                guard AXUIElementCopyAttributeValue(menu, kAXChildrenAttribute as CFString, &entries) == .success,
                      let menuItems = entries as? [AXUIElement]
                else { continue }
                for entry in menuItems {
                    considerMenuItem(entry, into: &names)
                    var sub: AnyObject?
                    if AXUIElementCopyAttributeValue(entry, kAXChildrenAttribute as CFString, &sub) == .success,
                       let subMenus = sub as? [AXUIElement] {
                        for subMenu in subMenus {
                            var subEntries: AnyObject?
                            if AXUIElementCopyAttributeValue(subMenu, kAXChildrenAttribute as CFString, &subEntries) == .success,
                               let subItems = subEntries as? [AXUIElement] {
                                for subItem in subItems {
                                    considerMenuItem(subItem, into: &names)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private static func considerMenuItem(_ item: AXUIElement, into names: inout [String]) {
        let title = (axString(item, kAXTitleAttribute) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let ident = axString(item, kAXIdentifierAttribute) ?? ""
        if ident.contains("isDefaultProfile=true"), !names.contains(where: { $0.caseInsensitiveCompare("Personal") == .orderedSame }) {
            names.append("Personal")
        }
        if let named = parseNewWindowTitle(title),
           !names.contains(where: { $0.caseInsensitiveCompare(named) == .orderedSame }) {
            names.append(named)
        }
        if ident.localizedCaseInsensitiveContains("profile"),
           let parsed = parseProfileToken(ident),
           !names.contains(where: { $0.caseInsensitiveCompare(parsed) == .orderedSame }) {
            names.append(parsed)
        }
    }

    private static func parseNewWindowTitle(_ title: String) -> String? {
        let lower = title.lowercased()
        guard lower.hasPrefix("new "), lower.hasSuffix(" window"), title.count > 11 else { return nil }
        if lower == "new window" || lower == "new private window" { return nil }
        let inner = String(title.dropFirst(4).dropLast(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        return inner.isEmpty ? nil : inner
    }

    private static func parseProfilePhrase(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        guard lower.contains("profile") else { return nil }
        if lower == "profile" || lower == "profiles" || lower.contains("create profile") { return nil }
        if let range = trimmed.range(of: "profile", options: [.caseInsensitive]) {
            let tail = String(trimmed[range.upperBound...])
                .trimmingCharacters(in: CharacterSet(charactersIn: " :·-—"))
            if !tail.isEmpty { return tail }
        }
        return nil
    }

    private static func parseProfileToken(_ ident: String) -> String? {
        if let range = ident.range(of: "Profile=", options: [.caseInsensitive]) {
            let tail = String(ident[range.upperBound...])
                .split(separator: "&").first.map(String.init)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !tail.isEmpty, tail.lowercased() != "true", tail.lowercased() != "false" {
                return tail.removingPercentEncoding ?? tail
            }
        }
        return nil
    }

    private static func axString(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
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
                    if let pretty = prettyProfileName(dict) {
                        map[profileKey] = pretty
                    }
                }
            }
        }
        cache[key] = map
        return map
    }

    /// Prefer a person name when Chromium still calls the profile “Profile 1”.
    private static func prettyProfileName(_ dict: [String: Any]) -> String? {
        let name = (dict["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let gaia = (dict["gaia_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let user = (dict["user_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !name.isEmpty, !isGenericProfileName(name) { return name }
        if !gaia.isEmpty { return gaia }
        if !user.isEmpty {
            return user.split(separator: "@").first.map(String.init) ?? user
        }
        return name.isEmpty ? nil : name
    }

    private static func isGenericProfileName(_ name: String) -> Bool {
        let lower = name.lowercased()
        if lower == "default" || lower == "person 1" { return true }
        if lower.hasPrefix("profile "), lower.dropFirst(8).allSatisfy(\.isNumber) { return true }
        return false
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
