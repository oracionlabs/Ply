import AppKit
import CoreGraphics
import Darwin
import ScreenCaptureKit

final class ThumbnailStore {
    private var cache: [CGWindowID: NSImage] = [:]
    /// Capture finished with no usable frame — show app icon, never leave “Loading…”.
    private var failed: Set<CGWindowID> = []
    private var inflight: Set<CGWindowID> = []
    private var queue: [(CGWindowID, CGSize, pid_t)] = []
    private var activeCaptures = 0
    private let maxConcurrent = 3
    private var shareableContent: SCShareableContent?
    private var contentFetchedAt: Date?
    private var didWarnScreenCapture = false
    private(set) var lastCaptureWorked = false
    private(set) var needsScreenRecordingFix = false
    private var generation = 0
    private var capturedAt: [CGWindowID: Date] = [:]
    private let staleAfter: TimeInterval = 2.0
    var quality: ThumbnailQuality = .medium

    func icon(for window: WindowModel) -> NSImage {
        icon(pid: window.pid, bundleID: window.bundleID)
    }

    func thumbnail(for window: WindowModel) -> NSImage? {
        cache[window.windowID]
    }

    /// True only while a capture is queued or running — otherwise tiles should show icon, not Loading.
    func isPending(windowID: CGWindowID) -> Bool {
        if cache[windowID] != nil || failed.contains(windowID) { return false }
        return inflight.contains(windowID) || queue.contains(where: { $0.0 == windowID })
    }

    var hasAnyThumbnail: Bool { !cache.isEmpty }

    func prefetch(windows: [WindowModel], prioritize: CGWindowID?) {
        var ordered = windows.filter { $0.windowID != 0 && $0.windowID < 0x8000_0000 }
        if let prioritize, let idx = ordered.firstIndex(where: { $0.windowID == prioritize }) {
            let first = ordered.remove(at: idx)
            ordered.insert(first, at: 0)
        }

        let now = Date()
        for window in ordered.prefix(24) {
            let age = capturedAt[window.windowID].map { now.timeIntervalSince($0) }
            let limit = window.windowID == prioritize ? 1.0 : staleAfter
            let stale = age.map { $0 > limit } ?? true
            enqueue(
                windowID: window.windowID,
                pointSize: window.frame.size,
                pid: window.pid,
                force: stale
            )
        }
        pump()
    }

    func cancelAll() {
        generation &+= 1
        queue.removeAll()
        inflight.removeAll()
        activeCaptures = 0
        shareableContent = nil
        contentFetchedAt = nil
        // Keep cache + failed so the next ⌘Tab opens with previews already filled.
    }

    private func enqueue(windowID: CGWindowID, pointSize: CGSize, pid: pid_t, force: Bool) {
        if !force, cache[windowID] != nil { return }
        if failed.contains(windowID), !force { return }
        if inflight.contains(windowID) { return }
        if queue.contains(where: { $0.0 == windowID }) { return }
        if force { failed.remove(windowID) }
        queue.append((windowID, pointSize, pid))
    }

    private func pump() {
        while activeCaptures < maxConcurrent, !queue.isEmpty {
            let (windowID, pointSize, pid) = queue.removeFirst()
            inflight.insert(windowID)
            activeCaptures += 1
            let gen = generation

            Task.detached(priority: .userInitiated) { [weak self] in
                guard let self else { return }
                let image = await self.captureStill(windowID: windowID, pointSize: pointSize, pid: pid)
                await MainActor.run {
                    guard gen == self.generation else { return }
                    self.inflight.remove(windowID)
                    self.activeCaptures = max(0, self.activeCaptures - 1)
                    if let image {
                        self.cache[windowID] = image
                        self.capturedAt[windowID] = Date()
                        self.failed.remove(windowID)
                        self.lastCaptureWorked = true
                        self.needsScreenRecordingFix = false
                    } else {
                        self.failed.insert(windowID)
                        self.noteCaptureDeniedQuietly()
                    }
                    NotificationCenter.default.post(
                        name: .plyThumbnailReady,
                        object: nil,
                        userInfo: ["id": windowID]
                    )
                    self.pump()
                }
            }
        }
    }

    /// Never show a modal or open Settings mid-session — that freezes ⌘Tab's event tap.
    private func noteCaptureDeniedQuietly() {
        guard !didWarnScreenCapture else { return }
        guard !lastCaptureWorked else { return }
        didWarnScreenCapture = true
        needsScreenRecordingFix = true
        PlyLog.write("window previews denied — fix Screen Recording in Ply Settings (no modal)")
    }

    private func captureStill(windowID: CGWindowID, pointSize: CGSize, pid _: pid_t) async -> NSImage? {
        do {
            let captured = try await withTimeout(seconds: 1.25) {
                try await self.captureOnce(windowID: windowID, pointSize: pointSize, forceRefresh: false)
            }
            if captured != nil { return captured }

            // Window missing from cached SCK list — refresh once.
            return try await withTimeout(seconds: 1.25) {
                try await self.captureOnce(windowID: windowID, pointSize: pointSize, forceRefresh: true)
            }
        } catch {
            PlyLog.write("SCK skip \(windowID): \(error.localizedDescription)")
            return nil
        }
    }

    private func captureOnce(windowID: CGWindowID, pointSize: CGSize, forceRefresh: Bool) async throws -> NSImage? {
        let content = try await freshShareableContent(force: forceRefresh)
        guard let scWindow = content.windows.first(where: { $0.windowID == windowID }) else {
            return Self.legacyCapture(windowID: windowID, pointSize: pointSize)
        }

        let filter = SCContentFilter(desktopIndependentWindow: scWindow)
        let config = SCStreamConfiguration()

        let src = scWindow.frame.size
        let srcW = max(src.width > 1 ? src.width : pointSize.width, 1)
        let srcH = max(src.height > 1 ? src.height : pointSize.height, 1)
        let scale = Self.backingScale(for: scWindow.frame)

        let srcPxW = srcW * scale
        let srcPxH = srcH * scale
        let maxPx = quality.maxPixels
        let fit = min(1, maxPx / max(srcPxW, srcPxH))
        let outW = max(2, Int((srcPxW * fit).rounded()))
        let outH = max(2, Int((srcPxH * fit).rounded()))

        config.width = outW
        config.height = outH
        config.showsCursor = false
        config.captureResolution = .best
        if #available(macOS 14.0, *) {
            config.scalesToFit = true
            config.shouldBeOpaque = true
        }

        let cgImage: CGImage
        do {
            cgImage = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: config
            )
        } catch {
            if let fallback = Self.legacyCapture(windowID: windowID, pointSize: pointSize) {
                return fallback
            }
            throw error
        }

        let cropped = Self.maybeCropPadding(cgImage) ?? cgImage
        let displaySize = NSSize(
            width: CGFloat(cropped.width) / scale,
            height: CGFloat(cropped.height) / scale
        )
        return NSImage(cgImage: cropped, size: displaySize)
    }

    /// Off-Space and some minimized windows miss SCK; CG still often has a last frame.
    private static func legacyCapture(windowID: CGWindowID, pointSize: CGSize) -> NSImage? {
        guard let create = legacyCreateImage else { return nil }
        let options = CGWindowImageOption.boundsIgnoreFraming.rawValue | CGWindowImageOption.bestResolution.rawValue
        guard let unmanaged = create(
            CGRect.null,
            CGWindowListOption.optionIncludingWindow.rawValue,
            windowID,
            options
        ) else { return nil }
        let image = unmanaged.takeRetainedValue()
        guard image.width > 8, image.height > 8 else { return nil }
        let scale = backingScale(for: CGRect(origin: .zero, size: pointSize))
        let displaySize = NSSize(
            width: CGFloat(image.width) / scale,
            height: CGFloat(image.height) / scale
        )
        return NSImage(cgImage: image, size: displaySize)
    }

    private static let legacyCreateImage: (@convention(c) (CGRect, UInt32, CGWindowID, UInt32) -> Unmanaged<CGImage>?)? = {
        guard let handle = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY),
              let symbol = dlsym(handle, "CGWindowListCreateImage")
        else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) (CGRect, UInt32, CGWindowID, UInt32) -> Unmanaged<CGImage>?).self)
    }()

    private func withTimeout<T: Sendable>(
        seconds: Double,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw CancellationError()
            }
            let value = try await group.next()!
            group.cancelAll()
            return value
        }
    }

    private func icon(pid: pid_t, bundleID: String?) -> NSImage {
        if let bundleID,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        if let app = NSRunningApplication(processIdentifier: pid), let icon = app.icon {
            return icon
        }
        return NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage()
    }

    private static func backingScale(for frame: CGRect) -> CGFloat {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let screen = NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) } ?? NSScreen.main
        return max(screen?.backingScaleFactor ?? 2, 1)
    }

    /// Cheap corner check — only run a full tight crop when they look empty.
    private static func maybeCropPadding(_ image: CGImage) -> CGImage? {
        let w = image.width
        let h = image.height
        guard w > 32, h > 32 else { return nil }

        guard let data = image.dataProvider?.data,
              let ptr = CFDataGetBytePtr(data) else { return nil }
        let bpp = max(image.bitsPerPixel / 8, 4)
        let row = image.bytesPerRow

        func sample(_ x: Int, _ y: Int) -> Bool {
            let i = y * row + x * bpp
            guard i + 2 < CFDataGetLength(data) else { return false }
            let r = Int(ptr[i]), g = Int(ptr[i + 1]), b = Int(ptr[i + 2])
            let a = bpp > 3 ? Int(ptr[i + 3]) : 255
            if a < 8 { return true }
            if r > 245 && g > 245 && b > 245 { return true }
            return false
        }

        let cornersEmpty =
            sample(2, 2) && sample(w - 3, 2) && sample(2, h - 3) && sample(w - 3, h - 3)
        guard cornersEmpty else { return nil }

        return tightCrop(image)
    }

    private static func tightCrop(_ image: CGImage) -> CGImage? {
        let width = image.width
        let height = image.height
        guard width > 8, height > 8 else { return nil }

        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = ctx.data else { return nil }
        let ptr = data.bindMemory(to: UInt8.self, capacity: width * height * 4)

        func isEmpty(_ x: Int, _ y: Int) -> Bool {
            let i = (y * width + x) * 4
            let r = Int(ptr[i]), g = Int(ptr[i + 1]), b = Int(ptr[i + 2]), a = Int(ptr[i + 3])
            if a < 8 { return true }
            if r > 245 && g > 245 && b > 245 { return true }
            return false
        }

        var minX = 0, minY = 0, maxX = width - 1, maxY = height - 1
        let step = max(1, min(width, height) / 80)

        scanLeft: for x in stride(from: 0, to: width, by: step) {
            for y in stride(from: 0, to: height, by: step) where !isEmpty(x, y) {
                minX = max(0, x - step)
                break scanLeft
            }
        }
        scanRight: for x in stride(from: width - 1, through: 0, by: -step) {
            for y in stride(from: 0, to: height, by: step) where !isEmpty(x, y) {
                maxX = min(width - 1, x + step)
                break scanRight
            }
        }
        scanTop: for y in stride(from: 0, to: height, by: step) {
            for x in stride(from: 0, to: width, by: step) where !isEmpty(x, y) {
                minY = max(0, y - step)
                break scanTop
            }
        }
        scanBottom: for y in stride(from: height - 1, through: 0, by: -step) {
            for x in stride(from: 0, to: width, by: step) where !isEmpty(x, y) {
                maxY = min(height - 1, y + step)
                break scanBottom
            }
        }

        let cropW = maxX - minX + 1
        let cropH = maxY - minY + 1
        let padRatio = 1 - (CGFloat(cropW * cropH) / CGFloat(width * height))
        guard padRatio > 0.12, cropW > 8, cropH > 8 else { return nil }
        return image.cropping(to: CGRect(x: minX, y: minY, width: cropW, height: cropH))
    }

    private func freshShareableContent(force: Bool) async throws -> SCShareableContent {
        let now = Date()
        if !force,
           let shareableContent,
           let contentFetchedAt,
           now.timeIntervalSince(contentFetchedAt) < 1.2 {
            return shareableContent
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        shareableContent = content
        contentFetchedAt = now
        return content
    }
}

extension Notification.Name {
    static let plyThumbnailReady = Notification.Name("plyThumbnailReady")
}
