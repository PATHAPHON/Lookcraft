import AppKit
import SwiftUI

private final class LookCraftAppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        BreakOverlayController.shared.releaseSystemGuards()
    }
}

@main
struct LookCraftApp: App {
    @NSApplicationDelegateAdaptor(LookCraftAppDelegate.self) private var appDelegate
    @StateObject private var bridge = CoreBridge()

    init() {
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--screenshot-nudge"), idx + 1 < args.count {
            let outPath = args[idx + 1]
            let tempBridge = CoreBridge()
            Task { @MainActor in
                let previewCanvas = ZStack {
                    LinearGradient(
                        colors: [
                            Color(red: 0.06, green: 0.09, blue: 0.24),
                            Color(red: 0.12, green: 0.16, blue: 0.42),
                            Color(red: 0.05, green: 0.07, blue: 0.18),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    PreBreakNudgeView(bridge: tempBridge, isPreview: true, forceVisible: true, staticSnapshot: true)
                }
                .frame(width: 560, height: 220)

                let renderer = ImageRenderer(content: previewCanvas)
                renderer.scale = 2.0
                if let nsImage = renderer.nsImage,
                   let tiff = nsImage.tiffRepresentation,
                   let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:])
                {
                    try? png.write(to: URL(fileURLWithPath: outPath))
                }
                NSApp.terminate(nil)
            }
        } else if let idx = args.firstIndex(of: "--screenshot-popover"), idx + 1 < args.count {
            let outDir = args[idx + 1]
            let tempBridge = CoreBridge()
            Task { @MainActor in
                try? FileManager.default.createDirectory(
                    atPath: outDir,
                    withIntermediateDirectories: true
                )

                @MainActor func render<V: View>(_ view: V, fileName: String) {
                    let framed = view
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .stroke(Color.white.opacity(0.18), lineWidth: 1)
                        )
                        .padding(16)
                        .background(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.16, green: 0.24, blue: 0.34),
                                    Color(red: 0.36, green: 0.22, blue: 0.28),
                                    Color(red: 0.10, green: 0.12, blue: 0.16),
                                ],
                                startPoint: .topTrailing,
                                endPoint: .bottomLeading
                            )
                        )

                    let renderer = ImageRenderer(content: framed)
                    renderer.scale = 2.0
                    if let nsImage = renderer.nsImage,
                       let tiff = nsImage.tiffRepresentation,
                       let rep = NSBitmapImageRep(data: tiff),
                       let png = rep.representation(using: .png, properties: [:])
                    {
                        try? png.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(fileName))
                    }
                }

                render(MenuBarPopoverView(bridge: tempBridge, initialTab: .now, staticSnapshot: true), fileName: "running-now.png")
                render(MenuBarPopoverView(bridge: tempBridge, initialTab: .stats, staticSnapshot: true), fileName: "running-stats.png")

                tempBridge.stopLookCraft()
                render(MenuBarPopoverView(bridge: tempBridge, initialTab: .now, staticSnapshot: true), fileName: "stopped-now.png")
                render(MenuBarPopoverView(bridge: tempBridge, initialTab: .stats, staticSnapshot: true), fileName: "stopped-stats.png")

                NSApp.terminate(nil)
            }
        } else if let idx = args.firstIndex(of: "--screenshot-split"), idx + 1 < args.count {
            let outPath = args[idx + 1]
            let wallpaper = WallpaperBackdropService.shared.unblurredWallpaper(for: nil, maxPixelSize: 1280)
            Task { @MainActor in
                let canvas = ZStack {
                    SplitBreakBackdrop(snapshotImage: wallpaper, splitProgress: 1.0)
                    VStack(spacing: 0) {
                        HStack(spacing: 6) {
                            Image(systemName: "clock")
                                .font(.system(size: 13.5, weight: .medium))
                            Text("17:53")
                                .font(.system(size: 14.5, weight: .medium, design: .rounded).monospacedDigit())
                        }
                        .foregroundStyle(.white.opacity(0.88))
                        .padding(.top, 110)

                        Spacer()

                        VStack(spacing: 10) {
                            Text("Step back, recharge")
                                .font(.system(size: 44, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                            Text("Focus on a distant point until it's time to resume")
                                .font(.system(size: 15.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.86))
                        }
                        Rectangle()
                            .fill(.white.opacity(0.32))
                            .frame(width: 84, height: 1)
                            .padding(.vertical, 22)
                        Text("00:07")
                            .font(.system(size: 36, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(Color(red: 0.96, green: 0.80, blue: 0.68))

                        Spacer()

                        HStack(spacing: 12) {
                            FrostedPillButton(title: "Skip Break", enabled: true) {}
                            FrostedPillButton(title: "Lock Screen", enabled: true) {}
                        }
                        .padding(.bottom, 108)
                    }
                }
                .frame(width: 1100, height: 860)

                let renderer = ImageRenderer(content: canvas)
                renderer.scale = 2.0
                if let nsImage = renderer.nsImage,
                   let tiff = nsImage.tiffRepresentation,
                   let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:])
                {
                    try? png.write(to: URL(fileURLWithPath: outPath))
                }
                NSApp.terminate(nil)
            }
        }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarPopoverView(bridge: bridge)
                .preferredColorScheme(.dark)
                .containerBackground(.clear, for: .window)
        } label: {
            menuBarLabelView
        }
        .menuBarExtraStyle(.window)
    }

    @ViewBuilder
    private var menuBarLabelView: some View {
        if let nsImage = Self.renderMenuBarLabel(
            title: bridge.menuBarTitle,
            isStopped: bridge.state.isStopped
        ) {
            Image(nsImage: nsImage)
                .renderingMode(.template)
        } else {
            HStack(spacing: 6) {
                Image(systemName: bridge.state.isStopped ? "eye.slash" : "eye")
                    .opacity(bridge.state.isStopped ? 0.55 : 1.0)
                if !bridge.menuBarTitle.isEmpty {
                    Text(bridge.menuBarTitle)
                        .monospacedDigit()
                }
            }
        }
    }

    private static let cachedMenuBarIcon: NSImage? = {
        guard let url = Bundle.main.url(forResource: "menubar_icon", withExtension: "png"),
              let image = NSImage(contentsOf: url) else {
            return nil
        }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
    }()

    private static func renderMenuBarLabel(title: String, isStopped: Bool) -> NSImage? {
        guard let icon = cachedMenuBarIcon else { return nil }
        let iconSize: CGFloat = 18
        let canvasHeight: CGFloat = 22
        let alpha: CGFloat = isStopped ? 0.55 : 1.0

        if title.isEmpty {
            let image = NSImage(size: NSSize(width: iconSize, height: canvasHeight), flipped: false) { _ in
                icon.draw(
                    in: NSRect(x: 0, y: (canvasHeight - iconSize) / 2, width: iconSize, height: iconSize),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: alpha
                )
                return true
            }
            image.isTemplate = true
            return image
        }

        let spacing: CGFloat = 6
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.black.withAlphaComponent(alpha)
        ]
        let attrString = NSAttributedString(string: title, attributes: attrs)
        let textSize = attrString.size()
        let totalWidth = ceil(iconSize + spacing + textSize.width)

        let image = NSImage(size: NSSize(width: totalWidth, height: canvasHeight), flipped: false) { _ in
            icon.draw(
                in: NSRect(x: 0, y: (canvasHeight - iconSize) / 2, width: iconSize, height: iconSize),
                from: .zero,
                operation: .sourceOver,
                fraction: alpha
            )
            // Optically center digits/lowercase to the icon's vertical center using capHeight
            // Note: in flipped:false, y=0 is bottom and font.descender is negative
            let textY = (canvasHeight - font.capHeight) / 2 + font.descender - 0.25
            attrString.draw(at: NSPoint(x: iconSize + spacing, y: textY))
            return true
        }
        image.isTemplate = true
        return image
    }
}
