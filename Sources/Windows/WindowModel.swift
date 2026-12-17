import AppKit
import CoreGraphics

struct WindowModel: Identifiable, Hashable {
    let windowID: CGWindowID
    let pid: pid_t
    let bundleID: String?
    let appName: String
    let title: String
    let frame: CGRect
    let minimized: Bool
    let hidden: Bool
    let onOtherSpace: Bool
    let fullscreen: Bool
    let profileName: String?
    let screenName: String?
    let axElement: AXUIElement?

    var hideSize: String {
        "\(Int(frame.width.rounded()))x\(Int(frame.height.rounded()))"
    }

    var hideKey: String {
        "\(bundleID ?? "pid:\(pid)")|\(profileName ?? "")|\(title.lowercased())|\(hideSize)"
    }

    var hideRecord: String {
        "id:\(windowID)|\(appName)|\(title)|\(hideSize)"
    }

    func withTitle(_ title: String) -> WindowModel {
        WindowModel(
            windowID: windowID,
            pid: pid,
            bundleID: bundleID,
            appName: appName,
            title: title,
            frame: frame,
            minimized: minimized,
            hidden: hidden,
            onOtherSpace: onOtherSpace,
            fullscreen: fullscreen,
            profileName: profileName,
            screenName: screenName,
            axElement: axElement
        )
    }

    var id: CGWindowID { windowID }

    var badgeText: String? {
        var parts: [String] = []
        if minimized { parts.append(L10n.t("Minimized")) }
        if hidden { parts.append(L10n.t("Hidden")) }
        if fullscreen { parts.append(L10n.t("Fullscreen")) }
        if onOtherSpace { parts.append(L10n.t("Space")) }
        if let screenName, NSScreen.screens.count > 1 { parts.append(screenName) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(windowID)
        hasher.combine(pid)
    }

    static func == (lhs: WindowModel, rhs: WindowModel) -> Bool {
        lhs.windowID == rhs.windowID && lhs.pid == rhs.pid
    }
}

enum SwitcherStyle: String, CaseIterable, Identifiable {
    case native
    case thumbnails
    case icons
    case list

    var id: String { rawValue }

    var title: String {
        switch self {
        case .native: return L10n.t("Mac strip + preview")
        case .thumbnails: return L10n.t("Thumbnails")
        case .icons: return L10n.t("Icons")
        case .list: return L10n.t("Title list")
        }
    }
}

enum TileSizePreset: String, CaseIterable, Identifiable {
    case small
    case medium
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: return L10n.t("Small")
        case .medium: return L10n.t("Medium")
        case .large: return L10n.t("Large")
        }
    }

    var idealWidth: CGFloat {
        switch self {
        case .small: return 200
        case .medium: return 280
        case .large: return 360
        }
    }

    var preferredMin: CGFloat {
        switch self {
        case .small: return 140
        case .medium: return 200
        case .large: return 240
        }
    }
}

enum DefaultFilter: String, CaseIterable, Identifiable {
    case allWindows
    case currentDisplay
    case frontApp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .allWindows: return L10n.t("All windows")
        case .currentDisplay: return L10n.t("Current display")
        case .frontApp: return L10n.t("Front app only")
        }
    }
}

enum ThumbnailQuality: String, CaseIterable, Identifiable {
    case low
    case medium
    case high

    var id: String { rawValue }

    var title: String {
        switch self {
        case .low: return L10n.t("Fast")
        case .medium: return L10n.t("Balanced")
        case .high: return L10n.t("Sharp")
        }
    }

    var maxPixels: CGFloat {
        switch self {
        case .low: return 480
        case .medium: return 960
        case .high: return 1440
        }
    }
}
