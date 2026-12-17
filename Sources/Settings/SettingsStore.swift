import AppKit
import Combine
import Foundation

final class SettingsStore: ObservableObject {
    private enum Keys {
        static let includeMinimized = "includeMinimized"
        static let includeHidden = "includeHidden"
        static let includeOtherSpaces = "includeOtherSpaces"
        static let currentDisplayOnly = "currentDisplayOnly"
        static let livePreview = "livePreview"
        static let hoverSelects = "hoverSelects"
        static let hoverRaises = "hoverRaises"
        static let showTitles = "showTitles"
        static let showAppBadge = "showAppBadge"
        static let enableCmdTab = "enableCmdTab"
        static let enableOptionTab = "enableOptionTab"
        static let midClickClose = "midClickClose"
        static let scrollToCycle = "scrollToCycle"
        static let style = "switcherStyle"
        static let tileSize = "tileSizePreset"
        static let defaultFilter = "defaultFilter"
        static let blacklist = "appBlacklist"
        static let onboardingDone = "onboardingDone"
        static let sizeByDisplay = "sizeByDisplay"
        static let groupByApp = "groupByApp"
        static let takeoverChord = "takeoverChord"
        static let fallbackChord = "fallbackChord"
        static let withinAppKey = "withinAppKey"
        static let holdDelay = "holdDelay"
        static let holdDelayMs = "holdDelayMs"
        static let cmdTabExceptions = "cmdTabExceptions"
        static let hiddenWindows = "hiddenWindows"
        static let ungroupApps = "ungroupApps"
        static let thumbnailQuality = "thumbnailQuality"
        static let keepLastSearch = "keepLastSearch"
        static let currentSpaceOnly = "currentSpaceOnly"
        static let clickOutsideCancels = "clickOutsideCancels"
        static let livePreviewSwitchesSpace = "livePreviewSwitchesSpace"
    }

    static let defaultBlacklist = ["com.omnissa", "com.vmware.horizon", "com.sshwing"]
    static let defaultUngroupApps = ["com.google.Chrome", "com.microsoft.edgemac", "com.apple.finder"]

    @Published var includeMinimized: Bool { didSet { save(includeMinimized, Keys.includeMinimized) } }
    @Published var includeHidden: Bool { didSet { save(includeHidden, Keys.includeHidden) } }
    @Published var includeOtherSpaces: Bool { didSet { save(includeOtherSpaces, Keys.includeOtherSpaces) } }
    @Published var currentDisplayOnly: Bool { didSet { save(currentDisplayOnly, Keys.currentDisplayOnly) } }
    @Published var livePreview: Bool { didSet { save(livePreview, Keys.livePreview) } }
    @Published var hoverSelects: Bool { didSet { save(hoverSelects, Keys.hoverSelects) } }
    @Published var hoverRaises: Bool { didSet { save(hoverRaises, Keys.hoverRaises) } }
    @Published var showTitles: Bool { didSet { save(showTitles, Keys.showTitles) } }
    @Published var showAppBadge: Bool { didSet { save(showAppBadge, Keys.showAppBadge) } }
    @Published var enableCmdTab: Bool { didSet { save(enableCmdTab, Keys.enableCmdTab) } }
    @Published var enableOptionTab: Bool { didSet { save(enableOptionTab, Keys.enableOptionTab) } }
    @Published var midClickClose: Bool { didSet { save(midClickClose, Keys.midClickClose) } }
    @Published var scrollToCycle: Bool { didSet { save(scrollToCycle, Keys.scrollToCycle) } }
    @Published var style: SwitcherStyle {
        didSet { UserDefaults.standard.set(style.rawValue, forKey: Keys.style) }
    }
    @Published var tileSize: TileSizePreset {
        didSet {
            UserDefaults.standard.set(tileSize.rawValue, forKey: Keys.tileSize)
            rememberSizeForCurrentDisplays()
        }
    }
    @Published var defaultFilter: DefaultFilter {
        didSet { UserDefaults.standard.set(defaultFilter.rawValue, forKey: Keys.defaultFilter) }
    }
    @Published var blacklist: [String] {
        didSet { UserDefaults.standard.set(blacklist, forKey: Keys.blacklist) }
    }
    @Published var onboardingDone: Bool { didSet { save(onboardingDone, Keys.onboardingDone) } }
    @Published var groupByApp: Bool { didSet { save(groupByApp, Keys.groupByApp) } }
    @Published var takeoverChord: HotkeyChord {
        didSet { saveChord(takeoverChord, Keys.takeoverChord) }
    }
    @Published var fallbackChord: HotkeyChord {
        didSet { saveChord(fallbackChord, Keys.fallbackChord) }
    }
    @Published var withinAppKey: UInt16 {
        didSet { UserDefaults.standard.set(Int(withinAppKey), forKey: Keys.withinAppKey) }
    }
    @Published var holdDelay: Bool { didSet { save(holdDelay, Keys.holdDelay) } }
    @Published var holdDelayMs: Int {
        didSet { UserDefaults.standard.set(holdDelayMs, forKey: Keys.holdDelayMs) }
    }
    @Published var cmdTabExceptions: [String] {
        didSet { UserDefaults.standard.set(cmdTabExceptions, forKey: Keys.cmdTabExceptions) }
    }
    @Published var hiddenWindows: [String] {
        didSet { UserDefaults.standard.set(hiddenWindows, forKey: Keys.hiddenWindows) }
    }
    @Published var ungroupApps: [String] {
        didSet { UserDefaults.standard.set(ungroupApps, forKey: Keys.ungroupApps) }
    }
    @Published var thumbnailQuality: ThumbnailQuality {
        didSet { UserDefaults.standard.set(thumbnailQuality.rawValue, forKey: Keys.thumbnailQuality) }
    }
    @Published var keepLastSearch: Bool { didSet { save(keepLastSearch, Keys.keepLastSearch) } }
    @Published var currentSpaceOnly: Bool { didSet { save(currentSpaceOnly, Keys.currentSpaceOnly) } }
    @Published var clickOutsideCancels: Bool { didSet { save(clickOutsideCancels, Keys.clickOutsideCancels) } }
    @Published var livePreviewSwitchesSpace: Bool { didSet { save(livePreviewSwitchesSpace, Keys.livePreviewSwitchesSpace) } }

    init() {
        let d = UserDefaults.standard
        includeMinimized = d.object(forKey: Keys.includeMinimized) as? Bool ?? true
        includeHidden = d.object(forKey: Keys.includeHidden) as? Bool ?? true
        includeOtherSpaces = d.object(forKey: Keys.includeOtherSpaces) as? Bool ?? true
        currentDisplayOnly = d.object(forKey: Keys.currentDisplayOnly) as? Bool ?? false
        livePreview = d.object(forKey: Keys.livePreview) as? Bool ?? true
        hoverSelects = d.object(forKey: Keys.hoverSelects) as? Bool ?? true
        // Off by default — hover should not raise/activate apps unless asked.
        hoverRaises = d.object(forKey: Keys.hoverRaises) as? Bool ?? false
        showTitles = d.object(forKey: Keys.showTitles) as? Bool ?? true
        showAppBadge = d.object(forKey: Keys.showAppBadge) as? Bool ?? true
        enableCmdTab = d.object(forKey: Keys.enableCmdTab) as? Bool ?? true
        enableOptionTab = d.object(forKey: Keys.enableOptionTab) as? Bool ?? true
        midClickClose = d.object(forKey: Keys.midClickClose) as? Bool ?? true
        scrollToCycle = d.object(forKey: Keys.scrollToCycle) as? Bool ?? true
        groupByApp = d.object(forKey: Keys.groupByApp) as? Bool ?? true
        takeoverChord = Self.loadChord(Keys.takeoverChord) ?? .cmdTab
        fallbackChord = Self.loadChord(Keys.fallbackChord) ?? .optionTab
        if d.object(forKey: Keys.withinAppKey) != nil {
            withinAppKey = UInt16(d.integer(forKey: Keys.withinAppKey))
        } else {
            withinAppKey = HotkeyChord.grave
        }
        let delayOn = d.object(forKey: Keys.holdDelay) as? Bool ?? true
        holdDelay = delayOn
        if d.object(forKey: Keys.holdDelayMs) != nil {
            holdDelayMs = d.integer(forKey: Keys.holdDelayMs)
        } else {
            holdDelayMs = delayOn ? 180 : 0
        }
        cmdTabExceptions = d.stringArray(forKey: Keys.cmdTabExceptions) ?? []
        hiddenWindows = d.stringArray(forKey: Keys.hiddenWindows) ?? []
        ungroupApps = d.stringArray(forKey: Keys.ungroupApps) ?? Self.defaultUngroupApps
        thumbnailQuality = ThumbnailQuality(rawValue: d.string(forKey: Keys.thumbnailQuality) ?? "") ?? .medium
        keepLastSearch = d.object(forKey: Keys.keepLastSearch) as? Bool ?? true
        currentSpaceOnly = d.object(forKey: Keys.currentSpaceOnly) as? Bool ?? false
        clickOutsideCancels = d.object(forKey: Keys.clickOutsideCancels) as? Bool ?? true
        livePreviewSwitchesSpace = d.object(forKey: Keys.livePreviewSwitchesSpace) as? Bool ?? true
        // Prefer native strip+preview; migrate blank/unknown values.
        if let raw = d.string(forKey: Keys.style), let parsed = SwitcherStyle(rawValue: raw) {
            style = parsed
        } else {
            style = .native
        }
        defaultFilter = DefaultFilter(rawValue: d.string(forKey: Keys.defaultFilter) ?? "") ?? .allWindows
        blacklist = d.stringArray(forKey: Keys.blacklist) ?? Self.defaultBlacklist
        onboardingDone = d.bool(forKey: Keys.onboardingDone)

        let map = d.dictionary(forKey: Keys.sizeByDisplay) as? [String: String] ?? [:]
        let fingerprint = NSScreen.screens
            .map { "\(Int($0.frame.width))x\(Int($0.frame.height))@\(Int($0.frame.minX))" }
            .sorted()
            .joined(separator: "|")
        if let raw = map[fingerprint], let preset = TileSizePreset(rawValue: raw) {
            tileSize = preset
        } else {
            tileSize = TileSizePreset(rawValue: d.string(forKey: Keys.tileSize) ?? "") ?? .large
        }
    }

    func isBlacklisted(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        let lower = bundleID.lowercased()
        return blacklist.contains { lower.hasPrefix($0.lowercased()) || lower.contains($0.lowercased()) }
    }

    func addBlacklist(_ entry: String) {
        let trimmed = entry.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !blacklist.contains(trimmed) else { return }
        blacklist.append(trimmed)
    }

    func removeBlacklist(_ entry: String) {
        blacklist.removeAll { $0 == entry }
    }

    func isCmdTabExcepted(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        let lower = bundleID.lowercased()
        return cmdTabExceptions.contains { lower.hasPrefix($0.lowercased()) || lower.contains($0.lowercased()) }
    }

    func addCmdTabException(_ entry: String) {
        let trimmed = entry.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !cmdTabExceptions.contains(trimmed) else { return }
        cmdTabExceptions.append(trimmed)
    }

    func removeCmdTabException(_ entry: String) {
        cmdTabExceptions.removeAll { $0 == entry }
    }

    func isWindowHidden(_ window: WindowModel) -> Bool {
        let idPrefix = "id:\(window.windowID)"
        if hiddenWindows.contains(where: { $0 == idPrefix || $0.hasPrefix(idPrefix + "|") }) {
            return true
        }
        if hiddenWindows.contains(window.hideKey) { return true }
        // Older hides stored app + title only. New hides also keep size so two Music windows stay distinct.
        return hiddenWindows.contains { entry in
            let parts = entry.split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
            if parts.first?.hasPrefix("id:") == true, parts.count >= 3 {
                let sameTitle = parts[1] == window.appName && parts[2].caseInsensitiveCompare(window.title) == .orderedSame
                guard sameTitle else { return false }
                if parts.count >= 4 { return parts[3] == window.hideSize }
                return true
            }
            if parts.count >= 4 {
                return entry == window.hideKey
            }
            return false
        }
    }

    func hideWindow(_ window: WindowModel) {
        guard !isWindowHidden(window) else { return }
        hiddenWindows.append(window.hideRecord)
        if !hiddenWindows.contains(window.hideKey) {
            hiddenWindows.append(window.hideKey)
        }
    }

    /// One row per hidden window, even when we stored both the id record and the durable app+title key.
    var listedHiddenWindows: [String] {
        let records = hiddenWindows.filter { $0.hasPrefix("id:") }
        let extras = hiddenWindows.filter { entry in
            guard !entry.hasPrefix("id:") else { return false }
            let parts = entry.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 3 else { return true }
            return !records.contains { record in
                hideEntriesMatch(record, entry)
            }
        }
        return records + extras
    }

    func hiddenWindowLabel(_ entry: String) -> String {
        let parts = entry.split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
        if parts.first?.hasPrefix("id:") == true, parts.count >= 3 {
            return "\(parts[1]) — \(parts[2])"
        }
        if parts.count >= 3 {
            let app = parts[0].split(separator: ".").last.map(String.init) ?? parts[0]
            return "\(app) — \(parts[2])"
        }
        return entry
    }

    func isUngrouped(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        let lower = bundleID.lowercased()
        return ungroupApps.contains { lower == $0.lowercased() || lower.hasPrefix($0.lowercased()) }
    }

    func addUngroupApp(_ entry: String) {
        let trimmed = entry.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !ungroupApps.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) else { return }
        ungroupApps.append(trimmed)
    }

    func removeUngroupApp(_ entry: String) {
        ungroupApps.removeAll { $0 == entry }
    }

    func restoreDefaultBlacklist() {
        for item in Self.defaultBlacklist where !blacklist.contains(item) {
            blacklist.append(item)
        }
    }

    func unhideWindow(_ key: String) {
        hiddenWindows.removeAll { entry in
            entry == key || hideEntriesMatch(key, entry)
        }
    }

    private func hideEntriesMatch(_ a: String, _ b: String) -> Bool {
        let left = a.split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
        let right = b.split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
        guard left.count >= 3, right.count >= 3 else { return false }
        let leftTitle = left[2]
        let rightTitle = right[2]
        guard leftTitle.caseInsensitiveCompare(rightTitle) == .orderedSame else { return false }
        if left.count >= 4, right.count >= 4 { return left[3] == right[3] }
        return true
    }

    func resetShortcuts() {
        takeoverChord = .cmdTab
        fallbackChord = .optionTab
        withinAppKey = HotkeyChord.grave
    }

    /// Restore switcher prefs. Leaves onboarding, launch-at-login, and hidden-window records alone.
    func resetSwitcherPrefs() {
        includeMinimized = true
        includeHidden = true
        includeOtherSpaces = true
        currentDisplayOnly = false
        currentSpaceOnly = false
        clickOutsideCancels = true
        livePreviewSwitchesSpace = true
        livePreview = true
        hoverSelects = true
        hoverRaises = false
        showTitles = true
        showAppBadge = true
        enableCmdTab = true
        enableOptionTab = true
        midClickClose = true
        scrollToCycle = true
        groupByApp = true
        holdDelay = true
        holdDelayMs = 180
        keepLastSearch = true
        thumbnailQuality = .medium
        style = .native
        tileSize = .large
        defaultFilter = .allWindows
        blacklist = Self.defaultBlacklist
        ungroupApps = Self.defaultUngroupApps
        cmdTabExceptions = []
        resetShortcuts()
    }

    var withinAppDisplay: String {
        HotkeyChord.keyName(withinAppKey)
    }

    private func saveChord(_ chord: HotkeyChord, _ key: String) {
        if let data = try? JSONEncoder().encode(chord) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    private static func loadChord(_ key: String) -> HotkeyChord? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(HotkeyChord.self, from: data)
    }

    private func save(_ value: Bool, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }

    private func rememberSizeForCurrentDisplays() {
        var map = UserDefaults.standard.dictionary(forKey: Keys.sizeByDisplay) as? [String: String] ?? [:]
        map[displayFingerprint()] = tileSize.rawValue
        UserDefaults.standard.set(map, forKey: Keys.sizeByDisplay)
    }

    private func displayFingerprint() -> String {
        NSScreen.screens
            .map { "\(Int($0.frame.width))x\(Int($0.frame.height))@\(Int($0.frame.minX))" }
            .sorted()
            .joined(separator: "|")
    }
}
