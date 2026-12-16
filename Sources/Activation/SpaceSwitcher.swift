import AppKit
import CoreGraphics
import Darwin

/// Moves the current Space to the one that owns `windowID` before raise/focus.
enum SpaceSwitcher {
    struct Snapshot {
        var spaces: [(display: String, space: UInt64)]
    }

    static func snapshot() -> Snapshot {
        var spaces: [(String, UInt64)] = []
        for display in managedDisplays() {
            guard let ident = display["Display Identifier"] as? String,
                  let current = display["Current Space"] as? [String: Any],
                  let id = uint64(current["ManagedSpaceID"] ?? current["id64"])
            else { continue }
            spaces.append((ident, id))
        }
        return Snapshot(spaces: spaces)
    }

    static func restore(_ snapshot: Snapshot) {
        for item in snapshot.spaces {
            setCurrentSpace(display: item.display, space: item.space)
        }
    }

    static func isOnCurrentSpace(_ windowID: CGWindowID) -> Bool {
        guard windowID != 0, windowID < 0x8000_0000 else { return true }
        guard let space = spaceID(for: windowID) else { return true }
        return currentSpaceIDs().contains(space)
    }

    static func moveToSpace(of window: WindowModel) {
        guard window.windowID != 0, window.windowID < 0x8000_0000 else { return }
        guard let space = spaceID(for: window.windowID) else {
            PlyLog.write("space lookup missed id=\(window.windowID)")
            return
        }
        if currentSpaceIDs().contains(space) {
            return
        }
        guard let display = displayIdentifier(containing: space) ?? displayIdentifier(for: window.frame) else {
            PlyLog.write("space display missed space=\(space) id=\(window.windowID)")
            return
        }
        setCurrentSpace(display: display, space: space)
        PlyLog.write("space switch display=\(display) space=\(space) id=\(window.windowID)")
    }

    private static func spaceID(for windowID: CGWindowID) -> UInt64? {
        guard let copy = copySpacesForWindows else { return nil }
        let cid = connectionID()
        let ids = [NSNumber(value: windowID)] as CFArray
        guard let raw = copy(cid, 7, ids)?.takeRetainedValue() as? [NSNumber],
              let first = raw.first
        else { return nil }
        return first.uint64Value
    }

    private static func currentSpaceIDs() -> Set<UInt64> {
        var ids = Set<UInt64>()
        for display in managedDisplays() {
            if let current = display["Current Space"] as? [String: Any],
               let id = uint64(current["ManagedSpaceID"] ?? current["id64"]) {
                ids.insert(id)
            }
        }
        return ids
    }

    private static func displayIdentifier(containing space: UInt64) -> String? {
        for display in managedDisplays() {
            let spaces = display["Spaces"] as? [[String: Any]] ?? []
            if spaces.contains(where: { uint64($0["ManagedSpaceID"] ?? $0["id64"]) == space }) {
                return display["Display Identifier"] as? String
            }
        }
        return nil
    }

    private static func displayIdentifier(for frame: CGRect) -> String? {
        guard !frame.isEmpty else { return nil }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let screen = NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) }
        guard let number = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue()
        return uuid.flatMap { CFUUIDCreateString(nil, $0) as String? }
    }

    private static func setCurrentSpace(display: String, space: UInt64) {
        setCurrentSpaceFn?(connectionID(), display as CFString, space)
    }

    private static func managedDisplays() -> [[String: Any]] {
        guard let copy = copyManagedDisplaySpaces else { return [] }
        return (copy(connectionID())?.takeRetainedValue() as? [[String: Any]]) ?? []
    }

    private static func connectionID() -> Int32 {
        mainConnectionID?() ?? 0
    }

    private static func uint64(_ value: Any?) -> UInt64? {
        if let n = value as? NSNumber { return n.uint64Value }
        if let u = value as? UInt64 { return u }
        if let i = value as? Int { return UInt64(i) }
        return nil
    }

    private static let skyLight: UnsafeMutableRawPointer? = {
        dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
            ?? dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY)
    }()

    private static let mainConnectionID: (@convention(c) () -> Int32)? = {
        load("SLSMainConnectionID") ?? load("CGSMainConnectionID")
    }()

    private static let copySpacesForWindows: (@convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?)? = {
        load("SLSCopySpacesForWindows") ?? load("CGSCopySpacesForWindows")
    }()

    private static let copyManagedDisplaySpaces: (@convention(c) (Int32) -> Unmanaged<CFArray>?)? = {
        load("SLSCopyManagedDisplaySpaces") ?? load("CGSCopyManagedDisplaySpaces")
    }()

    private static let setCurrentSpaceFn: (@convention(c) (Int32, CFString, UInt64) -> Void)? = {
        load("SLSManagedDisplaySetCurrentSpace") ?? load("CGSManagedDisplaySetCurrentSpace")
    }()

    private static func load<T>(_ name: String) -> T? {
        guard let skyLight, let symbol = dlsym(skyLight, name) else { return nil }
        return unsafeBitCast(symbol, to: T.self)
    }
}
