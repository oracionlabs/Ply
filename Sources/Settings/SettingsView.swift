import SwiftUI

private enum SettingsPane: String, CaseIterable, Identifiable {
    case general
    case appearance
    case behavior
    case blacklist
    case permissions
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return L10n.t("General")
        case .appearance: return L10n.t("Appearance")
        case .behavior: return L10n.t("Behavior")
        case .blacklist: return L10n.t("Blacklist")
        case .permissions: return L10n.t("Permissions")
        case .about: return L10n.t("About")
        }
    }

    var symbol: String {
        switch self {
        case .general: return "keyboard"
        case .appearance: return "rectangle.on.rectangle"
        case .behavior: return "hand.point.up.left"
        case .blacklist: return "eye.slash"
        case .permissions: return "lock.shield"
        case .about: return "info.circle"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var store: SettingsStore
    var carbonReady: () -> Bool
    var cmdTabReady: () -> Bool
    var onRequestAX: () -> Void
    var onRequestListen: () -> Void
    var onRequestSC: () -> Void
    var onOpenAXSettings: () -> Void
    var onOpenListenSettings: () -> Void
    var onOpenSCSettings: () -> Void
    var onFixCmdTab: () -> Void
    var onTest: () -> Void
    var onRestartHotkeys: () -> Void
    var onShortcutRecording: (Bool) -> Void

    @State private var pane: SettingsPane = .general
    @State private var blacklistDraft = ""
    @State private var exceptionDraft = ""
    @State private var ungroupDraft = ""
    @State private var runningApps: [(name: String, bundleID: String)] = []
    @State private var axOn = false
    @State private var listenOn = false
    @State private var scOn = false
    @State private var cmdTab = false
    @State private var optionTab = false
    @State private var loginOn = false
    @State private var recordingCount = 0

    var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: $pane) { item in
                Label(item.title, systemImage: item.symbol)
                    .tag(item)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 220)
            .listStyle(.sidebar)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    detailContent
                }
                .padding(24)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .navigationTitle(pane.title)
        .frame(minWidth: 720, minHeight: 520)
        .onAppear(perform: refresh)
        .onReceive(Timer.publish(every: 2.0, on: .main, in: .common).autoconnect()) { _ in
            refresh()
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                Image(nsImage: Brand.markImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(Brand.name)
                        .font(.title2.weight(.semibold))
                    Text(Brand.tagline)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color(nsColor: Brand.primary))
                    Text(statusSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button(L10n.t("Test Switcher")) { onTest() }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(nsColor: Brand.primary))
                    .controlSize(.large)
            }

            Text(Brand.productLine)
                .font(.caption.weight(.semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                statusChip(
                    title: "⌘Tab",
                    ok: cmdTab,
                    detail: cmdTab ? "Ready" : "Needs Input Monitoring"
                )
                statusChip(
                    title: "⌥Tab",
                    ok: optionTab,
                    detail: optionTab ? "Ready" : "Off"
                )
                statusChip(
                    title: "Previews",
                    ok: scOn,
                    detail: scOn ? "Screen Recording on" : "Screen Recording off"
                )
                statusChip(
                    title: "Focus",
                    ok: axOn,
                    detail: axOn ? "Accessibility on" : "Accessibility off"
                )
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private var statusSummary: String {
        if cmdTab && axOn && scOn {
            return L10n.t("All systems ready")
        }
        if !cmdTab {
            return L10n.t("⌘Tab takeover needs Input Monitoring")
        }
        if !axOn {
            return L10n.t("Window focus needs Accessibility")
        }
        if !scOn {
            return L10n.t("Thumbnails need Screen Recording")
        }
        return L10n.t("Check permissions")
    }

    private func statusChip(title: String, ok: Bool, detail: String) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(ok ? Color.green : Color.orange)
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 0) {
                Text(L10n.t(title))
                    .font(.caption.weight(.semibold))
                Text(L10n.t(detail))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }

    // MARK: - Panes

    @ViewBuilder
    private var detailContent: some View {
        switch pane {
        case .general:
            generalPane
        case .appearance:
            appearancePane
        case .behavior:
            behaviorPane
        case .blacklist:
            blacklistPane
        case .permissions:
            permissionsPane
        case .about:
            aboutPane
        }
    }

    private var generalPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            settingsCard(title: "Startup", subtitle: nil) {
                Toggle(isOn: loginBinding) {
                    settingLabel("Launch at login", "Open Ply in the menu bar after you sign in")
                }
            }

            settingsCard(title: "Shortcuts", subtitle: "Hold the modifier, tap the key to cycle, release to focus. Click a chord to record a new one.") {
                Toggle(isOn: $store.enableCmdTab) {
                    settingLabel(L10n.t("%@ takeover", store.takeoverChord.display), "Replaces the system app switcher when this chord uses ⌘Tab; otherwise Ply listens for this chord")
                }
                .onChange(of: store.enableCmdTab) { _, _ in onRestartHotkeys() }

                Divider().opacity(0.4)

                ShortcutRecorder(
                    title: "Switcher",
                    detail: "Needs Input Monitoring when it includes ⌘",
                    chord: $store.takeoverChord,
                    onRecording: setRecording
                )
                .onChange(of: store.takeoverChord) { _, _ in onRestartHotkeys() }

                Divider().opacity(0.4)

                Toggle(isOn: $store.enableOptionTab) {
                    settingLabel(L10n.t("%@ fallback", store.fallbackChord.display), "Works even when Input Monitoring is off")
                }
                .onChange(of: store.enableOptionTab) { _, _ in onRestartHotkeys() }

                Divider().opacity(0.4)

                ShortcutRecorder(
                    title: "Fallback",
                    detail: "Carbon hotkey — no Input Monitoring required",
                    chord: $store.fallbackChord,
                    onRecording: setRecording
                )
                .onChange(of: store.fallbackChord) { _, _ in onRestartHotkeys() }

                Divider().opacity(0.4)

                KeyRecorder(
                    title: "Next window in app",
                    detail: "Same modifiers as the active switcher chord",
                    keyCode: $store.withinAppKey,
                    onRecording: setRecording
                )
                .onChange(of: store.withinAppKey) { _, _ in onRestartHotkeys() }

                Divider().opacity(0.4)

                HStack {
                    Button(L10n.t("Reset shortcuts")) {
                        store.resetShortcuts()
                        onRestartHotkeys()
                    }
                    Spacer()
                }

                Divider().opacity(0.4)

                LabeledContent(L10n.t("Default filter")) {
                    Picker(L10n.t(""), selection: $store.defaultFilter) {
                        ForEach(DefaultFilter.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(maxWidth: 200)
                }

                if !cmdTab {
                    Divider().opacity(0.4)
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(L10n.t("%@ isn’t installed yet.", store.takeoverChord.display))
                            .font(.subheadline)
                        Spacer()
                        Button(L10n.t("Fix ⌘Tab…")) { onFixCmdTab() }
                    }
                }
            }

            settingsCard(title: "Tips", subtitle: nil) {
                tipRow("\(store.takeoverChord.display) / ⇧", "Cycle apps (or windows if ungrouped)")
                tipRow("\(store.takeoverChord.display.dropLast(HotkeyChord.keyName(store.takeoverChord.keyCode).count))\(store.withinAppDisplay)", "Next window inside the selected app")
                tipRow("Type while open", "Filter by app, profile, or title. A CJK keyboard types into search until composition starts")
                tipRow("W / Q / M / H", "Close, quit, minimize, hide — Shift types the letter")
                tipRow("F / X", "Toggle fullscreen, hide this window from Ply")
                tipRow("1 – 9", "Jump to that tile while search is empty")
                tipRow("← → ↑ ↓", "Move selection, including past the ninth tile")
                tipRow("[ / ]", "Toggle current Space and current display while switching")
                tipRow("⌘V", "Paste into search")
                tipRow("Esc", store.clickOutsideCancels ? "Cancel without switching. A click outside the panel also cancels" : "Cancel without switching")
                tipRow("Space hop", store.livePreviewSwitchesSpace ? "Tab preview can switch to the target Space" : "Tab preview stays on this Space until you commit")
                tipRow("Release modifiers", "Focus the highlighted window")
            }
        }
    }

    private var appearancePane: some View {
        VStack(alignment: .leading, spacing: 16) {
            settingsCard(title: "Switcher style", subtitle: "How tiles look when you hold ⌘Tab.") {
                Picker(L10n.t("Style"), selection: $store.style) {
                    ForEach(SwitcherStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.menu)

                Divider().opacity(0.4)

                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.t("Tile size"))
                        .font(.subheadline.weight(.medium))
                    Picker(L10n.t("Tile size"), selection: $store.tileSize) {
                        ForEach(TileSizePreset.allCases) { size in
                            Text(size.title).tag(size)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Text(L10n.t("Remembered per display layout."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Divider().opacity(0.4)

                Toggle(isOn: $store.showTitles) {
                    settingLabel("Show titles", "Window name under each tile")
                }
                Divider().opacity(0.4)
                Toggle(isOn: $store.showAppBadge) {
                    settingLabel("Show app badge", "Small icon overlay on thumbnails")
                }
                Divider().opacity(0.4)
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.t("Thumbnail quality"))
                        .font(.subheadline.weight(.medium))
                    Picker(L10n.t("Thumbnail quality"), selection: $store.thumbnailQuality) {
                        ForEach(ThumbnailQuality.allCases) { quality in
                            Text(quality.title).tag(quality)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Text(L10n.t("Fast is lighter while cycling. Sharp uses a larger capture."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var behaviorPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            settingsCard(title: "Pointer", subtitle: "What happens when you move the mouse over tiles.") {
                Toggle(isOn: $store.hoverSelects) {
                    settingLabel("Hover selects window", "Move highlight without clicking")
                }
                Divider().opacity(0.4)
                Toggle(isOn: $store.hoverRaises) {
                    settingLabel("Raise window on hover", "Bring the hovered app forward while switching")
                }
                .disabled(!store.hoverSelects)
                Text(L10n.t("Leave raise-on-hover off if you only want the highlight to move."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !store.hoverSelects {
                    Text(L10n.t("Hover select is off. Tiles highlight when you Tab or click."))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            settingsCard(title: "Keyboard preview", subtitle: nil) {
                Toggle(isOn: $store.livePreview) {
                    settingLabel("Raise window while Tab-cycling", "Preview the target as you press Tab")
                }
                Divider().opacity(0.4)
                Toggle(isOn: $store.livePreviewSwitchesSpace) {
                    settingLabel("Switch Space while previewing", "Hop to the target Space as you Tab. Turn off to hop only when you commit")
                }
                .disabled(!store.livePreview)
                Divider().opacity(0.4)
                Toggle(isOn: $store.holdDelay) {
                    settingLabel("Hold delay", "Wait a beat before showing the switcher, so a quick tap stays quiet")
                }
                if store.holdDelay {
                    HStack {
                        Text(L10n.t("Delay"))
                        Slider(
                            value: Binding(
                                get: { Double(store.holdDelayMs) },
                                set: { store.holdDelayMs = Int($0.rounded()) }
                            ),
                            in: 40...400,
                            step: 20
                        )
                        Text(L10n.t("%d ms", store.holdDelayMs))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 56, alignment: .trailing)
                    }
                }
            }

            settingsCard(title: "Which windows", subtitle: "Control what appears in the switcher.") {
                Toggle(isOn: $store.groupByApp) {
                    settingLabel("Group windows by app", "One icon per app; Chrome and Edge profiles stay separate chips. ⌘` cycles that group’s windows")
                }
                Divider().opacity(0.4)
                Toggle(isOn: $store.includeMinimized) {
                    settingLabel("Include minimized", "Show dock-minimized windows")
                }
                Divider().opacity(0.4)
                Toggle(isOn: $store.includeHidden) {
                    settingLabel("Include hidden apps", "Apps hidden with ⌘H")
                }
                Divider().opacity(0.4)
                Toggle(isOn: $store.includeOtherSpaces) {
                    settingLabel("Include other Spaces", "Lists windows on other Spaces and fullscreen Spaces, then switches there on commit")
                }
                Divider().opacity(0.4)
                Toggle(isOn: $store.currentDisplayOnly) {
                    settingLabel("Current display only", "Ignore windows on other monitors")
                }
                Divider().opacity(0.4)
                Toggle(isOn: $store.currentSpaceOnly) {
                    settingLabel("Current Space only", "Start with this Space. Press [ while switching to show other Spaces")
                }
                Divider().opacity(0.4)
                Toggle(isOn: $store.keepLastSearch) {
                    settingLabel("Keep last search", "A quick second ⌘Tab restores the previous filter for a few seconds")
                }
            }

            settingsCard(title: "Extras", subtitle: nil) {
                Toggle(isOn: $store.scrollToCycle) {
                    settingLabel("Scroll wheel cycles", "Scroll over the switcher to move selection")
                }
                Divider().opacity(0.4)
                Toggle(isOn: $store.midClickClose) {
                    settingLabel("Middle-click closes", "Close a window from its tile")
                }
                Divider().opacity(0.4)
                Toggle(isOn: $store.clickOutsideCancels) {
                    settingLabel("Click outside cancels", "A click off the switcher ends the session without switching")
                }
            }

            settingsCard(
                title: "Keep ungrouped",
                subtitle: "These apps stay one tile per window even when Group windows by app is on."
            ) {
                if store.ungroupApps.isEmpty {
                    Text(L10n.t("No ungrouped apps."))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(store.ungroupApps.enumerated()), id: \.element) { index, entry in
                            HStack {
                                Image(systemName: "rectangle.split.3x1")
                                    .foregroundStyle(.secondary)
                                Text(entry)
                                    .font(.body.monospaced())
                                Spacer()
                                Button {
                                    store.removeUngroupApp(entry)
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundStyle(.red.opacity(0.85))
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 8)
                            if index < store.ungroupApps.count - 1 {
                                Divider().opacity(0.35)
                            }
                        }
                    }
                }
                Divider().opacity(0.4)
                HStack(spacing: 10) {
                    TextField("com.apple.Safari", text: $ungroupDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            store.addUngroupApp(ungroupDraft)
                            ungroupDraft = ""
                        }
                    Button(L10n.t("Add")) {
                        store.addUngroupApp(ungroupDraft)
                        ungroupDraft = ""
                    }
                    .disabled(ungroupDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            settingsCard(
                title: "⌘Tab exceptions",
                subtitle: "When one of these apps is frontmost, Ply leaves the macOS switcher alone. ⌥Tab still opens Ply."
            ) {
                if store.cmdTabExceptions.isEmpty {
                    Text(L10n.t("No exceptions."))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(store.cmdTabExceptions.enumerated()), id: \.element) { index, entry in
                            HStack {
                                Image(systemName: "app.dashed")
                                    .foregroundStyle(.secondary)
                                Text(entry)
                                    .font(.body.monospaced())
                                Spacer()
                                Button {
                                    store.removeCmdTabException(entry)
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundStyle(.red.opacity(0.85))
                                }
                                .buttonStyle(.plain)
                                .help(L10n.t("Remove"))
                            }
                            .padding(.vertical, 8)
                            if index < store.cmdTabExceptions.count - 1 {
                                Divider().opacity(0.35)
                            }
                        }
                    }
                }

                Divider().opacity(0.4)

                HStack(spacing: 10) {
                    TextField("com.example.app or prefix", text: $exceptionDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addException)
                    Button(L10n.t("Add")) { addException() }
                        .disabled(exceptionDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private var blacklistPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            settingsCard(
                title: "Hidden apps",
                subtitle: "Bundle IDs or prefixes to keep out of the switcher. Horizon and SSHwing ship as defaults."
            ) {
                if store.blacklist.isEmpty {
                    Text(L10n.t("No blacklisted apps."))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(store.blacklist.enumerated()), id: \.element) { index, entry in
                            HStack {
                                Image(systemName: "app.dashed")
                                    .foregroundStyle(.secondary)
                                Text(entry)
                                    .font(.body.monospaced())
                                Spacer()
                                Button {
                                    store.removeBlacklist(entry)
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundStyle(.red.opacity(0.85))
                                }
                                .buttonStyle(.plain)
                                .help(L10n.t("Remove"))
                            }
                            .padding(.vertical, 8)
                            if index < store.blacklist.count - 1 {
                                Divider().opacity(0.35)
                            }
                        }
                    }
                }

                Divider().opacity(0.4)

                HStack(spacing: 10) {
                    TextField("com.example.app or prefix", text: $blacklistDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addBlacklist)
                    Button(L10n.t("Add")) { addBlacklist() }
                        .disabled(blacklistDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Divider().opacity(0.4)

                Text(L10n.t("Add a running app"))
                    .font(.subheadline.weight(.medium))
                if runningApps.isEmpty {
                    Text(L10n.t("No regular apps are running."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(runningApps, id: \.bundleID) { app in
                        HStack {
                            Text(app.name)
                            Spacer()
                            Text(app.bundleID)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                            Button(L10n.t("Hide")) { store.addBlacklist(app.bundleID) }
                                .disabled(store.isBlacklisted(bundleID: app.bundleID))
                        }
                    }
                }

                Button(L10n.t("Restore default noisy apps")) {
                    store.restoreDefaultBlacklist()
                }
            }

            settingsCard(
                title: "Hidden windows",
                subtitle: "Windows you hid from the switcher with X or Hide from Ply. Other windows of the same app still appear."
            ) {
                if store.hiddenWindows.isEmpty {
                    Text(L10n.t("No hidden windows."))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(store.listedHiddenWindows.enumerated()), id: \.element) { index, entry in
                            HStack {
                                Image(systemName: "macwindow")
                                    .foregroundStyle(.secondary)
                                Text(store.hiddenWindowLabel(entry))
                                    .font(.body)
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    store.unhideWindow(entry)
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundStyle(.red.opacity(0.85))
                                }
                                .buttonStyle(.plain)
                                .help(L10n.t("Show again"))
                            }
                            .padding(.vertical, 8)
                            if index < store.listedHiddenWindows.count - 1 {
                                Divider().opacity(0.35)
                            }
                        }
                    }
                }
            }
        }
    }

    private var permissionsPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            settingsCard(title: "Required access", subtitle: "macOS only grants these to /Applications/Ply.app. After toggling, use Relaunch from the menu bar.") {
                permissionCard(
                    title: "Input Monitoring",
                    detail: "Lets Ply intercept ⌘Tab",
                    ok: listenOn,
                    enable: {
                        onRequestListen()
                        refresh()
                    },
                    open: onOpenListenSettings
                )
                Divider().opacity(0.35)
                permissionCard(
                    title: "Accessibility",
                    detail: "Focus, close, minimize, and zoom the chosen window",
                    ok: axOn,
                    enable: {
                        onRequestAX()
                        refresh()
                    },
                    open: onOpenAXSettings
                )
                Divider().opacity(0.35)
                permissionCard(
                    title: "Screen Recording",
                    detail: "Thumbnail previews of each window",
                    ok: scOn,
                    enable: {
                        onRequestSC()
                        refresh()
                    },
                    open: onOpenSCSettings
                )
            }

            if !cmdTab {
                settingsCard(title: "⌘Tab", subtitle: nil) {
                    HStack {
                        Text(L10n.t("Event tap isn’t live yet."))
                        Spacer()
                        Button(L10n.t("Fix ⌘Tab…")) { onFixCmdTab() }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
    }

    private var aboutPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            settingsCard(title: Brand.name, subtitle: Brand.productLine) {
                LabeledContent(L10n.t("Version")) {
                    Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")
                        .foregroundStyle(.secondary)
                }
                Divider().opacity(0.35)
                LabeledContent(L10n.t("Build")) {
                    Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—")
                        .foregroundStyle(.secondary)
                }
                Divider().opacity(0.35)
                LabeledContent(L10n.t("Privacy")) {
                    Text(L10n.t("No telemetry"))
                        .foregroundStyle(.secondary)
                }
                Divider().opacity(0.35)
                LabeledContent(L10n.t("Updates")) {
                    Text(L10n.t("Homebrew cask or zip from the product page"))
                        .foregroundStyle(.secondary)
                }
            }

            settingsCard(title: "Reset", subtitle: "Restore switcher appearance, shortcuts, filters, and blacklist defaults. Onboarding and hidden-window records stay.") {
                HStack {
                    Button(L10n.t("Reset switcher settings")) {
                        store.resetSwitcherPrefs()
                        onRestartHotkeys()
                    }
                    Spacer()
                }
            }

            settingsCard(title: Brand.company, subtitle: nil) {
                Text(L10n.t("%@ is a clean-room %@ window switcher. Free forever — inspired by AltTab’s UX, not a fork.", Brand.name, Brand.company))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Link("oracionlabs.com/ply", destination: Brand.siteURL)
                    .font(.subheadline.weight(.semibold))
            }
        }
    }

    // MARK: - Building blocks

    private func settingsCard<Content: View>(
        title: String,
        subtitle: String?,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t(title))
                    .font(.headline)
                if let subtitle {
                    Text(L10n.t(subtitle))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private func settingLabel(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L10n.t(title))
            Text(L10n.t(detail))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func tipRow(_ key: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(L10n.t(key))
                .font(.subheadline.weight(.medium))
                .frame(width: 140, alignment: .leading)
            Text(L10n.t(value))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    private func permissionCard(
        title: String,
        detail: String,
        ok: Bool,
        enable: @escaping () -> Void,
        open: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.title2)
                .foregroundStyle(ok ? Color.green : Color.orange)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t(title))
                    .font(.body.weight(.semibold))
                Text(L10n.t(detail))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if ok {
                Text(L10n.t("On"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
            } else {
                Button(L10n.t("Enable")) { enable() }
                Button(L10n.t("Open Settings")) { open() }
            }
        }
        .padding(.vertical, 4)
    }

    private func addBlacklist() {
        store.addBlacklist(blacklistDraft)
        blacklistDraft = ""
    }

    private func addException() {
        store.addCmdTabException(exceptionDraft)
        exceptionDraft = ""
    }

    private func refresh() {
        axOn = Permissions.accessibilityTrusted
        listenOn = Permissions.listenEventAllowed
        scOn = Permissions.screenCaptureAllowed
        cmdTab = cmdTabReady()
        optionTab = carbonReady()
        loginOn = LaunchAtLogin.isEnabled
        runningApps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in
                guard let bid = app.bundleIdentifier, bid != Bundle.main.bundleIdentifier else { return nil }
                return (app.localizedName ?? bid, bid)
            }
            .sorted { $0.0.localizedCaseInsensitiveCompare($1.0) == .orderedAscending }
    }

    private var loginBinding: Binding<Bool> {
        Binding(
            get: { loginOn },
            set: { wanted in
                if wanted != LaunchAtLogin.isEnabled {
                    LaunchAtLogin.toggle()
                }
                loginOn = LaunchAtLogin.isEnabled
            }
        )
    }

    private func setRecording(_ recording: Bool) {
        if recording {
            recordingCount += 1
        } else {
            recordingCount = max(0, recordingCount - 1)
        }
        onShortcutRecording(recordingCount > 0)
    }
}
