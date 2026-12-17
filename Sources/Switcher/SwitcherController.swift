import AppKit

final class SwitcherController {
    var onSessionEnded: (() -> Void)?
    var onSearchChanged: ((String) -> Void)?

    private let panel = SwitcherPanel()
    private let thumbnails = ThumbnailStore()
    private var censusWindows: [WindowModel] = []
    private var allWindows: [WindowModel] = []
    private var entries: [SwitcherEntry] = []
    private var selection = 0
    private var readyForCycle = false
    private var searchText = ""
    private var settings: SettingsStore?
    private var thumbnailObserver: NSObjectProtocol?
    private var originalFrontApp: NSRunningApplication?
    private var thumbnailRefreshPending = false
    private var pendingShow = false
    private var showWork: DispatchWorkItem?
    private var spaceSnapshot: SpaceSwitcher.Snapshot?
    private var clickMonitor: Any?
    private var sessionCurrentSpaceOnly = false
    private var sessionCurrentDisplayOnly = false
    private var peekedMinimized: [WindowModel] = []
    private static var lastSearch = ""
    private static var lastSearchAt: Date?

    var searchIsEmpty: Bool { searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var imeIsComposing: Bool { panel.imeIsComposing() }
    var shouldPassTyping: Bool { panel.isVisible }

    init() {
        panel.onSelectIndex = { [weak self] index in self?.select(index, fromHover: true) }
        panel.hoverSelects = { [weak self] in self?.settings?.hoverSelects == true }
        panel.onActivateIndex = { [weak self] index in
            guard let self, self.entries.indices.contains(index) else { return }
            self.selection = index
            self.commit()
        }
        panel.onSelectWindowInEntry = { [weak self] windowIndex in
            self?.selectWindowInEntry(windowIndex)
        }
        panel.onCycleScroll = { [weak self] delta in
            guard let self, self.settings?.scrollToCycle == true else { return }
            self.cycle(by: delta > 0 ? 1 : -1)
        }
        panel.onMiddleClick = { [weak self] index in
            guard let self, self.settings?.midClickClose == true else { return }
            guard self.entries.indices.contains(index) else { return }
            Activator.close(self.entries[index].focused)
            self.removeEntry(at: index)
        }
        panel.onCloseAction = { [weak self] index in
            guard let self, self.entries.indices.contains(index) else { return }
            Activator.close(self.entries[index].focused)
            self.removeEntry(at: index)
        }
        panel.onMinimizeAction = { [weak self] index in
            guard let self, self.entries.indices.contains(index) else { return }
            Activator.minimize(self.entries[index].focused)
            self.removeEntry(at: index)
        }
        panel.onZoomAction = { [weak self] index in
            guard let self, self.entries.indices.contains(index) else { return }
            Activator.zoom(self.entries[index].focused)
        }
        panel.onHideFromSwitcher = { [weak self] index in
            guard let self, self.entries.indices.contains(index) else { return }
            self.selection = index
            self.hideSelectedFromSwitcher()
        }
        panel.onSearchEdit = { [weak self] text in
            self?.applySearch(text)
        }

        thumbnailObserver = NotificationCenter.default.addObserver(
            forName: .plyThumbnailReady,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleThumbnailRefresh()
        }
    }

    deinit {
        if let thumbnailObserver {
            NotificationCenter.default.removeObserver(thumbnailObserver)
        }
    }

    func begin(windows: [WindowModel], settings: SettingsStore) {
        self.settings = settings
        thumbnails.quality = settings.thumbnailQuality
        self.censusWindows = windows
        self.sessionCurrentSpaceOnly = settings.currentSpaceOnly
        self.sessionCurrentDisplayOnly = settings.currentDisplayOnly || settings.defaultFilter == .currentDisplay
        applySessionFilters()
        if settings.keepLastSearch,
           let lastSearchAt = Self.lastSearchAt,
           Date().timeIntervalSince(lastSearchAt) < 12,
           !Self.lastSearch.isEmpty {
            self.searchText = Self.lastSearch
        } else {
            self.searchText = ""
        }
        let filtered = searchText.isEmpty ? allWindows : allWindows.filter { Self.matches($0, query: searchText) }
        rebuildEntries(from: filtered)
        selection = entries.count > 1 ? 1 : 0
        if !searchText.isEmpty { selection = 0 }
        readyForCycle = false
        originalFrontApp = NSWorkspace.shared.frontmostApplication
        spaceSnapshot = SpaceSwitcher.snapshot()
        peekedMinimized = []
        pendingShow = true
        if settings.clickOutsideCancels {
            installClickMonitor()
        }
        prefetchSelection()
        let delay = settings.holdDelay ? max(settings.holdDelayMs, 0) : 0
        if delay > 0 {
            let work = DispatchWorkItem { [weak self] in self?.revealPanel() }
            showWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(delay) / 1000.0, execute: work)
        } else {
            revealPanel()
            peekSelected()
        }
    }

    private func revealPanel() {
        guard pendingShow, let settings else { return }
        pendingShow = false
        showWork?.cancel()
        showWork = nil
        refreshPanel()
        panel.show(
            entries: entries,
            selection: selection,
            store: thumbnails,
            settings: settings,
            searchText: searchText
        )
        peekSelected()
        panel.setHint(currentHint())
    }

    /// Tab — move between apps / entries.
    func cycle(by delta: Int) {
        guard !entries.isEmpty else { return }
        if pendingShow && !readyForCycle {
            // Opening Tab: wait out the hold delay unless the user Tabs again.
            readyForCycle = true
            return
        }
        if pendingShow {
            revealPanel()
        }
        if !readyForCycle {
            readyForCycle = true
            refreshPanel()
            peekSelected()
            return
        }
        // One grouped app (⌘` / only Chrome open): Tab should walk that app’s windows.
        if entries.count == 1, entries[0].windowCount > 1 {
            cycleWithinApp(by: delta)
            return
        }
        let count = entries.count
        selection = (selection + delta % count + count) % count
        refreshPanel()
        prefetchSelection()
        peekSelected()
    }

    /// ⌘` while switcher is open — cycle windows inside the selected app group.
    func cycleWithinApp(by delta: Int) {
        guard entries.indices.contains(selection) else {
            cycle(by: delta)
            return
        }
        var entry = entries[selection]
        guard entry.windows.count > 1 else {
            cycle(by: delta)
            return
        }
        if pendingShow { revealPanel() }
        if !readyForCycle { readyForCycle = true }
        let count = entry.windows.count
        entry.windowIndex = (entry.windowIndex + delta % count + count) % count
        entries[selection] = entry
        refreshPanel()
        prefetchSelection()
        peekSelected()
    }

    func handleSessionKey(_ keyCode: UInt16, shift: Bool) {
        if pendingShow { revealPanel() }
        switch keyCode {
        case 123, 126: // left / up
            cycle(by: -1)
            return
        case 124, 125: // right / down
            cycle(by: 1)
            return
        case 115: // home
            select(0, fromHover: false)
            return
        case 119: // end
            if !entries.isEmpty { select(entries.count - 1, fromHover: false) }
            return
        case 116: // page up
            cycle(by: -max(entries.count / 3, 1))
            return
        case 121: // page down
            cycle(by: max(entries.count / 3, 1))
            return
        case 33: // [
            sessionCurrentSpaceOnly.toggle()
            applySessionFilters()
            applySearch(searchText)
            panel.setHint(currentHint())
            return
        case 30: // ]
            sessionCurrentDisplayOnly.toggle()
            applySessionFilters()
            applySearch(searchText)
            panel.setHint(currentHint())
            return
        default:
            break
        }
        if !searchText.isEmpty || shift {
            if let ch = searchCharacter(keyCode: keyCode, shift: shift) {
                appendSearch(ch)
            }
            return
        }

        switch keyCode {
        case 13: // W
            guard entries.indices.contains(selection) else { return }
            Activator.close(entries[selection].focused)
            removeEntry(at: selection)
        case 12: // Q
            guard entries.indices.contains(selection) else { return }
            let pid = entries[selection].focused.pid
            Activator.quitApp(entries[selection].focused)
            censusWindows.removeAll { $0.pid == pid }
            applySessionFilters()
            applySearch(searchText)
            if entries.isEmpty { cancel() }
        case 46: // M
            guard entries.indices.contains(selection) else { return }
            Activator.minimize(entries[selection].focused)
            removeEntry(at: selection)
        case 4: // H
            guard entries.indices.contains(selection) else { return }
            let pid = entries[selection].focused.pid
            Activator.hideApp(entries[selection].focused)
            censusWindows.removeAll { $0.pid == pid }
            applySessionFilters()
            applySearch(searchText)
            if entries.isEmpty { cancel() }
        case 3: // F
            guard entries.indices.contains(selection) else { return }
            Activator.toggleFullscreen(entries[selection].focused)
        case 7: // X — hide this window from Ply
            hideSelectedFromSwitcher()
        default:
            if let index = Self.digitIndex(keyCode), entries.indices.contains(index) {
                select(index, fromHover: false)
            }
        }
    }

    func appendSearch(_ scalar: String) {
        if scalar == "\u{7f}" || scalar == "\u{8}" {
            if !searchText.isEmpty { searchText.removeLast() }
        } else {
            let allowed = CharacterSet.alphanumerics.union(.whitespaces).union(.punctuationCharacters)
            let filtered = String(scalar.unicodeScalars.filter { allowed.contains($0) })
            guard !filtered.isEmpty else { return }
            searchText.append(filtered)
        }
        applySearch(searchText)
    }

    func clearSearch() {
        applySearch("")
    }

    func commit() {
        showWork?.cancel()
        showWork = nil
        pendingShow = false
        guard entries.indices.contains(selection) else {
            tearDown(restoreFront: true)
            return
        }
        let target = entries[selection].focused
        let remimize = peekedMinimized.filter { $0.windowID != target.windowID || $0.pid != target.pid }
        PlyLog.write("commit \(target.appName)")
        WindowHistory.shared.record(target)
        rememberSearch()
        let live = Set(censusWindows.map(\.windowID))
        thumbnails.cancelAll()
        thumbnails.settle(live: live)
        panel.hide()
        resetState()
        onSessionEnded?()
        for window in remimize {
            Activator.minimize(window)
        }
        DispatchQueue.main.async { Activator.focus(target) }
    }

    func cancel() {
        tearDown(restoreFront: true)
    }

    // MARK: - Private

    private func rebuildEntries(from windows: [WindowModel]) {
        let group = settings?.groupByApp == true
        entries = WindowGrouping.make(
            windows: windows,
            groupByApp: group,
            ungroup: { self.settings?.isUngrouped(bundleID: $0) == true }
        )
    }

    private func applySearch(_ text: String) {
        searchText = text
        let filtered: [WindowModel]
        if text.isEmpty {
            filtered = allWindows
        } else {
            filtered = allWindows.filter { Self.matches($0, query: text) }
        }
        rebuildEntries(from: filtered)
        if text.isEmpty {
            selection = entries.isEmpty ? 0 : min(selection, entries.count - 1)
            if selection == 0, entries.count > 1 {
                selection = 1
            }
        } else {
            selection = 0
        }
        if pendingShow { revealPanel() }
        refreshPanel()
        prefetchSelection()
        peekSelected()
        onSearchChanged?(searchText)
        rememberSearch()
    }

    private func hideSelectedFromSwitcher() {
        guard entries.indices.contains(selection), let settings else { return }
        let window = entries[selection].focused
        settings.hideWindow(window)
        PlyLog.write("hid from switcher \(window.appName) “\(window.title)”")
        censusWindows.removeAll { $0.windowID == window.windowID && $0.pid == window.pid }
        applySessionFilters()
        applySearch(searchText)
        if entries.isEmpty { cancel() }
    }

    private func removeEntry(at index: Int) {
        guard entries.indices.contains(index) else { return }
        let focusedID = entries[index].focused.windowID
        let removedIDs = Set(entries[index].windows.map(\.windowID))
        censusWindows.removeAll { removedIDs.contains($0.windowID) }
        // If multi-window app, drop only the focused window and rebuild.
        if entries[index].windows.count > 1 {
            censusWindows.removeAll { $0.windowID == focusedID }
        }
        applySessionFilters()
        let filtered: [WindowModel]
        if searchText.isEmpty {
            filtered = allWindows
        } else {
            filtered = allWindows.filter { Self.matches($0, query: searchText) }
        }
        rebuildEntries(from: filtered)
        if entries.isEmpty {
            cancel()
            return
        }
        selection = min(selection, entries.count - 1)
        refreshPanel()
    }

    private func select(_ index: Int, fromHover: Bool = false) {
        guard entries.indices.contains(index) else { return }
        selection = index
        refreshPanel()
        prefetchSelection()
        if fromHover {
            if settings?.hoverRaises == true {
                peekSelected(force: true)
            }
        } else {
            peekSelected(force: false)
        }
    }

    private func selectWindowInEntry(_ windowIndex: Int) {
        guard entries.indices.contains(selection) else { return }
        var entry = entries[selection]
        guard entry.windows.indices.contains(windowIndex) else { return }
        entry.windowIndex = windowIndex
        entries[selection] = entry
        refreshPanel()
        prefetchSelection()
        peekSelected()
    }

    private func peekSelected(force: Bool = false) {
        let allowed = force || settings?.livePreview == true
        guard allowed else { return }
        guard Permissions.accessibilityTrusted, entries.indices.contains(selection) else { return }
        if !force {
            guard readyForCycle else { return }
        }
        let window = entries[selection].focused
        if window.minimized, !peekedMinimized.contains(where: { $0.windowID == window.windowID && $0.pid == window.pid }) {
            peekedMinimized.append(window)
        }
        Activator.peek(window, switchSpace: settings?.livePreviewSwitchesSpace != false)
        panel.keepAbove()
        if window.minimized {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                guard let self, self.panel.isVisible else { return }
                self.prefetchSelection()
                self.refreshPanel()
            }
        }
    }

    private func prefetchSelection() {
        let flat = entries.flatMap(\.windows)
        let priority = entries.indices.contains(selection) ? entries[selection].focused.windowID : nil
        thumbnails.prefetch(windows: flat, prioritize: priority)
    }

    static func matches(_ window: WindowModel, query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        let hay = [
            window.title,
            window.appName,
            window.profileName ?? "",
            window.screenName ?? "",
        ].joined(separator: " ").lowercased()
        if hay.contains(q) { return true }
        let tokens = q.split(whereSeparator: \.isWhitespace).map(String.init)
        if !tokens.isEmpty, tokens.allSatisfy({ hay.contains($0) }) { return true }
        return Self.isSubsequence(q.filter { !$0.isWhitespace }, of: hay)
    }

    private static func isSubsequence(_ needle: String, of hay: String) -> Bool {
        guard !needle.isEmpty else { return true }
        var i = needle.startIndex
        for ch in hay {
            if ch == needle[i] {
                i = needle.index(after: i)
                if i == needle.endIndex { return true }
            }
        }
        return false
    }

    private static func digitIndex(_ keyCode: UInt16) -> Int? {
        let map: [UInt16: Int] = [
            18: 0, 19: 1, 20: 2, 21: 3, 23: 4, 22: 5, 26: 6, 28: 7, 25: 8,
        ]
        return map[keyCode]
    }

    private func searchCharacter(keyCode: UInt16, shift: Bool) -> String? {
        let letters: [UInt16: String] = [
            0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x", 8: "c", 9: "v",
            11: "b", 12: "q", 13: "w", 14: "e", 15: "r", 16: "y", 17: "t", 31: "o", 32: "u",
            34: "i", 35: "p", 37: "l", 38: "j", 40: "k", 45: "n", 46: "m",
            18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 25: "9", 26: "7", 28: "8", 29: "0",
        ]
        guard var ch = letters[keyCode] else { return nil }
        if shift, let scalar = ch.unicodeScalars.first, CharacterSet.letters.contains(scalar) {
            ch = ch.uppercased()
        }
        return ch
    }

    private func scheduleThumbnailRefresh() {
        guard panel.isVisible, !thumbnailRefreshPending else { return }
        thumbnailRefreshPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
            guard let self else { return }
            self.thumbnailRefreshPending = false
            guard self.panel.isVisible else { return }
            self.refreshPanel()
        }
    }

    private func refreshPanel() {
        guard let settings, panel.isVisible else { return }
        panel.update(
            entries: entries,
            selection: selection,
            store: thumbnails,
            settings: settings,
            searchText: searchText
        )
    }

    private func resetState() {
        showWork?.cancel()
        showWork = nil
        pendingShow = false
        censusWindows = []
        allWindows = []
        entries = []
        selection = 0
        readyForCycle = false
        searchText = ""
        originalFrontApp = nil
        spaceSnapshot = nil
        peekedMinimized = []
        removeClickMonitor()
    }

    private func tearDown(restoreFront: Bool) {
        showWork?.cancel()
        showWork = nil
        pendingShow = false
        let live = Set(censusWindows.map(\.windowID))
        thumbnails.cancelAll()
        thumbnails.settle(live: live)
        panel.hide()
        let restore = originalFrontApp
        let snapshot = spaceSnapshot
        let remimize = peekedMinimized
        rememberSearch()
        resetState()
        onSessionEnded?()
        if restoreFront {
            for window in remimize {
                Activator.minimize(window)
            }
            if let snapshot {
                SpaceSwitcher.restore(snapshot)
            }
            if let restore, !restore.isTerminated {
                DispatchQueue.main.async { _ = restore.activate() }
            }
        }
    }

    private func applySessionFilters() {
        var windows = censusWindows
        if sessionCurrentSpaceOnly {
            windows = windows.filter { !$0.onOtherSpace && SpaceSwitcher.isOnCurrentSpace($0.windowID) }
        }
        if sessionCurrentDisplayOnly {
            let screen = SwitcherPanel.activeScreen()
            windows = windows.filter { window in
                if window.frame.isEmpty { return true }
                if !NSScreen.screens.contains(where: { $0.frame.intersects(window.frame) }) { return true }
                return screen.frame.contains(CGPoint(x: window.frame.midX, y: window.frame.midY))
                    || screen.frame.intersects(window.frame)
            }
        }
        allWindows = windows
    }

    private func currentHint() -> String {
        var parts = [L10n.t("W close  Q quit  M min  H hide  F full  X hide from Ply  ← → jump")]
        parts.append(sessionCurrentSpaceOnly ? L10n.t("[ all Spaces") : L10n.t("[ this Space"))
        parts.append(sessionCurrentDisplayOnly ? L10n.t("] all displays") : L10n.t("] this display"))
        if settings?.clickOutsideCancels == true {
            parts.append(L10n.t("click outside cancels"))
        }
        return parts.joined(separator: "  ·  ")
    }

    private func rememberSearch() {
        Self.lastSearch = searchText
        Self.lastSearchAt = Date()
    }

    private func installClickMonitor() {
        removeClickMonitor()
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, self.panel.isVisible else { return }
            let point = NSEvent.mouseLocation
            if !self.panel.frame.contains(point) {
                PlyLog.write("click outside — cancel switcher")
                self.cancel()
            }
            _ = event
        }
    }

    private func removeClickMonitor() {
        if let clickMonitor {
            NSEvent.removeMonitor(clickMonitor)
        }
        clickMonitor = nil
    }
}
