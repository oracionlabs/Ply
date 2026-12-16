import Foundation

/// One switcher row: a single window, or an app with one-or-more windows.
struct SwitcherEntry: Identifiable, Equatable {
    let id: String
    let appName: String
    let bundleID: String?
    let pid: pid_t
    var windows: [WindowModel]
    var windowIndex: Int

    var focused: WindowModel {
        windows[min(max(windowIndex, 0), max(windows.count - 1, 0))]
    }

    var windowCount: Int { windows.count }

    static func == (lhs: SwitcherEntry, rhs: SwitcherEntry) -> Bool {
        lhs.id == rhs.id
            && lhs.windowIndex == rhs.windowIndex
            && lhs.windows.map(\.windowID) == rhs.windows.map(\.windowID)
    }
}

enum WindowGrouping {
    /// Flat list — one entry per window (current behavior).
    static func flat(_ windows: [WindowModel]) -> [SwitcherEntry] {
        windows.map { window in
            SwitcherEntry(
                id: "w:\(window.windowID)",
                appName: window.appName,
                bundleID: window.bundleID,
                pid: window.pid,
                windows: [window],
                windowIndex: 0
            )
        }
    }

    /// Cluster by app, preserving first-seen (MRU) order of each app.
    static func byApp(_ windows: [WindowModel]) -> [SwitcherEntry] {
        var order: [String] = []
        var buckets: [String: [WindowModel]] = [:]
        for window in windows {
            let key: String = {
                let base = window.bundleID ?? "pid:\(window.pid)"
                if let profile = window.profileName, !profile.isEmpty {
                    return "\(base)|\(profile.lowercased())"
                }
                return BrowserProfile.groupingKey(
                    bundleID: window.bundleID,
                    pid: window.pid,
                    title: window.title
                )
            }()
            if buckets[key] == nil {
                order.append(key)
            }
            buckets[key, default: []].append(window)
        }
        return order.compactMap { key in
            guard let wins = buckets[key], let first = wins.first else { return nil }
            return SwitcherEntry(
                id: "a:\(key)",
                appName: first.appName,
                bundleID: first.bundleID,
                pid: first.pid,
                windows: wins,
                windowIndex: 0
            )
        }
    }

    static func make(windows: [WindowModel], groupByApp: Bool, ungroup: (String?) -> Bool = { _ in false }) -> [SwitcherEntry] {
        guard groupByApp else { return flat(windows) }
        var grouped: [WindowModel] = []
        var loose: [WindowModel] = []
        for window in windows {
            if ungroup(window.bundleID) {
                loose.append(window)
            } else {
                grouped.append(window)
            }
        }
        let groupedEntries = byApp(grouped)
        let looseEntries = flat(loose)
        var remainingLoose = looseEntries
        var out: [SwitcherEntry] = []
        var seenGroups = Set<String>()
        for window in windows {
            if ungroup(window.bundleID) {
                if let idx = remainingLoose.firstIndex(where: { $0.focused.windowID == window.windowID }) {
                    out.append(remainingLoose.remove(at: idx))
                }
            } else {
                let key: String = {
                    let base = window.bundleID ?? "pid:\(window.pid)"
                    if let profile = window.profileName, !profile.isEmpty {
                        return "\(base)|\(profile.lowercased())"
                    }
                    return BrowserProfile.groupingKey(
                        bundleID: window.bundleID,
                        pid: window.pid,
                        title: window.title
                    )
                }()
                if seenGroups.insert(key).inserted,
                   let entry = groupedEntries.first(where: { $0.id == "a:\(key)" }) {
                    out.append(entry)
                }
            }
        }
        return out
    }
}
