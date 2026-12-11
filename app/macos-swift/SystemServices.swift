import AppKit
import AVFoundation
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import ScreenCaptureKit
import ServiceManagement
import UniformTypeIdentifiers
import UserNotifications

private final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}

enum SystemServices {
    static func playSound(named name: String) {
        if let sound = NSSound(named: NSSound.Name(name)) {
            sound.play()
            return
        }
        let path = "/System/Library/Sounds/\(name).aiff"
        if let sound = NSSound(contentsOfFile: path, byReference: true) {
            sound.play()
        }
    }

    static func requestNotificationPermission() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = NotificationDelegate.shared
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func sendNotification(title: String, subtitle: String, body: String) {
        guard Bundle.main.bundleIdentifier != nil else {
            fallbackOsascriptNotification(title: title, subtitle: subtitle, body: body)
            return
        }

        let center = UNUserNotificationCenter.current()
        center.delegate = NotificationDelegate.shared
        center.getNotificationSettings { settings in
            let deliverViaUN: () -> Void = {
                let content = UNMutableNotificationContent()
                content.title = title
                content.subtitle = subtitle
                content.body = body
                let request = UNNotificationRequest(
                    identifier: UUID().uuidString,
                    content: content,
                    trigger: nil
                )
                center.add(request) { err in
                    if err != nil {
                        fallbackOsascriptNotification(title: title, subtitle: subtitle, body: body)
                    }
                }
            }

            switch settings.authorizationStatus {
            case .authorized, .provisional:
                deliverViaUN()
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    if granted {
                        deliverViaUN()
                    } else {
                        fallbackOsascriptNotification(title: title, subtitle: subtitle, body: body)
                    }
                }
            default:
                fallbackOsascriptNotification(title: title, subtitle: subtitle, body: body)
            }
        }
    }

    private static func fallbackOsascriptNotification(title: String, subtitle: String, body: String) {
        let esc: (String) -> String = {
            $0.replacingOccurrences(of: "\\", with: "\\\\")
              .replacingOccurrences(of: "\"", with: "\\\"")
        }
        let script = "display notification \"\(esc(body))\" with title \"\(esc(title))\" subtitle \"\(esc(subtitle))\""
        DispatchQueue.global(qos: .utility).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", script]
            try? p.run()
        }
    }

    static func lockScreen() {
        DispatchQueue.global(qos: .utility).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            p.arguments = ["displaysleepnow"]
            try? p.run()
        }
    }

    static func queryIdleSeconds() -> UInt64 {
        let anyEvent = CGEventType(rawValue: ~0)!
        let secs = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyEvent)
        return secs.isFinite && secs >= 0 ? UInt64(secs) : 0
    }

    static func detectActiveMeeting() -> String? {
        for app in NSWorkspace.shared.runningApplications {
            let bid = app.bundleIdentifier ?? ""
            let name = app.localizedName ?? ""
            if bid == "us.zoom.xos" || name == "zoom.us" || name == "CptHost" {
                return "Zoom"
            }
            if bid == "com.apple.FaceTime" || name == "FaceTime" {
                return "FaceTime"
            }
            if bid.contains("com.microsoft.teams") || name.hasPrefix("Microsoft Teams") {
                return "Microsoft Teams"
            }
            if bid.contains("webex") || name.contains("Webex") {
                return "Webex"
            }
            if bid == "com.obsproject.obs-studio" || name == "OBS" {
                return "OBS"
            }
        }
        return nil
    }

    static func isLaunchAtLoginEnabled() -> Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }

    static func setLaunchAtLogin(_ enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                NSLog("LookCraft LaunchAtLogin error: \(error)")
            }
        }
    }
}

struct BlurredWallpaper {
    let image: NSImage
    let averageLuminance: Double
}

@MainActor
final class WallpaperBackdropService {
    static let shared = WallpaperBackdropService()

    private struct CacheKey: Hashable {
        let screenID: CGDirectDisplayID
        let url: URL?
        let modDate: Date?
        let isDark: Bool
    }

    private struct UnblurredCacheKey: Hashable {
        let screenID: CGDirectDisplayID
        let url: URL?
        let modDate: Date?
        let isDark: Bool
        let maxPixelSize: Int
    }

    private struct ScreenSnapshot: Sendable {
        let screenID: CGDirectDisplayID
        let url: URL?
        let modDate: Date?
        let isDark: Bool
        let fillColorRGBA: (CGFloat, CGFloat, CGFloat, CGFloat)?
    }

    nonisolated private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var cache: [CacheKey: BlurredWallpaper] = [:]
    private var unblurredCache: [UnblurredCacheKey: NSImage] = [:]
    private var observersRegistered = false

    private init() {
        registerObservers()
    }

    func prewarmAllScreens() {
        let snapshots = NSScreen.screens.map { makeSnapshot(for: $0) }
        for snap in snapshots {
            let key = CacheKey(screenID: snap.screenID, url: snap.url, modDate: snap.modDate, isDark: snap.isDark)
            if cache[key] == nil {
                DispatchQueue.global(qos: .utility).async { [weak self] in
                    guard let result = Self.buildBlurredWallpaper(from: snap) else { return }
                    Task { @MainActor [weak self] in
                        self?.cache[key] = result
                    }
                }
            }

            let previewKey = UnblurredCacheKey(
                screenID: snap.screenID,
                url: snap.url,
                modDate: snap.modDate,
                isDark: snap.isDark,
                maxPixelSize: 400
            )
            if unblurredCache[previewKey] == nil {
                DispatchQueue.global(qos: .utility).async { [weak self] in
                    guard let img = Self.buildUnblurredWallpaper(from: snap, maxPixelSize: 400) else { return }
                    Task { @MainActor [weak self] in
                        self?.unblurredCache[previewKey] = img
                    }
                }
            }
        }
    }

    func blurredWallpaper(for screen: NSScreen?) -> BlurredWallpaper? {
        guard let target = screen ?? NSScreen.main ?? NSScreen.screens.first else {
            return nil
        }
        let snap = makeSnapshot(for: target)
        let key = CacheKey(screenID: snap.screenID, url: snap.url, modDate: snap.modDate, isDark: snap.isDark)
        if let existing = cache[key] {
            return existing
        }
        if let built = Self.buildBlurredWallpaper(from: snap) {
            cache[key] = built
            return built
        }
        return nil
    }

    func cachedBlurredWallpaper(for screen: NSScreen?) -> BlurredWallpaper? {
        guard let target = screen ?? NSScreen.main ?? NSScreen.screens.first else { return nil }
        let snap = makeSnapshot(for: target)
        let key = CacheKey(screenID: snap.screenID, url: snap.url, modDate: snap.modDate, isDark: snap.isDark)
        return cache[key]
    }

    func unblurredWallpaper(for screen: NSScreen?, maxPixelSize: Int = 1920) -> NSImage? {
        guard let target = screen ?? NSScreen.main ?? NSScreen.screens.first else {
            return nil
        }
        let snap = makeSnapshot(for: target)
        let key = UnblurredCacheKey(
            screenID: snap.screenID,
            url: snap.url,
            modDate: snap.modDate,
            isDark: snap.isDark,
            maxPixelSize: maxPixelSize
        )
        if let existing = unblurredCache[key] {
            return existing
        }
        if let built = Self.buildUnblurredWallpaper(from: snap, maxPixelSize: maxPixelSize) {
            unblurredCache[key] = built
            return built
        }
        return nil
    }

    func cachedUnblurredWallpaper(for screen: NSScreen?, maxPixelSize: Int = 400) -> NSImage? {
        guard let target = screen ?? NSScreen.main ?? NSScreen.screens.first else { return nil }
        let snap = makeSnapshot(for: target)
        let key = UnblurredCacheKey(
            screenID: snap.screenID,
            url: snap.url,
            modDate: snap.modDate,
            isDark: snap.isDark,
            maxPixelSize: maxPixelSize
        )
        return unblurredCache[key]
    }

    private func registerObservers() {
        guard !observersRegistered else { return }
        observersRegistered = true

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.prewarmAllScreens()
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.prewarmAllScreens()
            }
        }

        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceStyleChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.prewarmAllScreens()
            }
        }
    }

    private func makeSnapshot(for screen: NSScreen) -> ScreenSnapshot {
        let screenID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID)
            ?? CGMainDisplayID()
        let rawURL = NSWorkspace.shared.desktopImageURL(for: screen)
        let resolvedURL = Self.resolveWallpaperFileURL(rawURL)
        let modDate = resolvedURL.flatMap {
            try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        }
        let isDark: Bool = {
            if let style = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") {
                return style == "Dark"
            }
            return NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        }()

        var fillRGBA: (CGFloat, CGFloat, CGFloat, CGFloat)? = nil
        if let options = NSWorkspace.shared.desktopImageOptions(for: screen),
           let nsColor = options[.fillColor] as? NSColor,
           let srgb = nsColor.usingColorSpace(.sRGB)
        {
            fillRGBA = (srgb.redComponent, srgb.greenComponent, srgb.blueComponent, srgb.alphaComponent)
        }

        return ScreenSnapshot(
            screenID: screenID,
            url: resolvedURL,
            modDate: modDate,
            isDark: isDark,
            fillColorRGBA: fillRGBA
        )
    }

    nonisolated private static func resolveWallpaperFileURL(_ url: URL?) -> URL? {
        guard let url else { return nil }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
            return url
        }
        if !isDir.boolValue {
            return url
        }
        let exts: Set<String> = ["heic", "jpg", "jpeg", "png", "tiff", "webp", "mov", "mp4", "m4v"]
        let items = (try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []
        return items.first { exts.contains($0.pathExtension.lowercased()) }
    }

    nonisolated private static func buildUnblurredWallpaper(from snap: ScreenSnapshot, maxPixelSize: Int) -> NSImage? {
        if let url = snap.url,
           let cg = loadCGImage(from: url, isDark: snap.isDark, maxPixelSize: maxPixelSize)
        {
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
        if let rgba = snap.fillColorRGBA,
           let cg = makeSolidFallbackCGImage(rgba: rgba)
        {
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
        return nil
    }

    nonisolated private static func buildBlurredWallpaper(from snap: ScreenSnapshot) -> BlurredWallpaper? {
        if let url = snap.url, let cg = loadCGImage(from: url, isDark: snap.isDark) {
            return blurCGImage(cg)
        }
        if let rgba = snap.fillColorRGBA, let cg = makeSolidFallbackCGImage(rgba: rgba) {
            return blurCGImage(cg)
        }
        return nil
    }

    nonisolated private static func loadCGImage(from url: URL, isDark: Bool, maxPixelSize: Int = 720) -> CGImage? {
        let ext = url.pathExtension.lowercased()
        if ext == "mov" || ext == "mp4" || ext == "m4v" {
            let asset = AVURLAsset(url: url)
            let gen = AVAssetImageGenerator(asset: asset)
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: maxPixelSize, height: maxPixelSize)
            if #available(macOS 13.0, *) {
                let sem = DispatchSemaphore(value: 0)
                var captured: CGImage?
                gen.generateCGImageAsynchronously(for: .zero) { cg, _, _ in
                    captured = cg
                    sem.signal()
                }
                _ = sem.wait(timeout: .now() + 2.0)
                if let captured {
                    return captured
                }
            } else if let cg = try? gen.copyCGImage(at: .zero, actualTime: nil) {
                return cg
            }
        }

        if let src = CGImageSourceCreateWithURL(url as CFURL, nil) {
            let count = CGImageSourceGetCount(src)
            if count > 0 {
                let index = pickFrameIndex(source: src, count: count, isDark: isDark)
                let thumbOpts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
                ]
                if let cg = CGImageSourceCreateThumbnailAtIndex(src, index, thumbOpts as CFDictionary) {
                    return cg
                }
                if let cg = CGImageSourceCreateImageAtIndex(src, index, nil) {
                    return cg
                }
            }
        }

        if let nsImg = NSImage(contentsOf: url) {
            return nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        return nil
    }

    nonisolated private static func pickFrameIndex(source: CGImageSource, count: Int, isDark: Bool) -> Int {
        guard count > 1 else { return 0 }
        if let meta = CGImageSourceCopyMetadataAtIndex(source, 0, nil),
           let tags = CGImageMetadataCopyTags(meta) as? [CGImageMetadataTag]
        {
            for tag in tags {
                if (CGImageMetadataTagCopyName(tag) as String?) == "apr",
                   let b64 = CGImageMetadataTagCopyValue(tag) as? String,
                   let data = Data(base64Encoded: b64),
                   let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
                {
                    let key = isDark ? "d" : "l"
                    if let idx = plist[key] as? Int, idx >= 0, idx < count {
                        return idx
                    }
                }
            }
        }
        if count == 2 {
            return isDark ? 1 : 0
        }
        return 0
    }

    nonisolated private static func makeSolidFallbackCGImage(rgba: (CGFloat, CGFloat, CGFloat, CGFloat)) -> CGImage? {
        let size = 64
        guard let ctx = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.setFillColor(CGColor(red: rgba.0, green: rgba.1, blue: rgba.2, alpha: rgba.3))
        ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))
        return ctx.makeImage()
    }

    nonisolated private static func blurCGImage(_ cgImage: CGImage) -> BlurredWallpaper? {
        let ci = CIImage(cgImage: cgImage)
        let extent = ci.extent
        guard extent.width > 0, extent.height > 0 else { return nil }

        let minDim = min(extent.width, extent.height)
        let sigma = max(38.0, minDim * 0.068)
        let blurred = ci
            .clampedToExtent()
            .applyingGaussianBlur(sigma: sigma)
            .cropped(to: extent)

        guard let outCG = ciContext.createCGImage(blurred, from: extent) else {
            return nil
        }

        let avgLum: Double = {
            let avgFilter = blurred.applyingFilter(
                "CIAreaAverage",
                parameters: [kCIInputExtentKey: CIVector(cgRect: extent)]
            )
            var rgba = [UInt8](repeating: 0, count: 4)
            ciContext.render(
                avgFilter,
                toBitmap: &rgba,
                rowBytes: 4,
                bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                format: .RGBA8,
                colorSpace: CGColorSpaceCreateDeviceRGB()
            )
            let r = Double(rgba[0]) / 255.0
            let g = Double(rgba[1]) / 255.0
            let b = Double(rgba[2]) / 255.0
            return 0.2126 * r + 0.7152 * g + 0.0722 * b
        }()

        let nsImage = NSImage(cgImage: outCG, size: NSSize(width: outCG.width, height: outCG.height))
        return BlurredWallpaper(image: nsImage, averageLuminance: avgLum)
    }
}

@MainActor
final class LeatherTextureService {
    static let shared = LeatherTextureService()

    private(set) var prebakedTile: NSImage?
    private var isPrewarming = false

    private init() {}

    func prewarm() {
        guard prebakedTile == nil, !isPrewarming else { return }
        isPrewarming = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let tile = Self.makePrebakedLeatherTile()
            Task { @MainActor [weak self] in
                self?.prebakedTile = tile
                self?.isPrewarming = false
            }
        }
    }

    func tileSync() -> NSImage? {
        if let existing = prebakedTile {
            return existing
        }
        let built = Self.makePrebakedLeatherTile()
        prebakedTile = built
        return built
    }

    nonisolated private static func hash(_ x: Int, _ y: Int, _ seed: Int) -> Double {
        var n = x &* 374761393 &+ y &* 668265263 &+ seed &* 1442695041
        n = (n ^ (n >> 13)) &* 1274126177
        n = n ^ (n >> 16)
        return Double(n & 0x7fffffff) / Double(0x7fffffff)
    }

    /// Generates a pre-baked warm brown pebble leather tile in sRGB so runtime rendering
    /// needs zero per-frame blendMode(.overlay) passes.
    nonisolated private static func makePrebakedLeatherTile() -> NSImage? {
        let size = 192
        let cell = 8
        let grid = size / cell
        var pts: [(Double, Double)] = []
        pts.reserveCapacity(grid * grid)
        for gy in 0..<grid {
            for gx in 0..<grid {
                let jx = (Double(gx) + 0.16 + 0.68 * hash(gx, gy, 10)) * Double(cell)
                let jy = (Double(gy) + 0.16 + 0.68 * hash(gx, gy, 20)) * Double(cell)
                pts.append((jx, jy))
            }
        }

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: size,
            pixelsHigh: size,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: size * 4,
            bitsPerPixel: 32
        ), let data = rep.bitmapData else {
            return nil
        }

        // Base warm brown (#6A3F1C) modulated by overlay-like Voronoi pebble grain
        let baseR = 0x6A / 255.0
        let baseG = 0x3F / 255.0
        let baseB = 0x1C / 255.0

        @inline(__always)
        func overlayBlend(_ base: Double, _ top: Double) -> Double {
            base < 0.5 ? (2.0 * base * top) : (1.0 - 2.0 * (1.0 - base) * (1.0 - top))
        }

        for py in 0..<size {
            for px in 0..<size {
                let gx0 = px / cell
                let gy0 = py / cell
                var minD1 = 1e9
                var minD2 = 1e9

                for dy in -1...1 {
                    for dx in -1...1 {
                        let nx = (gx0 + dx + grid) % grid
                        let ny = (gy0 + dy + grid) % grid
                        let p = pts[ny * grid + nx]
                        let ox = p.0 + Double((gx0 + dx - nx)) * Double(cell)
                        let oy = p.1 + Double((gy0 + dy - ny)) * Double(cell)
                        let rx = Double(px) - ox
                        let ry = Double(py) - oy
                        let d = sqrt(rx * rx + ry * ry)
                        if d < minD1 {
                            minD2 = minD1
                            minD1 = d
                        } else if d < minD2 {
                            minD2 = d
                        }
                    }
                }

                let edge = min(max((minD2 - minD1) / Double(cell) * 1.85, 0.0), 1.0)
                let micro = (hash(px, py, 33) - 0.5) * 0.10
                let grain = min(max(0.24 + 0.58 * pow(edge, 0.62) + micro, 0.0), 1.0)

                // Mix 62% overlay with 38% base to match the calibrated leather panel tone
                let r = baseR * 0.38 + overlayBlend(baseR, grain) * 0.62
                let g = baseG * 0.38 + overlayBlend(baseG, grain) * 0.62
                let b = baseB * 0.38 + overlayBlend(baseB, grain) * 0.62

                let idx = (py * size + px) * 4
                data[idx] = UInt8(min(max(r * 255.0, 0), 255))
                data[idx + 1] = UInt8(min(max(g * 255.0, 0), 255))
                data[idx + 2] = UInt8(min(max(b * 255.0, 0), 255))
                data[idx + 3] = 255
            }
        }

        let img = NSImage(size: NSSize(width: size, height: size))
        img.addRepresentation(rep)
        return img
    }
}

enum ScreenSnapshotService {
    static var hasPermission: Bool {
        CGPreflightScreenCaptureAccess()
    }

    @discardableResult
    static func requestPermission() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    static func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    @MainActor
    static func captureAll(screens: [NSScreen]) async -> [CGDirectDisplayID: CGImage] {
        guard #available(macOS 14.0, *), hasPermission else {
            return [:]
        }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let displaysByID = Dictionary(uniqueKeysWithValues: content.displays.map { ($0.displayID, $0) })

            let targets: [(CGDirectDisplayID, SCContentFilter, SCStreamConfiguration)] = screens.compactMap { screen in
                let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID)
                    ?? CGMainDisplayID()
                guard let scDisplay = displaysByID[displayID] else { return nil }
                // Capture everything currently visible on screen (including Settings during Show Preview)
                // because the BreakOverlay windows have not been created yet.
                let filter = SCContentFilter(
                    display: scDisplay,
                    excludingApplications: [],
                    exceptingWindows: []
                )
                let config = SCStreamConfiguration()
                let scale = screen.backingScaleFactor
                config.width = max(Int(screen.frame.width * scale), 1)
                config.height = max(Int(screen.frame.height * scale), 1)
                config.showsCursor = false
                if let csName = screen.colorSpace?.cgColorSpace?.name {
                    config.colorSpaceName = csName
                } else {
                    config.colorSpaceName = CGColorSpace.displayP3
                }
                return (displayID, filter, config)
            }

            return await withTaskGroup(of: (CGDirectDisplayID, CGImage?).self) { group in
                for (displayID, filter, config) in targets {
                    group.addTask {
                        let cg = try? await SCScreenshotManager.captureImage(
                            contentFilter: filter,
                            configuration: config
                        )
                        return (displayID, cg)
                    }
                }
                var results: [CGDirectDisplayID: CGImage] = [:]
                for await (displayID, cg) in group {
                    if let cg {
                        results[displayID] = cg
                    }
                }
                return results
            }
        } catch {
            NSLog("LookCraft ScreenSnapshotService capture error: \(error)")
            return [:]
        }
    }
}

final class CustomMediaStore {
    static let shared = CustomMediaStore()

    static let allowedContentTypes: [UTType] = [.image, .movie, .mpeg4Movie, .quickTimeMovie]
    private static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]

    private let thumbnailCache = NSCache<NSString, NSImage>()

    private init() {}

    var mediaDirectoryURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("LookCraft", isDirectory: true)
            .appendingPathComponent("custom-media", isDirectory: true)
    }

    func fileURL(for item: CustomMediaItem) -> URL {
        mediaDirectoryURL.appendingPathComponent(item.filename, isDirectory: false)
    }

    func importMedia(from sourceURL: URL) -> CustomMediaItem? {
        let ext = sourceURL.pathExtension.lowercased()
        let kind: CustomMediaKind = Self.videoExtensions.contains(ext) ? .video : .image
        let id = UUID().uuidString
        let safeExt = ext.isEmpty ? (kind == .video ? "mp4" : "png") : ext
        let filename = "\(id).\(safeExt)"
        let rawName = sourceURL.deletingPathExtension().lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayName = rawName.isEmpty ? (kind == .video ? "Video" : "Image") : rawName

        let didAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        do {
            try FileManager.default.createDirectory(at: mediaDirectoryURL, withIntermediateDirectories: true)
            let destURL = mediaDirectoryURL.appendingPathComponent(filename, isDirectory: false)
            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.copyItem(at: sourceURL, to: destURL)
            return CustomMediaItem(id: id, name: displayName, filename: filename, kind: kind)
        } catch {
            NSLog("LookCraft CustomMediaStore import error: \(error)")
            return nil
        }
    }

    func deleteMedia(item: CustomMediaItem) {
        thumbnailCache.removeObject(forKey: item.id as NSString)
        let url = fileURL(for: item)
        try? FileManager.default.removeItem(at: url)
    }

    func loadFullImage(for item: CustomMediaItem) -> NSImage? {
        guard item.kind == .image else { return nil }
        let url = fileURL(for: item)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return NSImage(contentsOf: url)
    }

    func thumbnail(for item: CustomMediaItem, maxPixelSize: CGFloat = 320) -> NSImage? {
        let cacheKey = item.id as NSString
        if let cached = thumbnailCache.object(forKey: cacheKey) {
            return cached
        }

        let url = fileURL(for: item)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }

        let image: NSImage?
        switch item.kind {
        case .image:
            image = downsampleImage(at: url, maxPixelSize: maxPixelSize)
        case .video:
            image = generateVideoThumbnail(at: url, maxPixelSize: maxPixelSize)
        }

        if let image {
            thumbnailCache.setObject(image, forKey: cacheKey)
        }
        return image
    }

    private func downsampleImage(at url: URL, maxPixelSize: CGFloat) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return NSImage(contentsOf: url)
        }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    private func generateVideoThumbnail(at url: URL, maxPixelSize: CGFloat) -> NSImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixelSize, height: maxPixelSize)

        let times = [
            CMTime(seconds: 0.5, preferredTimescale: 600),
            .zero
        ]
        for time in times {
            if let cgImage = try? generator.copyCGImage(at: time, actualTime: nil) {
                return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            }
        }
        return nil
    }
}
