import AppKit
import Combine
import SwiftUI

@MainActor
final class PreBreakNudgeController {
    static let shared = PreBreakNudgeController()

    private static let autoDismissDelay: TimeInterval = 5.0
    private static let fadeOutDuration: TimeInterval = 0.25

    private var panel: NSPanel?
    private var isPreviewMode = false
    private var autoDismissWorkItem: DispatchWorkItem?
    private var dismissGeneration: UInt64 = 0

    var isShowing: Bool { panel != nil }

    func show(bridge: CoreBridge, preview: Bool = false) {
        isPreviewMode = preview
        dismissGeneration &+= 1
        if let existing = panel {
            existing.alphaValue = 1.0
            existing.orderFrontRegardless()
            scheduleAutoDismiss()
            return
        }

        let width: CGFloat = 430
        let height: CGFloat = 138
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let originX = visible.midX - width * 0.5
        let originY = visible.maxY - height - 28

        let frame = NSRect(x: originX, y: originY, width: width, height: height)
        let p = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isReleasedWhenClosed = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.level = .floating
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.hidesOnDeactivate = false

        let view = PreBreakNudgeView(bridge: bridge, isPreview: preview)
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: frame.size)
        hosting.autoresizingMask = [.width, .height]
        p.contentView = hosting

        p.setFrame(frame, display: true)
        p.alphaValue = 1.0
        p.orderFrontRegardless()
        self.panel = p
        scheduleAutoDismiss()
    }

    func hide(animated: Bool = false) {
        autoDismissWorkItem?.cancel()
        autoDismissWorkItem = nil
        dismissGeneration &+= 1
        isPreviewMode = false
        guard let p = panel else { return }
        panel = nil

        if animated {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = Self.fadeOutDuration
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                p.animator().alphaValue = 0.0
            }, completionHandler: {
                DispatchQueue.main.async {
                    p.orderOut(nil)
                    p.contentView = nil
                    p.close()
                }
            })
        } else {
            p.orderOut(nil)
            DispatchQueue.main.async {
                p.contentView = nil
                p.close()
            }
        }
    }

    private func scheduleAutoDismiss() {
        autoDismissWorkItem?.cancel()
        let generation = dismissGeneration
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.dismissGeneration == generation else { return }
            self.hide(animated: true)
        }
        autoDismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.autoDismissDelay, execute: work)
    }

    var shouldAutoHideOnInactive: Bool {
        panel != nil && !isPreviewMode
    }
}

struct NudgeClockIconView: View {
    let remainingSecs: Double

    var body: some View {
        let mod = remainingSecs.truncatingRemainder(dividingBy: 60.0)
        let elapsedInMinute = mod == 0 ? 0.0 : (60.0 - mod)
        let angle = (elapsedInMinute / 60.0) * 360.0
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.38, green: 0.78, blue: 1.0),
                            Color(red: 0.14, green: 0.45, blue: 0.95),
                        ],
                        startPoint: .topTrailing,
                        endPoint: .bottomLeading
                    )
                )
                .shadow(color: Color(red: 0.18, green: 0.55, blue: 0.98).opacity(0.40), radius: 8, y: 2)

            ForEach(0..<12, id: \.self) { idx in
                RoundedRectangle(cornerRadius: 0.75)
                    .fill(.white.opacity(0.55))
                    .frame(width: 1.5, height: 3.5)
                    .offset(y: -17)
                    .rotationEffect(.degrees(Double(idx) * 30.0))
            }

            // Center dot + hand
            Capsule()
                .fill(.white)
                .frame(width: 2.2, height: 13)
                .offset(y: -5.5)
                .rotationEffect(.degrees(angle))
                .animation(.easeInOut(duration: 0.25), value: angle)

            Circle()
                .fill(.white)
                .frame(width: 4, height: 4)
        }
        .frame(width: 46, height: 46)
    }
}

struct PreBreakNudgeView: View {
    @ObservedObject var bridge: CoreBridge
    let isPreview: Bool
    var forceVisible: Bool = false
    var staticSnapshot: Bool = false

    @State private var appeared = false
    @State private var previewRemaining: Double = 0
    private let previewTimer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()

    private var activeRemainingSecs: Double {
        if isPreview {
            return previewRemaining > 0 ? previewRemaining : Double(bridge.config.pre_break_nudge_secs)
        }
        return bridge.state.remaining_secs
    }

    private var countdownText: String {
        if isPreview {
            let total = max(0, Int(activeRemainingSecs.rounded(.up)))
            let mins = total / 60
            let secs = total % 60
            return String(format: "%02d:%02d", mins, secs)
        }
        return bridge.state.formatted_remaining
    }

    private var clockSecs: Double {
        activeRemainingSecs
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)

        VStack(alignment: .center, spacing: 14) {
            HStack(spacing: 14) {
                NudgeClockIconView(remainingSecs: clockSecs)

                VStack(alignment: .leading, spacing: 2) {
                    Text(countdownText)
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())

                    Text("Almost time. Your eyes will appreciate this.")
                        .font(.system(size: 13.5, weight: .regular))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                }
            }

            actionButtonsContent
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .frame(width: 430, height: 138)
        .background {
            if #available(macOS 26.0, *), !staticSnapshot {
                Color.clear
                    .glassEffect(.regular, in: .rect(cornerRadius: 24))
            } else if !staticSnapshot {
                VisualEffectBackdrop()
                    .clipShape(shape)
                    .overlay(shape.stroke(.white.opacity(0.20), lineWidth: 0.75))
            } else {
                shape
                    .fill(Color(red: 0.14, green: 0.16, blue: 0.22).opacity(0.62))
                    .overlay(shape.stroke(.white.opacity(0.22), lineWidth: 1))
                    .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
            }
        }
        .opacity((appeared || forceVisible) ? 1.0 : 0.0)
        .offset(y: (appeared || forceVisible) ? 0 : -10)
        .onAppear {
            if isPreview {
                previewRemaining = Double(max(1, bridge.config.pre_break_nudge_secs))
            }
            withAnimation(.easeOut(duration: 0.28)) {
                appeared = true
            }
        }
        .onReceive(previewTimer) { _ in
            guard isPreview && !staticSnapshot else { return }
            if previewRemaining > 1 {
                previewRemaining -= 1
            } else {
                previewRemaining = Double(max(1, bridge.config.pre_break_nudge_secs))
            }
        }
    }

    private var actionButtonsContent: some View {
        HStack(spacing: 8) {
            GlassButton(
                title: "Start this break now",
                variant: .primary,
                size: .compact,
                staticSnapshot: staticSnapshot
            ) {
                PreBreakNudgeController.shared.hide()
                bridge.startBreak(isLong: false)
            }

            ForEach([1, 5, 15], id: \.self) { mins in
                GlassButton(
                    title: "+\(mins)m",
                    variant: .secondary,
                    size: .compact,
                    staticSnapshot: staticSnapshot
                ) {
                    if isPreview {
                        PreBreakNudgeController.shared.hide()
                    } else {
                        bridge.postponeWork(minutes: UInt64(mins))
                    }
                }
            }
        }
    }
}
