import AppKit

final class SwitcherController {
    var onSessionEnded: (() -> Void)?
    var onSearchChanged: ((String) -> Void)?

    private let panel = SwitcherPanel()
    private let thumbnails = ThumbnailStore()
    private var allWindows: [WindowModel] = []
    private var entries: [SwitcherEntry] = []
    private var selection = 0
    private var readyForCycle = false
    private var searchText = ""
    private var settings: SettingsStore?
    private var thumbnailObserver: NSObjectProtocol?
    private var originalFrontApp: NSRunningApplication?
    private var thumbnailRefreshPending = false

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
        self.allWindows = windows
        self.searchText = ""
        rebuildEntries(from: windows)
        selection = entries.count > 1 ? 1 : 0
        readyForCycle = false
        originalFrontApp = NSWorkspace.shared.frontmostApplication
        refreshPanel()
        panel.show(
            entries: entries,
            selection: selection,
            store: thumbnails,
            settings: settings,
            searchText: searchText
        )
        prefetchSelection()
        peekSelected()
    }

    /// Tab — move between apps / entries.
    func cycle(by delta: Int) {
        guard !entries.isEmpty else { return }
        if !readyForCycle {
            readyForCycle = true
            refreshPanel()
            peekSelected()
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
        if !readyForCycle { readyForCycle = true }
        let count = entry.windows.count
        entry.windowIndex = (entry.windowIndex + delta % count + count) % count
        entries[selection] = entry
        refreshPanel()
        prefetchSelection()
        peekSelected()
    }

    func appendSearch(_ scalar: String) {
        if scalar == "\u{7f}" || scalar == "\u{8}" {
            if !searchText.isEmpty { searchText.removeLast() }
        } else if scalar.count == 1, let ch = scalar.unicodeScalars.first,
                  CharacterSet.alphanumerics.union(.whitespaces).contains(ch) {
            searchText.append(scalar)
        } else {
            return
        }
        applySearch(searchText)
    }

    func clearSearch() {
        applySearch("")
    }

    func commit() {
        guard entries.indices.contains(selection) else {
            tearDown(restoreFront: true)
            return
        }
        let target = entries[selection].focused
        PlyLog.write("commit \(target.appName)")
        WindowHistory.shared.record(target)
        thumbnails.cancelAll()
        panel.hide()
        resetState()
        onSessionEnded?()
        DispatchQueue.main.async { Activator.focus(target) }
    }

    func cancel() {
        tearDown(restoreFront: true)
    }

    // MARK: - Private

    private func rebuildEntries(from windows: [WindowModel]) {
        let group = settings?.groupByApp == true
        entries = WindowGrouping.make(windows: windows, groupByApp: group)
    }

    private func applySearch(_ text: String) {
        searchText = text
        let filtered: [WindowModel]
        if text.isEmpty {
            filtered = allWindows
        } else {
            let q = text.lowercased()
            filtered = allWindows.filter {
                $0.title.lowercased().contains(q) || $0.appName.lowercased().contains(q)
            }
        }
        rebuildEntries(from: filtered)
        selection = entries.isEmpty ? 0 : min(selection, entries.count - 1)
        if selection == 0, entries.count > 1, text.isEmpty {
            selection = 1
        }
        refreshPanel()
        peekSelected()
        onSearchChanged?(searchText)
    }

    private func removeEntry(at index: Int) {
        guard entries.indices.contains(index) else { return }
        let focusedID = entries[index].focused.windowID
        let removedIDs = Set(entries[index].windows.map(\.windowID))
        allWindows.removeAll { removedIDs.contains($0.windowID) }
        // If multi-window app, drop only the focused window and rebuild.
        if entries[index].windows.count > 1 {
            allWindows.removeAll { $0.windowID == focusedID }
        }
        let filtered: [WindowModel]
        if searchText.isEmpty {
            filtered = allWindows
        } else {
            let q = searchText.lowercased()
            filtered = allWindows.filter {
                $0.title.lowercased().contains(q) || $0.appName.lowercased().contains(q)
            }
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
        Activator.peek(entries[selection].focused)
        panel.keepAbove()
    }

    private func prefetchSelection() {
        let flat = entries.flatMap(\.windows)
        let priority = entries.indices.contains(selection) ? entries[selection].focused.windowID : nil
        thumbnails.prefetch(windows: flat, prioritize: priority)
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
        guard let settings else { return }
        panel.update(
            entries: entries,
            selection: selection,
            store: thumbnails,
            settings: settings,
            searchText: searchText
        )
    }

    private func resetState() {
        allWindows = []
        entries = []
        selection = 0
        readyForCycle = false
        searchText = ""
        originalFrontApp = nil
    }

    private func tearDown(restoreFront: Bool) {
        thumbnails.cancelAll()
        panel.hide()
        let restore = originalFrontApp
        resetState()
        onSessionEnded?()
        if restoreFront, let restore, !restore.isTerminated {
            DispatchQueue.main.async { _ = restore.activate() }
        }
    }
}
