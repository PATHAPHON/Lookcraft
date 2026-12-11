import AppKit
import SwiftUI

@MainActor
final class ScreenRippleController {
    static let shared = ScreenRippleController()

    private var window: NSWindow?
    private var closeWorkItem: DispatchWorkItem?

    func trigger(from screenPoint: NSPoint? = nil, on targetScreen: NSScreen? = nil) {
        closeWorkItem?.cancel()
        closeWorkItem = nil
        if let existing = window {
            existing.orderOut(nil)
            existing.close()
            window = nil
        }

        let screen = targetScreen ?? NSScreen.main ?? NSScreen.screens.first
        let frame = screen?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let origin: CGPoint
        if let pt = screenPoint {
            // Convert AppKit bottom-left screen coordinates to SwiftUI top-left coordinates.
            origin = CGPoint(
                x: pt.x - frame.minX,
                y: frame.maxY - pt.y
            )
        } else {
            origin = CGPoint(x: frame.width * 0.5, y: 56)
        }

        let win = NSWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        win.isOpaque = false
        win.backgroundColor = .clear
        win.level = .screenSaver
        win.hasShadow = false
        win.ignoresMouseEvents = true
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        let view = ScreenRippleOverlayView(origin: origin, duration: 0.9)
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: frame.size)
        hosting.autoresizingMask = [.width, .height]
        win.contentView = hosting
        win.setFrame(frame, display: true)
        win.orderFrontRegardless()
        window = win

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.window?.orderOut(nil)
            self.window?.close()
            self.window = nil
        }
        closeWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95, execute: work)
    }
}

private struct ScreenRippleOverlayView: View {
    let origin: CGPoint
    let duration: Double

    @State private var startDate = Date()

    var body: some View {
        TimelineView(.animation) { context in
            let elapsed = context.date.timeIntervalSince(startDate)
            let progress = min(max(elapsed / duration, 0), 1)

            Canvas { ctx, size in
                guard progress < 1 else { return }
                let maxRadius = hypot(
                    max(origin.x, size.width - origin.x),
                    max(origin.y, size.height - origin.y)
                ) * 1.08

                let eased = 1 - pow(1 - progress, 3)
                let mainRadius = maxRadius * eased
                let fade = (1 - progress)

                // Primary glass shockwave ring
                let primaryRect = CGRect(
                    x: origin.x - mainRadius,
                    y: origin.y - mainRadius,
                    width: mainRadius * 2,
                    height: mainRadius * 2
                )
                ctx.stroke(
                    Path(ellipseIn: primaryRect),
                    with: .color(Color.white.opacity(0.28 * fade)),
                    lineWidth: max(1.5, 22 * (1 - progress * 0.65))
                )

                // Secondary trailing refraction ring
                let secondaryProgress = max(0, progress - 0.08)
                if secondaryProgress > 0 {
                    let secEased = 1 - pow(1 - secondaryProgress, 2.6)
                    let secRadius = maxRadius * secEased * 0.92
                    let secRect = CGRect(
                        x: origin.x - secRadius,
                        y: origin.y - secRadius,
                        width: secRadius * 2,
                        height: secRadius * 2
                    )
                    ctx.stroke(
                        Path(ellipseIn: secRect),
                        with: .color(Color.cyan.opacity(0.16 * fade)),
                        lineWidth: max(1, 10 * (1 - secondaryProgress))
                    )
                }

                // Subtle central bloom at the orb origin
                if progress < 0.35 {
                    let bloomFade = (1 - progress / 0.35) * 0.25
                    let bloomR: CGFloat = 110 * (0.4 + progress)
                    let bloomRect = CGRect(
                        x: origin.x - bloomR,
                        y: origin.y - bloomR,
                        width: bloomR * 2,
                        height: bloomR * 2
                    )
                    ctx.fill(
                        Path(ellipseIn: bloomRect),
                        with: .radialGradient(
                            Gradient(colors: [
                                Color.white.opacity(bloomFade),
                                Color.clear
                            ]),
                            center: origin,
                            startRadius: 0,
                            endRadius: bloomR
                        )
                    )
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}
