import AppKit
import SwiftUI

struct WellnessReminderItem: Identifiable, Equatable {
    let id = UUID()
    let reminderId: String
    let title: String
    let icon: String
    let size: ReminderSize
    let sound: String
    let stayUntilDismissed: Bool
}

@MainActor
final class WellnessHUDState: ObservableObject {
    @Published var activeItems: [WellnessReminderItem] = []
    @Published var foldedItems: [WellnessReminderItem] = []
    @Published var isHiddenForBreak = false
}

@MainActor
final class WellnessReminderHUDController {
    static let shared = WellnessReminderHUDController()

    let state = WellnessHUDState()

    private var panel: NSPanel?
    private var autoDismissWorkItem: DispatchWorkItem?
    private var queuedBatches: [[WellnessReminderItem]] = []
    private var soundsEnabled = true

    func enqueue(_ items: [WellnessReminderItem], config: CoreConfig) {
        guard !items.isEmpty else { return }
        soundsEnabled = config.sounds_enabled

        // Fold any currently waiting interactive reminders into the top orb.
        let waitingInteractive = state.activeItems.filter { $0.stayUntilDismissed }
        if !waitingInteractive.isEmpty {
            for item in waitingInteractive {
                if !state.foldedItems.contains(where: { $0.reminderId == item.reminderId }) {
                    state.foldedItems.append(item)
                }
            }
        }

        autoDismissWorkItem?.cancel()
        autoDismissWorkItem = nil

        if config.combine_due_reminders {
            state.activeItems = items
            playFirstSound(in: items)
        } else {
            state.activeItems = [items[0]]
            if items.count > 1 {
                queuedBatches.append(contentsOf: items.dropFirst().map { [$0] })
            }
            playFirstSound(in: [items[0]])
        }

        if !state.isHiddenForBreak {
            presentOrResizePanel()
            if config.ripple_on_reminder {
                ScreenRippleController.shared.trigger(from: orbScreenPoint())
            }
        }
        scheduleAutoDismissIfNeeded()
    }

    func dismissItem(_ item: WellnessReminderItem) {
        state.activeItems.removeAll { $0.id == item.id }
        if state.activeItems.isEmpty {
            autoDismissWorkItem?.cancel()
            autoDismissWorkItem = nil
            advanceQueueOrCollapse()
        } else {
            presentOrResizePanel()
            scheduleAutoDismissIfNeeded()
        }
    }

    func expandFoldedOrb() {
        guard !state.foldedItems.isEmpty else { return }
        autoDismissWorkItem?.cancel()
        autoDismissWorkItem = nil

        let restored = state.foldedItems
        state.foldedItems.removeAll()
        state.activeItems.append(contentsOf: restored)
        presentOrResizePanel()
        scheduleAutoDismissIfNeeded()
    }

    func hideForBreak() {
        state.isHiddenForBreak = true
        autoDismissWorkItem?.cancel()
        autoDismissWorkItem = nil
        panel?.orderOut(nil)
    }

    func restoreAfterBreak() {
        state.isHiddenForBreak = false
        if !state.activeItems.isEmpty || !state.foldedItems.isEmpty {
            presentOrResizePanel()
            scheduleAutoDismissIfNeeded()
        }
    }

    private func advanceQueueOrCollapse() {
        if !queuedBatches.isEmpty {
            let next = queuedBatches.removeFirst()
            state.activeItems = next
            playFirstSound(in: next)
            presentOrResizePanel()
            scheduleAutoDismissIfNeeded()
        } else if !state.foldedItems.isEmpty {
            presentOrResizePanel()
        } else {
            hidePanel()
        }
    }

    private func scheduleAutoDismissIfNeeded() {
        autoDismissWorkItem?.cancel()
        autoDismissWorkItem = nil

        guard !state.activeItems.isEmpty else { return }
        let hasInteractive = state.activeItems.contains { $0.stayUntilDismissed }
        guard !hasInteractive else { return }

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.state.activeItems.removeAll()
            self.advanceQueueOrCollapse()
        }
        autoDismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.0, execute: work)
    }

    private func playFirstSound(in items: [WellnessReminderItem]) {
        guard soundsEnabled else { return }
        if let sound = items.map(\.sound).first(where: { !$0.isEmpty && $0 != "None" }) {
            SystemServices.playSound(named: sound)
        }
    }

    private func targetPanelSize() -> CGSize {
        if state.activeItems.isEmpty {
            // Compact folded orb
            return CGSize(width: 110, height: 64)
        }
        let maxSize = state.activeItems.map(\.size).max { sizeRank($0) < sizeRank($1) } ?? .medium
        let baseWidth: CGFloat
        let rowHeight: CGFloat
        switch maxSize {
        case .small:
            baseWidth = 300
            rowHeight = 56
        case .medium:
            baseWidth = 360
            rowHeight = 68
        case .large:
            baseWidth = 430
            rowHeight = 82
        }
        let foldedHeaderHeight: CGFloat = state.foldedItems.isEmpty ? 0 : 44
        let height = CGFloat(state.activeItems.count) * rowHeight + foldedHeaderHeight + 28
        return CGSize(width: baseWidth, height: min(height, 420))
    }

    private func sizeRank(_ size: ReminderSize) -> Int {
        switch size {
        case .small: return 0
        case .medium: return 1
        case .large: return 2
        }
    }

    private func orbScreenPoint() -> NSPoint {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(x: visible.midX, y: visible.maxY - 46)
    }

    private func presentOrResizePanel() {
        let size = targetPanelSize()
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let originX = visible.midX - size.width * 0.5
        let originY = visible.maxY - size.height - 16
        let frame = NSRect(x: originX, y: originY, width: size.width, height: size.height)

        if let p = panel {
            p.setFrame(frame, display: true, animate: true)
            p.orderFrontRegardless()
            return
        }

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
        p.hasShadow = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.hidesOnDeactivate = false

        let rootView = WellnessReminderHUDRootView(
            state: state,
            onDismissItem: { [weak self] item in
                self?.dismissItem(item)
            },
            onExpandFolded: { [weak self] in
                self?.expandFoldedOrb()
            }
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = NSRect(origin: .zero, size: frame.size)
        hosting.autoresizingMask = [.width, .height]
        p.contentView = hosting

        p.setFrame(frame, display: true)
        p.orderFrontRegardless()
        panel = p
    }

    private func hidePanel() {
        guard let p = panel else { return }
        panel = nil
        p.orderOut(nil)
        DispatchQueue.main.async {
            p.contentView = nil
            p.close()
        }
    }
}

private struct WellnessReminderHUDRootView: View {
    @ObservedObject var state: WellnessHUDState
    let onDismissItem: (WellnessReminderItem) -> Void
    let onExpandFolded: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            if !state.foldedItems.isEmpty {
                Button(action: onExpandFolded) {
                    HStack(spacing: 6) {
                        Image(systemName: state.foldedItems.first?.icon ?? "bell.fill")
                            .font(.system(size: 13, weight: .semibold))
                        Text("\(state.foldedItems.count)")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
                .buttonStyle(.plain)
                .help("Show waiting reminders")
                .transition(.scale.combined(with: .opacity))
            }

            if !state.activeItems.isEmpty {
                VStack(spacing: 6) {
                    ForEach(state.activeItems) { item in
                        WellnessReminderPillRow(
                            item: item,
                            onDismiss: { onDismissItem(item) }
                        )
                    }
                }
                .transition(.scale(scale: 0.88, anchor: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.34, dampingFraction: 0.82), value: state.activeItems)
        .animation(.spring(response: 0.34, dampingFraction: 0.82), value: state.foldedItems)
        .preferredColorScheme(.dark)
    }
}

private struct WellnessReminderPillRow: View {
    let item: WellnessReminderItem
    let onDismiss: () -> Void

    private var iconDimension: CGFloat {
        switch item.size {
        case .small: return 28
        case .medium: return 34
        case .large: return 42
        }
    }

    private var titleFontSize: CGFloat {
        switch item.size {
        case .small: return 13.5
        case .medium: return 15.5
        case .large: return 18
        }
    }

    private var verticalPadding: CGFloat {
        switch item.size {
        case .small: return 8
        case .medium: return 11
        case .large: return 14
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: iconDimension, height: iconDimension)
                Image(systemName: item.icon)
                    .font(.system(size: iconDimension * 0.48, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: titleFontSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)

                if item.stayUntilDismissed {
                    Text("Tap checkmark when done")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.66))
                }
            }

            Spacer(minLength: 8)

            Button(action: onDismiss) {
                Image(systemName: item.stayUntilDismissed ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: item.stayUntilDismissed ? 22 : 18, weight: .semibold))
                    .foregroundStyle(
                        item.stayUntilDismissed
                            ? Color(red: 0.45, green: 0.92, blue: 0.68)
                            : Color.white.opacity(0.55)
                    )
            }
            .buttonStyle(.plain)
            .help(item.stayUntilDismissed ? "Mark as done" : "Dismiss")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, verticalPadding)
        .frame(maxWidth: .infinity)
        .glassEffect(.regular, in: .capsule)
        .shadow(color: .black.opacity(0.26), radius: 14, y: 6)
    }
}
