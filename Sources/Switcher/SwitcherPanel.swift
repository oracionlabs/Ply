import AppKit
import Carbon

final class SwitcherHUDPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class BareStripScrollView: NSScrollView {
    override func tile() {
        super.tile()
        hideScrollers()
    }

    override func reflectScrolledClipView(_ cView: NSClipView) {
        super.reflectScrolledClipView(cView)
        hideScrollers()
    }

    override func flashScrollers() {
        hideScrollers()
    }

    private func hideScrollers() {
        hasHorizontalScroller = false
        hasVerticalScroller = false
        horizontalScroller?.isHidden = true
        verticalScroller?.isHidden = true
        horizontalScroller?.alphaValue = 0
        verticalScroller?.alphaValue = 0
        let frame = bounds
        if contentView.frame != frame {
            contentView.frame = frame
        }
    }
}

final class SwitcherPanel: NSObject, NSTextFieldDelegate {
    var onSelectIndex: ((Int) -> Void)?
    var onActivateIndex: ((Int) -> Void)?
    var onSelectWindowInEntry: ((Int) -> Void)?
    var onCycleScroll: ((CGFloat) -> Void)?
    var onMiddleClick: ((Int) -> Void)?
    var onCloseAction: ((Int) -> Void)?
    var onMinimizeAction: ((Int) -> Void)?
    var onZoomAction: ((Int) -> Void)?
    var onHideFromSwitcher: ((Int) -> Void)?
    var onSearchEdit: ((String) -> Void)?
    var hoverSelects: (() -> Bool)?

    private let panel: SwitcherHUDPanel
    private let chrome = NSVisualEffectView(frame: .zero)
    private let contrastFill = NSView(frame: .zero)
    private let rootStack = NSStackView()
    private let searchField = NSTextField(string: "")
    private let hintLabel = NSTextField(labelWithString: L10n.t("W close  Q quit  M min  H hide  F full  X hide from Ply  ← → jump"))
    private let emptyLabel = NSTextField(labelWithString: L10n.t("No matching windows"))
    private let grid = NSStackView()
    private let stripScroll = BareStripScrollView()
    private let heroStack = NSStackView()
    private let heroTitle = NSTextField(labelWithString: L10n.t(""))
    private let heroSubtitle = NSTextField(labelWithString: L10n.t(""))
    private let heroPreview = NSImageView()
    private let windowChipRow = NSStackView()
    private var tileViews: [NSView] = []
    private var sizeConstraints: [NSLayoutConstraint] = []
    private var settings: SettingsStore?
    private var scrollMonitor: Any?
    private var lastEntryCount = -1
    private var lastStyle: SwitcherStyle?

    var isVisible: Bool { panel.isVisible }

    override init() {
        panel = SwitcherHUDPanel(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 420),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()

        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.setAccessibilityRole(.group)
        panel.setAccessibilityLabel(L10n.t("Ply window switcher"))

        chrome.material = .hudWindow
        chrome.blendingMode = .behindWindow
        chrome.state = .active
        chrome.wantsLayer = true
        chrome.layer?.cornerRadius = 18
        chrome.autoresizingMask = [.width, .height]
        contrastFill.wantsLayer = true
        contrastFill.autoresizingMask = [.width, .height]
        panel.contentView = chrome
        contrastFill.frame = chrome.bounds
        chrome.addSubview(contrastFill, positioned: .below, relativeTo: nil)

        searchField.placeholderString = L10n.t("Search windows…")
        searchField.font = .systemFont(ofSize: 15, weight: .medium)
        searchField.isBordered = true
        searchField.isBezeled = true
        searchField.bezelStyle = .roundedBezel
        searchField.focusRingType = .default
        searchField.delegate = self
        searchField.isHidden = false
        searchField.isEditable = true
        searchField.isSelectable = true
        searchField.setAccessibilityRole(.textField)
        searchField.setAccessibilityLabel(L10n.t("Search windows"))
        searchField.setAccessibilityHelp(L10n.t("Type to filter. Input methods can compose here."))

        hintLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.alignment = .center
        hintLabel.lineBreakMode = .byTruncatingTail
        hintLabel.maximumNumberOfLines = 2
        hintLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        hintLabel.setAccessibilityLabel(L10n.t("Switcher shortcuts"))

        stripScroll.drawsBackground = false
        stripScroll.borderType = .noBorder
        stripScroll.hasHorizontalScroller = false
        stripScroll.hasVerticalScroller = false
        stripScroll.autohidesScrollers = true
        stripScroll.scrollerStyle = .overlay
        stripScroll.horizontalScrollElasticity = .allowed
        stripScroll.verticalScrollElasticity = .none
        stripScroll.translatesAutoresizingMaskIntoConstraints = false
        grid.translatesAutoresizingMaskIntoConstraints = false
        stripScroll.documentView = grid

        emptyLabel.font = .systemFont(ofSize: 13, weight: .medium)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.isHidden = true

        grid.orientation = .vertical
        grid.alignment = .centerX
        grid.spacing = 14

        heroTitle.font = .systemFont(ofSize: 15, weight: .semibold)
        heroTitle.alignment = .center
        heroTitle.lineBreakMode = .byTruncatingTail
        heroSubtitle.font = .systemFont(ofSize: 12, weight: .medium)
        heroSubtitle.textColor = .secondaryLabelColor
        heroSubtitle.alignment = .center
        heroSubtitle.lineBreakMode = .byTruncatingTail

        heroPreview.imageScaling = .scaleProportionallyUpOrDown
        heroPreview.wantsLayer = true
        heroPreview.layer?.cornerRadius = 10
        heroPreview.layer?.masksToBounds = true
        heroPreview.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.28).cgColor

        windowChipRow.orientation = .horizontal
        windowChipRow.alignment = .centerY
        windowChipRow.spacing = 8
        windowChipRow.edgeInsets = NSEdgeInsets(top: 0, left: 4, bottom: 0, right: 4)

        heroStack.orientation = .vertical
        heroStack.alignment = .centerX
        heroStack.spacing = 8
        heroStack.isHidden = true
        heroStack.addArrangedSubview(heroTitle)
        heroStack.addArrangedSubview(heroSubtitle)
        heroStack.addArrangedSubview(heroPreview)
        heroStack.addArrangedSubview(windowChipRow)

        let brandMark = NSTextField(labelWithString: "\(Brand.name) · \(Brand.company)")
        brandMark.font = .monospacedSystemFont(ofSize: 10, weight: .semibold)
        brandMark.textColor = .tertiaryLabelColor
        brandMark.alignment = .center
        brandMark.isSelectable = false
        brandMark.setAccessibilityLabel(L10n.t("%@ from %@", Brand.name, Brand.company))

        rootStack.orientation = .vertical
        rootStack.alignment = .centerX
        rootStack.spacing = 12
        rootStack.edgeInsets = NSEdgeInsets(top: 16, left: 18, bottom: 12, right: 18)
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        rootStack.addArrangedSubview(searchField)
        rootStack.addArrangedSubview(hintLabel)
        rootStack.addArrangedSubview(emptyLabel)
        rootStack.addArrangedSubview(stripScroll)
        rootStack.addArrangedSubview(heroStack)
        rootStack.addArrangedSubview(brandMark)
        chrome.addSubview(rootStack)

        NSLayoutConstraint.activate([
            rootStack.leadingAnchor.constraint(equalTo: chrome.leadingAnchor),
            rootStack.trailingAnchor.constraint(equalTo: chrome.trailingAnchor),
            rootStack.topAnchor.constraint(equalTo: chrome.topAnchor),
            rootStack.bottomAnchor.constraint(equalTo: chrome.bottomAnchor),
            searchField.widthAnchor.constraint(greaterThanOrEqualToConstant: 280),
            searchField.heightAnchor.constraint(equalToConstant: 28),
            hintLabel.widthAnchor.constraint(lessThanOrEqualTo: rootStack.widthAnchor, constant: -36),
            stripScroll.widthAnchor.constraint(equalTo: rootStack.widthAnchor, constant: -36),
            grid.leadingAnchor.constraint(equalTo: stripScroll.contentView.leadingAnchor),
            grid.topAnchor.constraint(equalTo: stripScroll.contentView.topAnchor),
            grid.heightAnchor.constraint(greaterThanOrEqualTo: stripScroll.contentView.heightAnchor),
            grid.widthAnchor.constraint(greaterThanOrEqualTo: stripScroll.contentView.widthAnchor),
            windowChipRow.widthAnchor.constraint(lessThanOrEqualTo: rootStack.widthAnchor, constant: -36),
        ])

        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, self.panel.isVisible, self.settings?.scrollToCycle == true else { return event }
            self.onCycleScroll?(event.scrollingDeltaY)
            return nil
        }
    }

    func show(
        entries: [SwitcherEntry],
        selection: Int,
        store: ThumbnailStore,
        settings: SettingsStore,
        searchText: String
    ) {
        self.settings = settings
        if panel.contentView == nil {
            panel.contentView = chrome
        }
        rebuild(entries: entries, selection: selection, store: store, settings: settings, searchText: searchText)
        fitPanelToScreen()
        applyContrast()
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(searchField)
    }

    func update(
        entries: [SwitcherEntry],
        selection: Int,
        store: ThumbnailStore?,
        settings: SettingsStore,
        searchText: String
    ) {
        self.settings = settings
        guard let store else { return }
        let needsRebuild =
            lastEntryCount != entries.count
            || lastStyle != settings.style
            || searchField.stringValue != searchText
        if needsRebuild {
            rebuild(entries: entries, selection: selection, store: store, settings: settings, searchText: searchText)
            fitPanelToScreen()
            return
        }
        applySelection(entries: entries, selection: selection, store: store, settings: settings)
    }

    func keepAbove() { panel.orderFrontRegardless() }

    var frame: NSRect { panel.frame }

    var searchText: String { searchField.stringValue }

    func imeIsComposing() -> Bool {
        if let editor = searchField.currentEditor() as? NSTextView, editor.hasMarkedText() {
            return true
        }
        return false
    }

    static func usesCompositionInput() -> Bool {
        imeIsComposingSource()
    }

    /// Letter shortcuts stay available on a CJK keyboard until marked text appears.
    static func usesIMEKeyboard() -> Bool {
        imeIsComposingSource()
    }

    private static func imeIsComposingSource() -> Bool {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return false }
        let ptr = TISGetInputSourceProperty(source, kTISPropertyInputSourceType)
        let type = ptr.map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String } ?? ""
        if type == (kTISTypeKeyboardInputMode as String) { return true }
        let idPtr = TISGetInputSourceProperty(source, kTISPropertyInputSourceID)
        let ident = idPtr.map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String } ?? ""
        let lower = ident.lowercased()
        return lower.contains("kotoeri")
            || lower.contains("japanese")
            || lower.contains("pinyin")
            || lower.contains("zhuyin")
            || lower.contains("hangul")
            || lower.contains("korean")
            || lower.contains("ime")
    }

    func hide() {
        panel.orderOut(nil)
        clearTiles()
        heroPreview.image = nil
        searchField.stringValue = ""
        searchField.isHidden = false
        heroStack.isHidden = true
        // Drop the window backing store while the HUD is closed.
        panel.contentView = nil
    }

    func setHint(_ text: String) {
        hintLabel.stringValue = text
        hintLabel.setAccessibilityLabel(text)
    }

    func controlTextDidChange(_ obj: Notification) {
        onSearchEdit?(searchField.stringValue)
    }

    // MARK: - Build

    private func clearTiles() {
        tileViews.forEach { $0.removeFromSuperview() }
        tileViews = []
        grid.arrangedSubviews.forEach { $0.removeFromSuperview() }
        windowChipRow.arrangedSubviews.forEach {
            windowChipRow.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        NSLayoutConstraint.deactivate(sizeConstraints)
        sizeConstraints = []
    }

    private func rebuild(
        entries: [SwitcherEntry],
        selection: Int,
        store: ThumbnailStore,
        settings: SettingsStore,
        searchText: String
    ) {
        clearTiles()
        lastEntryCount = entries.count
        lastStyle = settings.style
        if searchField.stringValue != searchText, !imeIsComposing() {
            searchField.stringValue = searchText
        }
        searchField.isHidden = false
        applyContrast()
        emptyLabel.isHidden = !entries.isEmpty
        grid.isHidden = entries.isEmpty
        stripScroll.isHidden = entries.isEmpty

        let screen = Self.activeScreen()
        let style = settings.style

        if style == .native {
            rebuildNative(
                entries: entries,
                selection: selection,
                store: store,
                settings: settings,
                screen: screen,
                searchVisible: true
            )
            return
        }

        heroStack.isHidden = true
        let windows = entries.map(\.focused)
        let layout = Self.fitLayout(
            count: max(windows.count, 1),
            screenWidth: screen.visibleFrame.width,
            screenHeight: screen.visibleFrame.height,
            preset: settings.tileSize,
            style: style,
            searchVisible: true
        )
        grid.orientation = .vertical
        grid.spacing = layout.rowSpacing
        rootStack.edgeInsets = NSEdgeInsets(
            top: layout.padding, left: layout.padding, bottom: layout.padding, right: layout.padding
        )

        let columns = style == .list ? 1 : layout.columns
        var index = 0
        while index < windows.count {
            let row = NSStackView()
            row.orientation = style == .list ? .vertical : .horizontal
            row.alignment = style == .list ? .leading : .centerY
            row.spacing = layout.spacing

            let end = min(index + columns, windows.count)
            for i in index..<end {
                let tile = TileView(
                    tileWidth: layout.tileWidth,
                    previewHeight: layout.previewHeight,
                    style: style
                )
                let window = windows[i]
                tile.configure(
                    window: window,
                    selected: i == selection,
                    icon: store.icon(for: window),
                    thumbnail: store.thumbnail(for: window),
                    pending: store.isPending(windowID: window.windowID),
                    settings: settings,
                    countBadge: entries[i].windowCount > 1 ? entries[i].windowCount : nil,
                    displayTitle: DisplayInfo.switcherTitle(for: window, among: windows)
                )
                let captured = i
                tile.onHover = { [weak self] in
                    guard let self, self.hoverSelects?() ?? true else { return }
                    self.onSelectIndex?(captured)
                }
                tile.onClick = { [weak self] in self?.onActivateIndex?(captured) }
                tile.onMiddleClick = { [weak self] in self?.onMiddleClick?(captured) }
                tile.onClose = { [weak self] in self?.onCloseAction?(captured) }
                tile.onMinimize = { [weak self] in self?.onMinimizeAction?(captured) }
                tile.onZoom = { [weak self] in self?.onZoomAction?(captured) }
                tile.onHideFromSwitcher = { [weak self] in self?.onHideFromSwitcher?(captured) }
                row.addArrangedSubview(tile)
                tileViews.append(tile)
                let w = tile.widthAnchor.constraint(equalToConstant: layout.tileWidth)
                let h = tile.heightAnchor.constraint(equalToConstant: layout.tileHeight)
                w.isActive = true
                h.isActive = true
                sizeConstraints.append(contentsOf: [w, h])
            }
            grid.addArrangedSubview(row)
            index = end
        }

        let maxW = max(screen.visibleFrame.width - 48, 320)
        let maxH = max(screen.visibleFrame.height - 48, 240)
        panel.setContentSize(NSSize(
            width: min(layout.panelWidth, maxW),
            height: min(layout.panelHeight, maxH)
        ))
        panel.layoutIfNeeded()
        let contentH = max(grid.fittingSize.height, layout.tileHeight)
        let cap = max(min(layout.panelHeight - 96, maxH - 120), layout.tileHeight)
        sizeStrip(height: min(contentH, cap))
    }

    private func rebuildNative(
        entries: [SwitcherEntry],
        selection: Int,
        store: ThumbnailStore,
        settings: SettingsStore,
        screen: NSScreen,
        searchVisible: Bool
    ) {
        heroStack.isHidden = false
        grid.orientation = .horizontal
        grid.alignment = .centerY
        grid.spacing = 10
        rootStack.edgeInsets = NSEdgeInsets(top: 18, left: 22, bottom: 18, right: 22)

        let preferredChip: CGFloat = settings.tileSize == .large ? 72 : (settings.tileSize == .small ? 52 : 64)
        let maxStripW = min(screen.visibleFrame.width - 48, 980)
        let previewW = min(maxStripW - 44, 720)
        let count = max(entries.count, 1)
        var spacing: CGFloat = count > 8 ? 6 : 10
        let titleExtra: CGFloat = settings.showTitles ? 44 : 16
        let stripInner = max(maxStripW - 48, 240)
        var chipW = preferredChip + titleExtra
        let gaps = CGFloat(max(count - 1, 0))
        if CGFloat(count) * chipW + gaps * spacing > stripInner {
            spacing = min(spacing, 4)
            chipW = max(32, floor((stripInner - gaps * spacing) / CGFloat(count)))
        }
        grid.spacing = spacing
        let chipTitles = settings.showTitles && chipW >= 72
        let chip = min(preferredChip, max(28, chipW - (chipTitles ? 16 : 8)))
        let stripH = chip + (chipTitles ? 34 : 10)
        let chipsH: CGFloat = 36
        let searchH: CGFloat = searchVisible ? 58 : 0
        let maxPanelH = max(screen.visibleFrame.height - 48, 240)
        let reservedH = 18 + searchH + stripH + 12 + 40 + chipsH + 18 + (entries.isEmpty ? 28 : 0)
        let previewH = min(previewW * 0.42, max(120, maxPanelH - reservedH))

        for (i, entry) in entries.enumerated() {
            let appChip = AppChipView(size: chip)
            let icon = store.icon(for: entry.focused)
            appChip.configure(
                icon: icon,
                title: entry.appName,
                selected: i == selection,
                count: entry.windowCount,
                showsTitle: chipTitles
            )
            let captured = i
            appChip.onHover = { [weak self] in
                guard let self, self.hoverSelects?() ?? true else { return }
                self.onSelectIndex?(captured)
            }
            appChip.onClick = { [weak self] in self?.onActivateIndex?(captured) }
            appChip.onHideFromSwitcher = { [weak self] in self?.onHideFromSwitcher?(captured) }
            appChip.onClose = { [weak self] in self?.onCloseAction?(captured) }
            appChip.onMinimize = { [weak self] in self?.onMinimizeAction?(captured) }
            appChip.onZoom = { [weak self] in self?.onZoomAction?(captured) }
            grid.addArrangedSubview(appChip)
            tileViews.append(appChip)
            let w = appChip.widthAnchor.constraint(equalToConstant: chipW)
            let h = appChip.heightAnchor.constraint(equalToConstant: stripH)
            w.isActive = true
            h.isActive = true
            sizeConstraints.append(contentsOf: [w, h])
        }

        let pw = heroPreview.widthAnchor.constraint(equalToConstant: previewW)
        let ph = heroPreview.heightAnchor.constraint(equalToConstant: previewH)
        pw.isActive = true
        ph.isActive = true
        sizeConstraints.append(contentsOf: [pw, ph])

        applySelection(entries: entries, selection: selection, store: store, settings: settings)

        let contentW = CGFloat(count) * chipW + CGFloat(max(count - 1, 0)) * spacing + 48
        let panelW = min(max(contentW, previewW + 44), maxStripW)
        let panelH = min(reservedH + previewH, maxPanelH)
        panel.setContentSize(NSSize(width: panelW, height: panelH))
        sizeStrip(height: stripH)
        scrollSelectedChip(selection)
    }

    private func applySelection(
        entries: [SwitcherEntry],
        selection: Int,
        store: ThumbnailStore,
        settings: SettingsStore
    ) {
        guard entries.indices.contains(selection) else { return }

        if settings.style == .native {
            for (i, view) in tileViews.enumerated() {
                guard let chip = view as? AppChipView, entries.indices.contains(i) else { continue }
                chip.configure(
                    icon: store.icon(for: entries[i].focused),
                    title: entries[i].appName,
                    selected: i == selection,
                    count: entries[i].windowCount,
                    showsTitle: chip.showsTitle
                )
            }

            let entry = entries[selection]
            let window = entry.focused
            let siblings = entries.flatMap(\.windows)
            heroTitle.stringValue = DisplayInfo.switcherTitle(for: window, among: siblings)
            heroTitle.isHidden = !settings.showTitles
            if entry.windowCount > 1 {
                heroSubtitle.stringValue = L10n.t("%d windows · ⌘` next window", entry.windowCount)
                heroSubtitle.isHidden = false
            } else {
                heroSubtitle.stringValue = entry.appName
                heroSubtitle.isHidden = entry.appName == heroTitle.stringValue
            }

            if let thumb = store.thumbnail(for: window) {
                heroPreview.image = thumb
                heroPreview.alphaValue = 1
            } else if store.isPending(windowID: window.windowID) {
                heroPreview.image = store.icon(for: window)
                heroPreview.alphaValue = 0.45
            } else {
                heroPreview.image = store.icon(for: window)
                heroPreview.alphaValue = 1
            }

            windowChipRow.arrangedSubviews.forEach {
                windowChipRow.removeArrangedSubview($0)
                $0.removeFromSuperview()
            }
            if entry.windowCount > 1 {
                windowChipRow.isHidden = false
                for (wi, win) in entry.windows.enumerated() {
                    let pill = WindowPillView()
                    pill.configure(
                        title: DisplayInfo.switcherTitle(for: win, among: entry.windows),
                        selected: wi == entry.windowIndex
                    )
                    let captured = wi
                    pill.onClick = { [weak self] in self?.onSelectWindowInEntry?(captured) }
                    windowChipRow.addArrangedSubview(pill)
                }
            } else {
                windowChipRow.isHidden = true
            }
            scrollSelectedChip(selection)
            return
        }

        // Non-native: update tiles in place.
        for (i, view) in tileViews.enumerated() {
            guard let tile = view as? TileView, entries.indices.contains(i) else { continue }
            let window = entries[i].focused
            tile.configure(
                window: window,
                selected: i == selection,
                icon: store.icon(for: window),
                thumbnail: store.thumbnail(for: window),
                pending: store.isPending(windowID: window.windowID),
                settings: settings,
                countBadge: entries[i].windowCount > 1 ? entries[i].windowCount : nil,
                displayTitle: DisplayInfo.switcherTitle(for: window, among: entries.map(\.focused))
            )
        }
    }

    private func applyContrast() {
        let light = panel.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua
        chrome.material = light ? .menu : .hudWindow
        let fill = light
            ? NSColor.windowBackgroundColor.withAlphaComponent(0.92)
            : NSColor.black.withAlphaComponent(0.55)
        contrastFill.layer?.backgroundColor = fill.cgColor
        contrastFill.layer?.cornerRadius = 18
        hintLabel.textColor = light ? NSColor.labelColor.withAlphaComponent(0.72) : .secondaryLabelColor
        emptyLabel.textColor = light ? .labelColor : .secondaryLabelColor
        searchField.textColor = .labelColor
    }

    private func positionOnPointerScreen() {
        fitPanelToScreen()
    }

    private func fitPanelToScreen() {
        let screen = Self.activeScreen()
        let visible = screen.visibleFrame.insetBy(dx: 16, dy: 16)
        panel.layoutIfNeeded()
        var size = panel.frame.size
        let width = min(max(size.width, 280), visible.width)
        let height = min(max(size.height, 160), visible.height)
        if abs(width - size.width) > 0.5 || abs(height - size.height) > 0.5 {
            panel.setContentSize(NSSize(width: width, height: height))
            size = panel.frame.size
        }
        let x = min(max(visible.midX - size.width / 2, visible.minX), visible.maxX - size.width)
        let y = min(max(visible.midY - size.height / 2, visible.minY), visible.maxY - size.height)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func sizeStrip(height: CGFloat) {
        let stale = sizeConstraints.filter { ($0.firstItem as? NSScrollView) === stripScroll }
        NSLayoutConstraint.deactivate(stale)
        sizeConstraints.removeAll { ($0.firstItem as? NSScrollView) === stripScroll }
        let heightConstraint = stripScroll.heightAnchor.constraint(equalToConstant: height)
        heightConstraint.isActive = true
        sizeConstraints.append(heightConstraint)
        stripScroll.hasHorizontalScroller = false
        stripScroll.hasVerticalScroller = false
    }

    private func scrollSelectedChip(_ selection: Int) {
        guard tileViews.indices.contains(selection) else { return }
        stripScroll.layoutSubtreeIfNeeded()
        let chip = tileViews[selection]
        let rect = chip.convert(chip.bounds, to: grid)
        stripScroll.contentView.scrollToVisible(rect.insetBy(dx: -12, dy: 0))
    }

    static func activeScreen() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        let usable = NSScreen.screens.filter { $0.frame.width >= 800 && $0.frame.height >= 500 }
        if let underMouse = usable.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
            return underMouse
        }
        return NSScreen.main ?? usable.first ?? NSScreen.screens[0]
    }

    private static func fitLayout(
        count: Int,
        screenWidth: CGFloat,
        screenHeight: CGFloat,
        preset: TileSizePreset,
        style: SwitcherStyle,
        searchVisible: Bool
    ) -> (
        tileWidth: CGFloat,
        tileHeight: CGFloat,
        previewHeight: CGFloat,
        spacing: CGFloat,
        rowSpacing: CGFloat,
        padding: CGFloat,
        columns: Int,
        panelWidth: CGFloat,
        panelHeight: CGFloat
    ) {
        if style == .list {
            let width = min(520, screenWidth - 80)
            let rowH: CGFloat = 44
            let padding: CGFloat = 16
            let searchH: CGFloat = searchVisible ? 58 : 0
            let height = padding * 2 + searchH + rowH * CGFloat(max(count, 1)) + 8 * CGFloat(max(count - 1, 0))
            return (width - 32, rowH, 0, 8, 8, padding, 1, width, min(height, screenHeight * 0.75))
        }

        let n = max(count, 1)
        let padding: CGFloat = 20
        let spacing: CGFloat = 14
        let rowSpacing: CGFloat = 14
        let margin: CGFloat = 64
        let ideal = preset.idealWidth
        let preferredMin = preset.preferredMin
        let hardMin: CGFloat = style == .icons ? 96 : 160
        let maxPanelW = screenWidth - margin
        let maxPanelH = min(screenHeight - 80, screenHeight * 0.75) - (searchVisible ? 58 : 0)

        func metrics(columns: Int) -> (tileW: CGFloat, panelW: CGFloat, panelH: CGFloat, previewH: CGFloat, tileH: CGFloat)? {
            let cols = max(columns, 1)
            let rows = Int(ceil(Double(n) / Double(cols)))
            let availableW = maxPanelW - padding * 2 - spacing * CGFloat(cols - 1)
            let tileW = min(ideal, floor(availableW / CGFloat(cols)))
            guard tileW >= hardMin else { return nil }
            let previewH: CGFloat = style == .icons ? tileW * 0.55 : tileW * 0.68
            let titleBlock: CGFloat = 34
            let tileH = (style == .icons ? tileW * 0.7 : previewH) + titleBlock
            let panelW = padding * 2 + tileW * CGFloat(cols) + spacing * CGFloat(cols - 1)
            let panelH = padding * 2 + tileH * CGFloat(rows) + rowSpacing * CGFloat(rows - 1) + (searchVisible ? 58 : 0)
            guard panelH <= maxPanelH + 1 else { return nil }
            return (tileW, panelW, panelH, previewH, tileH)
        }

        var bestCols = n
        var best = metrics(columns: n)
        if let current = best, current.tileW < preferredMin {
            for cols in stride(from: Int(ceil(Double(n) / 2.0)), through: n, by: 1).reversed() {
                if let candidate = metrics(columns: cols), candidate.tileW >= preferredMin {
                    best = candidate
                    bestCols = cols
                    break
                }
            }
        }
        if best == nil || (best?.tileW ?? 0) < preferredMin {
            var widest: CGFloat = 0
            for cols in 1...n {
                if let candidate = metrics(columns: cols), candidate.tileW > widest {
                    widest = candidate.tileW
                    best = candidate
                    bestCols = cols
                }
            }
        }

        let chosen = best ?? (hardMin, maxPanelW, 320, hardMin * 0.6, hardMin)
        return (chosen.tileW, chosen.tileH, chosen.previewH, spacing, rowSpacing, padding, bestCols, min(chosen.panelW, maxPanelW), chosen.panelH)
    }
}

// MARK: - Native app chip

final class AppChipView: NSView {
    var onHover: (() -> Void)?
    var onClick: (() -> Void)?
    var onHideFromSwitcher: (() -> Void)?
    var onClose: (() -> Void)?
    var onMinimize: (() -> Void)?
    var onZoom: (() -> Void)?

    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: L10n.t(""))
    private let countBadge = NSTextField(labelWithString: L10n.t(""))
    private let size: CGFloat
    private var tracking: NSTrackingArea?
    private var selected = false
    private var hovered = false
    private(set) var showsTitle = true

    init(size: CGFloat) {
        self.size = size
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.borderWidth = 2
        setAccessibilityElement(true)
        setAccessibilityRole(.button)

        iconView.imageScaling = .scaleProportionallyUpOrDown
        titleLabel.font = .systemFont(ofSize: 11, weight: .medium)
        titleLabel.alignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        countBadge.font = .systemFont(ofSize: 10, weight: .bold)
        countBadge.textColor = .white
        countBadge.alignment = .center
        countBadge.drawsBackground = true
        countBadge.backgroundColor = .controlAccentColor
        countBadge.wantsLayer = true
        countBadge.layer?.cornerRadius = 8
        countBadge.isHidden = true

        let stack = NSStackView(views: [iconView, titleLabel])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        countBadge.translatesAutoresizingMaskIntoConstraints = false
        addSubview(countBadge)

        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: size),
            iconView.heightAnchor.constraint(equalToConstant: size),
            titleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: size + 36),
            titleLabel.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -8),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            countBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 16),
            countBadge.heightAnchor.constraint(equalToConstant: 16),
            countBadge.trailingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 4),
            countBadge.topAnchor.constraint(equalTo: iconView.topAnchor, constant: -2),
        ])

        let menu = NSMenu()
        menu.addItem(withTitle: L10n.t("Close Window"), action: #selector(menuClose), keyEquivalent: "")
        menu.addItem(withTitle: L10n.t("Minimize"), action: #selector(menuMinimize), keyEquivalent: "")
        menu.addItem(withTitle: L10n.t("Zoom"), action: #selector(menuZoom), keyEquivalent: "")
        menu.addItem(withTitle: L10n.t("Hide from Ply"), action: #selector(menuHideFromSwitcher), keyEquivalent: "")
        for item in menu.items { item.target = self }
        self.menu = menu
    }

    @objc private func menuClose() { onClose?() }
    @objc private func menuMinimize() { onMinimize?() }
    @objc private func menuZoom() { onZoom?() }
    @objc private func menuHideFromSwitcher() { onHideFromSwitcher?() }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func configure(icon: NSImage, title: String, selected: Bool, count: Int, showsTitle: Bool = true) {
        self.selected = selected
        self.showsTitle = showsTitle
        iconView.image = icon
        titleLabel.stringValue = title
        titleLabel.isHidden = !showsTitle
        let extra = count > 1 ? ", \(count) windows" : ""
        setAccessibilityLabel("\(title)\(extra)")
        setAccessibilitySelected(selected)
        if count > 1 {
            countBadge.stringValue = " \(count) "
            countBadge.isHidden = false
        } else {
            countBadge.isHidden = true
        }
        applyChrome()
    }

    private func applyChrome() {
        if selected {
            layer?.borderColor = NSColor.controlAccentColor.cgColor
            layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.18).cgColor
        } else if hovered {
            layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.34).cgColor
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.08).cgColor
        } else {
            layer?.borderColor = NSColor.clear.cgColor
            layer?.backgroundColor = NSColor.clear.cgColor
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        applyChrome()
        onHover?()
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        applyChrome()
    }

    override func mouseDown(with event: NSEvent) { onClick?() }
}

final class WindowPillView: NSView {
    var onClick: (() -> Void)?
    private let label = NSTextField(labelWithString: L10n.t(""))
    private var tracking: NSTrackingArea?
    private var selected = false
    private var hovered = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.borderWidth = 1
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            widthAnchor.constraint(lessThanOrEqualToConstant: 180),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func configure(title: String, selected: Bool) {
        self.selected = selected
        label.stringValue = title
        setAccessibilityLabel(title)
        setAccessibilitySelected(selected)
        applyChrome()
    }

    private func applyChrome() {
        if selected {
            layer?.borderColor = NSColor.controlAccentColor.cgColor
            layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.2).cgColor
        } else if hovered {
            layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.38).cgColor
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.12).cgColor
        } else {
            layer?.borderColor = NSColor.separatorColor.cgColor
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        applyChrome()
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        applyChrome()
    }

    override func mouseDown(with event: NSEvent) { onClick?() }
}

// MARK: - Classic tile

final class TileView: NSView {
    var onHover: (() -> Void)?
    var onClick: (() -> Void)?
    var onMiddleClick: (() -> Void)?
    var onClose: (() -> Void)?
    var onMinimize: (() -> Void)?
    var onZoom: (() -> Void)?
    var onHideFromSwitcher: (() -> Void)?

    private let preview = NSImageView()
    private let placeholder = NSView()
    private let hintLabel = NSTextField(labelWithString: L10n.t("Loading…"))
    private let iconBadge = NSImageView()
    private let titleLabel = NSTextField(labelWithString: L10n.t(""))
    private let statusBadge = NSTextField(labelWithString: L10n.t(""))
    private let countBadge = NSTextField(labelWithString: L10n.t(""))
    private let style: SwitcherStyle
    private var tracking: NSTrackingArea?
    private var selected = false
    private var hovered = false

    init(tileWidth: CGFloat, previewHeight: CGFloat, style: SwitcherStyle) {
        self.style = style
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = style == .list ? 8 : 12
        layer?.borderWidth = style == .list ? 2 : 3
        setAccessibilityElement(true)
        setAccessibilityRole(.button)

        preview.imageScaling = .scaleProportionallyUpOrDown
        preview.wantsLayer = true
        preview.layer?.cornerRadius = 8
        preview.layer?.masksToBounds = true
        preview.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.25).cgColor

        placeholder.wantsLayer = true
        placeholder.layer?.cornerRadius = 8
        placeholder.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.08).cgColor

        hintLabel.font = .systemFont(ofSize: 11, weight: .medium)
        hintLabel.textColor = .secondaryLabelColor
        hintLabel.alignment = .center
        hintLabel.isHidden = true

        iconBadge.imageScaling = .scaleProportionallyUpOrDown
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1

        statusBadge.font = .systemFont(ofSize: 10, weight: .semibold)
        statusBadge.textColor = .secondaryLabelColor
        statusBadge.isHidden = true

        countBadge.font = .systemFont(ofSize: 10, weight: .bold)
        countBadge.textColor = .white
        countBadge.alignment = .center
        countBadge.drawsBackground = true
        countBadge.backgroundColor = .controlAccentColor
        countBadge.wantsLayer = true
        countBadge.layer?.cornerRadius = 8
        countBadge.isHidden = true

        let previewBox = NSView()
        previewBox.translatesAutoresizingMaskIntoConstraints = false
        for view in [placeholder, preview, hintLabel, iconBadge, countBadge] {
            view.translatesAutoresizingMaskIntoConstraints = false
            previewBox.addSubview(view)
        }

        if style == .list {
            let row = NSStackView(views: [iconBadge, titleLabel, statusBadge])
            row.orientation = .horizontal
            row.spacing = 10
            row.alignment = .centerY
            row.translatesAutoresizingMaskIntoConstraints = false
            addSubview(row)
            iconBadge.widthAnchor.constraint(equalToConstant: 28).isActive = true
            iconBadge.heightAnchor.constraint(equalToConstant: 28).isActive = true
            NSLayoutConstraint.activate([
                row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
                row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
                row.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
            previewBox.isHidden = true
        } else {
            let column = NSStackView(views: [previewBox, titleLabel, statusBadge])
            column.orientation = .vertical
            column.alignment = .centerX
            column.spacing = 6
            column.translatesAutoresizingMaskIntoConstraints = false
            addSubview(column)
            let badge: CGFloat = 32
            NSLayoutConstraint.activate([
                previewBox.widthAnchor.constraint(equalToConstant: max(tileWidth - 20, 80)),
                previewBox.heightAnchor.constraint(equalToConstant: max(previewHeight, style == .icons ? tileWidth * 0.55 : 80)),
                titleLabel.widthAnchor.constraint(equalToConstant: max(tileWidth - 20, 80)),
                placeholder.leadingAnchor.constraint(equalTo: previewBox.leadingAnchor),
                placeholder.trailingAnchor.constraint(equalTo: previewBox.trailingAnchor),
                placeholder.topAnchor.constraint(equalTo: previewBox.topAnchor),
                placeholder.bottomAnchor.constraint(equalTo: previewBox.bottomAnchor),
                preview.leadingAnchor.constraint(equalTo: previewBox.leadingAnchor),
                preview.trailingAnchor.constraint(equalTo: previewBox.trailingAnchor),
                preview.topAnchor.constraint(equalTo: previewBox.topAnchor),
                preview.bottomAnchor.constraint(equalTo: previewBox.bottomAnchor),
                hintLabel.centerXAnchor.constraint(equalTo: previewBox.centerXAnchor),
                hintLabel.centerYAnchor.constraint(equalTo: previewBox.centerYAnchor),
                iconBadge.widthAnchor.constraint(equalToConstant: badge),
                iconBadge.heightAnchor.constraint(equalToConstant: badge),
                iconBadge.leadingAnchor.constraint(equalTo: previewBox.leadingAnchor, constant: 8),
                iconBadge.bottomAnchor.constraint(equalTo: previewBox.bottomAnchor, constant: -8),
                countBadge.heightAnchor.constraint(equalToConstant: 16),
                countBadge.trailingAnchor.constraint(equalTo: previewBox.trailingAnchor, constant: -6),
                countBadge.topAnchor.constraint(equalTo: previewBox.topAnchor, constant: 6),
                column.centerXAnchor.constraint(equalTo: centerXAnchor),
                column.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
        }

        let menu = NSMenu()
        menu.addItem(withTitle: L10n.t("Close Window"), action: #selector(menuClose), keyEquivalent: "")
        menu.addItem(withTitle: L10n.t("Minimize"), action: #selector(menuMinimize), keyEquivalent: "")
        menu.addItem(withTitle: L10n.t("Zoom"), action: #selector(menuZoom), keyEquivalent: "")
        menu.addItem(withTitle: L10n.t("Hide from Ply"), action: #selector(menuHideFromSwitcher), keyEquivalent: "")
        for item in menu.items { item.target = self }
        self.menu = menu
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func configure(
        window: WindowModel,
        selected: Bool,
        icon: NSImage,
        thumbnail: NSImage?,
        pending: Bool,
        settings: SettingsStore,
        countBadge: Int? = nil,
        displayTitle: String? = nil
    ) {
        titleLabel.stringValue = displayTitle ?? (window.title.isEmpty ? window.appName : window.title)
        titleLabel.isHidden = !settings.showTitles && style != .list
        iconBadge.image = icon
        iconBadge.isHidden = !settings.showAppBadge && style != .list && style != .icons

        if let badge = window.badgeText {
            statusBadge.stringValue = badge
            statusBadge.isHidden = false
        } else {
            statusBadge.isHidden = true
        }

        if let countBadge, countBadge > 1 {
            self.countBadge.stringValue = " \(countBadge) "
            self.countBadge.isHidden = false
        } else {
            self.countBadge.isHidden = true
        }

        switch settings.style {
        case .thumbnails, .native:
            if let thumbnail {
                preview.image = thumbnail
                preview.alphaValue = 1
                placeholder.isHidden = true
                hintLabel.isHidden = true
            } else if pending {
                preview.image = icon
                preview.alphaValue = 0.4
                placeholder.isHidden = true
                hintLabel.stringValue = L10n.t("Loading…")
                hintLabel.isHidden = false
            } else if window.minimized || window.hidden || window.onOtherSpace {
                preview.image = icon
                preview.alphaValue = 1
                placeholder.isHidden = true
                hintLabel.isHidden = true
            } else {
                preview.image = icon
                preview.alphaValue = 1
                placeholder.isHidden = true
                hintLabel.isHidden = true
            }
        case .icons:
            preview.image = icon
            preview.alphaValue = 1
            placeholder.isHidden = true
            hintLabel.isHidden = true
        case .list:
            break
        }

        self.selected = selected
        var spoken = titleLabel.stringValue
        if let badge = window.badgeText { spoken += ", \(badge)" }
        spoken += ", \(window.appName)"
        setAccessibilityLabel(spoken)
        setAccessibilitySelected(selected)
        applyChrome()
    }

    private func applyChrome() {
        if selected {
            layer?.borderColor = NSColor.controlAccentColor.cgColor
            layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.2).cgColor
        } else if hovered {
            layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.34).cgColor
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.08).cgColor
        } else {
            layer?.borderColor = NSColor.clear.cgColor
            layer?.backgroundColor = NSColor.clear.cgColor
        }
    }

    @objc private func menuClose() { onClose?() }
    @objc private func menuMinimize() { onMinimize?() }
    @objc private func menuZoom() { onZoom?() }
    @objc private func menuHideFromSwitcher() { onHideFromSwitcher?() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        applyChrome()
        onHover?()
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        applyChrome()
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount >= 1 { onClick?() }
    }
    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 { onMiddleClick?() }
    }
}
