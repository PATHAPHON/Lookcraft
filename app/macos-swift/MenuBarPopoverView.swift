import AppKit
import SwiftUI

enum PopoverTab: String, CaseIterable {
    case now = "Now"
    case stats = "Stats"
}

struct PopoverVisualEffectBackdrop: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .fullScreenUI
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        DispatchQueue.main.async {
            view.window?.isOpaque = false
            view.window?.backgroundColor = .clear
        }
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        DispatchQueue.main.async {
            nsView.window?.isOpaque = false
            nsView.window?.backgroundColor = .clear
        }
    }
}

struct NotchedBubbleShape: Shape {
    var cornerRadius: CGFloat = 12
    var notchWidth: CGFloat = 28
    var notchHeight: CGFloat = 11

    func path(in rect: CGRect) -> Path {
        let r = min(cornerRadius, rect.width * 0.25, (rect.height - notchHeight) * 0.5)
        let topY = rect.minY + notchHeight
        let midX = rect.midX
        let halfNotch = notchWidth * 0.5

        var path = Path()
        path.move(to: CGPoint(x: rect.minX + r, y: topY))
        path.addLine(to: CGPoint(x: midX - halfNotch, y: topY))
        path.addCurve(
            to: CGPoint(x: midX, y: rect.minY),
            control1: CGPoint(x: midX - halfNotch * 0.42, y: topY),
            control2: CGPoint(x: midX - halfNotch * 0.28, y: rect.minY)
        )
        path.addCurve(
            to: CGPoint(x: midX + halfNotch, y: topY),
            control1: CGPoint(x: midX + halfNotch * 0.28, y: rect.minY),
            control2: CGPoint(x: midX + halfNotch * 0.42, y: topY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - r, y: topY))
        path.addArc(
            center: CGPoint(x: rect.maxX - r, y: topY + r),
            radius: r,
            startAngle: .degrees(-90),
            endAngle: .degrees(0),
            clockwise: false
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addArc(
            center: CGPoint(x: rect.maxX - r, y: rect.maxY - r),
            radius: r,
            startAngle: .degrees(0),
            endAngle: .degrees(90),
            clockwise: false
        )
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addArc(
            center: CGPoint(x: rect.minX + r, y: rect.maxY - r),
            radius: r,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )
        path.addLine(to: CGPoint(x: rect.minX, y: topY + r))
        path.addArc(
            center: CGPoint(x: rect.minX + r, y: topY + r),
            radius: r,
            startAngle: .degrees(180),
            endAngle: .degrees(270),
            clockwise: false
        )
        path.closeSubpath()
        return path
    }
}

struct ScreenScoreGaugeView: View {
    let score: UInt32?
    let hasEnoughData: Bool
    let outerProgress: Float
    let innerProgress: Float

    // 220-degree sweep centered at the top (-200 deg to +20 deg)
    private let startAngle: Angle = .degrees(160)
    private let totalSweep: Double = 220.0

    var body: some View {
        ZStack {
            // Outer ring track (olive / warm green)
            ArcShape(startAngle: startAngle, sweepDegrees: totalSweep)
                .stroke(
                    Color(red: 0.46, green: 0.46, blue: 0.22).opacity(0.36),
                    style: StrokeStyle(lineWidth: 9, lineCap: .round)
                )
                .frame(width: 112, height: 112)

            if hasEnoughData && outerProgress > 0 {
                ArcShape(startAngle: startAngle, sweepDegrees: totalSweep * Double(outerProgress))
                    .stroke(
                        Color(red: 0.68, green: 0.78, blue: 0.28),
                        style: StrokeStyle(lineWidth: 9, lineCap: .round)
                    )
                    .frame(width: 112, height: 112)
            }

            // Inner ring track (muted violet)
            ArcShape(startAngle: startAngle, sweepDegrees: totalSweep)
                .stroke(
                    Color(red: 0.36, green: 0.29, blue: 0.38).opacity(0.45),
                    style: StrokeStyle(lineWidth: 9, lineCap: .round)
                )
                .frame(width: 86, height: 86)

            if hasEnoughData && innerProgress > 0 {
                ArcShape(startAngle: startAngle, sweepDegrees: totalSweep * Double(innerProgress))
                    .stroke(
                        Color(red: 0.73, green: 0.56, blue: 0.88),
                        style: StrokeStyle(lineWidth: 9, lineCap: .round)
                    )
                    .frame(width: 86, height: 86)
            }

            if hasEnoughData, let score {
                Text("\(score)")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .monospacedDigit()
                    .offset(y: 4)
            } else {
                HStack(spacing: 4) {
                    Capsule()
                        .fill(.white.opacity(0.65))
                        .frame(width: 9, height: 3)
                    Capsule()
                        .fill(.white.opacity(0.65))
                        .frame(width: 9, height: 3)
                }
                .offset(y: 4)
            }
        }
        .frame(width: 130, height: 102)
    }
}

private struct ArcShape: Shape {
    let startAngle: Angle
    let sweepDegrees: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) * 0.5
        path.addArc(
            center: center,
            radius: radius,
            startAngle: startAngle,
            endAngle: .degrees(startAngle.degrees + sweepDegrees),
            clockwise: false
        )
        return path
    }
}

struct MenuBarPopoverView: View {
    @Environment(\.dismiss) private var dismissPopover
    @ObservedObject var bridge: CoreBridge

    @State private var activeTab: PopoverTab
    private let staticSnapshot: Bool
    @State private var showDatePicker = false
    @State private var showScoreExplanation = false
    @AppStorage("hideScreenScoreInfo") private var hideScreenScoreInfo = false
    @Namespace private var glassNamespace
    @Namespace private var tabPillNamespace

    init(bridge: CoreBridge, initialTab: PopoverTab = .now, staticSnapshot: Bool = false) {
        self.bridge = bridge
        self.staticSnapshot = staticSnapshot
        _activeTab = State(initialValue: initialTab)
    }

    var body: some View {
        ZStack {
            if !staticSnapshot {
                PopoverVisualEffectBackdrop(material: .fullScreenUI, blendingMode: .behindWindow)
                    .ignoresSafeArea()
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.22, green: 0.24, blue: 0.26).opacity(0.45),
                        Color(red: 0.14, green: 0.15, blue: 0.17).opacity(0.55),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }

            VStack(spacing: 0) {
                headerBar
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 10)

                if activeTab == .now {
                    nowTabContent
                } else {
                    statsTabContent
                }
            }
        }
        .frame(width: 344)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            bridge.refreshStats()
        }
    }

    // MARK: - Header Bar

    @ViewBuilder
    private var headerBar: some View {
        if #available(macOS 26.0, *), !staticSnapshot {
            GlassEffectContainer(spacing: 18) {
                headerBarContent
            }
        } else {
            headerBarContent
        }
    }

    private var headerBarContent: some View {
        HStack {
            if activeTab == .stats {
                Button {
                    showDatePicker.toggle()
                } label: {
                    Image(systemName: "calendar")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.85))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .modifier(LiquidGlassModifier(shape: .circle, interactive: true, staticSnapshot: staticSnapshot))
                .modifier(LiquidGlassIDModifier(id: "calendarBtn", namespace: glassNamespace, staticSnapshot: staticSnapshot))
                .help("Browse daily stats")
                .popover(isPresented: $showDatePicker, arrowEdge: .bottom) {
                    datePickerPopover
                }
            } else {
                Color.clear.frame(width: 28, height: 28)
            }

            Spacer()

            // [Now | Stats] pill segmented control with droplet morphing
            HStack(spacing: 2) {
                ForEach(PopoverTab.allCases, id: \.self) { tab in
                    Button {
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.72)) {
                            activeTab = tab
                        }
                    } label: {
                        Text(tab.rawValue)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(activeTab == tab ? .white : .white.opacity(0.72))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 5)
                            .background {
                                if activeTab == tab {
                                    Capsule()
                                        .fill(Color.white.opacity(0.22))
                                        .matchedGeometryEffect(id: "activeTabPill", in: tabPillNamespace)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .modifier(LiquidGlassModifier(shape: .capsule, interactive: true, staticSnapshot: staticSnapshot))
            .modifier(LiquidGlassIDModifier(id: "tabSwitcher", namespace: glassNamespace, staticSnapshot: staticSnapshot))

            Spacer()

            Button {
                SettingsWindowController.shared.show(bridge: bridge)
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white.opacity(0.85))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .modifier(LiquidGlassModifier(shape: .circle, interactive: true, staticSnapshot: staticSnapshot))
            .modifier(LiquidGlassIDModifier(id: "settingsBtn", namespace: glassNamespace, staticSnapshot: staticSnapshot))
            .help("Open Settings")
        }
    }

    private var datePickerPopover: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Daily History")
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
                .padding(.horizontal, 6)
                .padding(.top, 4)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(bridge.stats.available_dates, id: \.self) { dateStr in
                        let isSelected = bridge.stats.selected_date == dateStr
                        Button {
                            bridge.selectStatsDate(dateStr == bridge.stats.available_dates.first ? nil : dateStr)
                            showDatePicker = false
                        } label: {
                            HStack {
                                Text(formattedDateLabel(dateStr))
                                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(.accentColor)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(isSelected ? Color.accentColor.opacity(0.15) : Color.clear)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 180)
        }
        .padding(8)
        .frame(width: 200)
    }

    // MARK: - Now Tab

    @ViewBuilder
    private var nowTabContent: some View {
        if bridge.state.isStopped {
            stoppedNowView
        } else {
            runningNowView
        }
    }

    private var stoppedNowView: some View {
        VStack(spacing: 14) {
            Spacer().frame(height: 6)

            Image(systemName: "stop.circle")
                .font(.system(size: 24, weight: .regular))
                .foregroundColor(.white.opacity(0.78))

            Text("Start LookCraft to enable screen breaks and wellness reminders")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.white.opacity(0.78))
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .padding(.horizontal, 26)

            Button {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.74)) {
                    bridge.startLookCraft()
                }
            } label: {
                Text("Start LookCraft")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .modifier(LiquidGlassModifier(shape: .capsule, interactive: true, staticSnapshot: staticSnapshot, fallbackOpacity: 0.24))
            .padding(.top, 2)

            HStack {
                Spacer()
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Text("Quit LookCraft")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.white.opacity(0.45))
                }
                .buttonStyle(.plain)
                Spacer()
            }
            .padding(.top, 2)
            .padding(.bottom, 14)
        }
        .padding(.horizontal, 16)
    }

    private var runningNowView: some View {
        VStack(spacing: 12) {
            // Status / Countdown Card
            VStack(spacing: 4) {
                Text(runningStatusHeader)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.65))

                if bridge.state.mode == "working" || bridge.state.mode == "break" {
                    Text(bridge.state.formatted_remaining)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .monospacedDigit()
                } else {
                    Text(bridge.statusLine)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white.opacity(0.92))
                        .padding(.vertical, 4)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.white.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.white.opacity(0.11), lineWidth: 1)
                    )
            )

            // Primary Break Actions & Pause Controls
            runningControlsGroup

            // Footer: Stop & Quit
            HStack {
                Button {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.74)) {
                        bridge.stopLookCraft()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "stop.circle")
                            .font(.system(size: 12))
                        Text("Stop LookCraft")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(.white.opacity(0.72))
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    NSApp.terminate(nil)
                } label: {
                    Text("Quit LookCraft")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white.opacity(0.55))
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 14)
        }
        .padding(.horizontal, 16)
    }

    private var runningStatusHeader: String {
        switch bridge.state.mode {
        case "working":
            return "Next break in"
        case "break":
            return bridge.state.is_long_break ? "Long break remaining" : "Eye break remaining"
        case "paused":
            return "Timer paused"
        case "smart_paused":
            return "Smart pause active"
        case "outside_office_hours":
            return "Schedule"
        default:
            return "Status"
        }
    }

    @ViewBuilder
    private var runningControlsGroup: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                glassActionButton(title: "Break Now", icon: "eye") {
                    dismissPopover()
                    bridge.startBreak(isLong: false)
                }
                glassActionButton(title: "Long Break", icon: "cup.and.saucer") {
                    dismissPopover()
                    bridge.startBreak(isLong: true)
                }
            }

            VStack(spacing: 8) {
                glassActionButton(
                    title: bridge.state.isPaused ? "Resume" : "Pause",
                    icon: bridge.state.isPaused ? "play.fill" : "pause.fill"
                ) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.74)) {
                        bridge.togglePause()
                    }
                }

                HStack(spacing: 6) {
                    Text("Pause for")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.white.opacity(0.58))
                    Spacer()
                    ForEach([15, 30, 60], id: \.self) { mins in
                        Button {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.74)) {
                                bridge.pauseForMinutes(UInt64(mins))
                            }
                        } label: {
                            Text(mins == 60 ? "1h" : "\(mins)m")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(.white.opacity(0.88))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                        .modifier(LiquidGlassModifier(shape: .capsule, interactive: true, staticSnapshot: staticSnapshot, fallbackOpacity: 0.12))
                    }
                }
                .padding(.horizontal, 4)
            }

            if bridge.state.isInBreak && bridge.state.snoozes_remaining > 0 {
                glassActionButton(title: "Snooze +5 min", icon: "clock.arrow.circlepath") {
                    bridge.snoozeBreak(minutes: 5)
                }
            }
        }
    }

    private func glassActionButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
            }
            .foregroundColor(.white.opacity(0.92))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .modifier(LiquidGlassModifier(shape: .roundedRect(10), interactive: true, staticSnapshot: staticSnapshot, fallbackOpacity: 0.12))
    }

    // MARK: - Stats Tab

    private var statsTabContent: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 12) {
                // Score Header Pill
                HStack(spacing: 6) {
                    Text(bridge.stats.is_today ? "Today's Screen Score" : "\(formattedDateLabel(bridge.stats.selected_date)) Score")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.white.opacity(0.92))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.07))
                                .overlay(
                                    Capsule()
                                        .stroke(Color.white.opacity(0.14), lineWidth: 1)
                                )
                        )

                    if !bridge.stats.is_today {
                        Button {
                            bridge.selectStatsDate(nil)
                        } label: {
                            Text("Today")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.white.opacity(0.85))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(Color.white.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 4)

                // Dual-Arc Gauge
                ScreenScoreGaugeView(
                    score: bridge.stats.score,
                    hasEnoughData: bridge.stats.has_enough_data,
                    outerProgress: bridge.stats.outer_ring_progress,
                    innerProgress: bridge.stats.inner_ring_progress
                )
                .padding(.top, 4)

                // Notched Speech-Bubble Summary Card
                VStack(spacing: 8) {
                    Text(bridge.stats.status_message)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(.white.opacity(bridge.stats.has_enough_data ? 0.88 : 0.58))
                        .multilineTextAlignment(.center)

                    if bridge.stats.has_enough_data {
                        HStack(spacing: 16) {
                            statMiniMetric(label: "Screen", value: formattedDuration(bridge.stats.active_screen_secs))
                            statMiniMetric(label: "Breaks", value: "\(bridge.stats.breaks_completed)")
                            statMiniMetric(label: "Skipped", value: "\(bridge.stats.breaks_skipped)")
                        }
                        .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 14)
                .padding(.top, 22)
                .padding(.bottom, 13)
                .background(
                    NotchedBubbleShape(cornerRadius: 12, notchWidth: 28, notchHeight: 11)
                        .fill(Color.white.opacity(0.03))
                        .overlay(
                            NotchedBubbleShape(cornerRadius: 12, notchWidth: 28, notchHeight: 11)
                                .stroke(Color.white.opacity(0.12), lineWidth: 1)
                        )
                )
                .padding(.top, -10)

                // Dismissible Info Row
                if !hideScreenScoreInfo {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    showScoreExplanation.toggle()
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "questionmark.square.fill")
                                        .font(.system(size: 13))
                                        .foregroundColor(.white.opacity(0.45))
                                    Text("What is screen score?")
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundColor(.white.opacity(0.62))
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    hideScreenScoreInfo = true
                                }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(.white.opacity(0.45))
                                    .frame(width: 20, height: 20)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        if showScoreExplanation {
                            Text("Calculated after 15 minutes of active screen time by combining break adherence (60%) and break cadence (40%).")
                                .font(.system(size: 11.5))
                                .foregroundColor(.white.opacity(0.6))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.white.opacity(0.035))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(Color.white.opacity(0.08), lineWidth: 1)
                            )
                    )
                }

                Spacer().frame(height: (bridge.state.isStopped && bridge.stats.is_today) ? 148 : 8)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)

            // Frozen Stats Overlay when Stopped & viewing Today
            if bridge.state.isStopped && bridge.stats.is_today {
                frozenStatsOverlay
            }
        }
    }

    private var frozenStatsOverlay: some View {
        VStack(spacing: 10) {
            Image(systemName: "snowflake")
                .font(.system(size: 24, weight: .regular))
                .foregroundColor(.white.opacity(0.88))

            Text("Today's stats are frozen")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundColor(.white)

            Text("LookCraft is currently stopped, so no activity is being tracked. Start LookCraft to resume recording.")
                .font(.system(size: 11.5))
                .foregroundColor(.white.opacity(0.62))
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .padding(.horizontal, 20)

            Button {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.74)) {
                    bridge.startLookCraft()
                }
            } label: {
                Text("Start LookCraft")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 7.5)
            }
            .buttonStyle(.plain)
            .modifier(LiquidGlassModifier(shape: .capsule, interactive: true, staticSnapshot: staticSnapshot, fallbackOpacity: 0.28))
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 38)
        .padding(.bottom, 22)
        .background(
            ZStack {
                if !staticSnapshot {
                    PopoverVisualEffectBackdrop(material: .fullScreenUI, blendingMode: .behindWindow)
                } else {
                    Color(red: 0.14, green: 0.15, blue: 0.16).opacity(0.82)
                }
            }
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .black.opacity(0.85), location: 0.24),
                        .init(color: .black, location: 0.45),
                        .init(color: .black, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        )
    }

    private func statMiniMetric(label: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundColor(.white)
                .monospacedDigit()
            Text(label)
                .font(.system(size: 10.5))
                .foregroundColor(.white.opacity(0.55))
        }
    }

    private func formattedDuration(_ secs: Double) -> String {
        let totalMins = Int(secs) / 60
        let hrs = totalMins / 60
        let mins = totalMins % 60
        if hrs > 0 {
            return "\(hrs)h \(mins)m"
        }
        return "\(mins)m"
    }

    private func formattedDateLabel(_ iso: String) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        guard let date = formatter.date(from: iso) else { return iso }
        if Calendar.current.isDateInToday(date) {
            return "Today"
        }
        if Calendar.current.isDateInYesterday(date) {
            return "Yesterday"
        }
        let display = DateFormatter()
        display.dateFormat = "MMM d, yyyy"
        return display.string(from: date)
    }
}

private enum LiquidGlassShapeKind {
    case circle
    case capsule
    case roundedRect(CGFloat)
}

private struct LiquidGlassModifier: ViewModifier {
    let shape: LiquidGlassShapeKind
    var interactive: Bool = true
    var staticSnapshot: Bool = false
    var fallbackOpacity: Double = 0.08

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), !staticSnapshot {
            let glass = interactive ? Glass.regular.interactive() : Glass.regular
            switch shape {
            case .circle:
                content.glassEffect(glass, in: .circle)
            case .capsule:
                content.glassEffect(glass, in: .capsule)
            case .roundedRect(let r):
                content.glassEffect(glass, in: .rect(cornerRadius: r))
            }
        } else {
            switch shape {
            case .circle:
                content.background(
                    Circle()
                        .fill(Color.white.opacity(fallbackOpacity))
                        .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 0.75))
                )
            case .capsule:
                content.background(
                    Capsule()
                        .fill(Color.white.opacity(fallbackOpacity))
                        .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.75))
                )
            case .roundedRect(let r):
                content.background(
                    RoundedRectangle(cornerRadius: r)
                        .fill(Color.white.opacity(fallbackOpacity))
                        .overlay(RoundedRectangle(cornerRadius: r).stroke(Color.white.opacity(0.14), lineWidth: 0.75))
                )
            }
        }
    }
}

private struct LiquidGlassIDModifier: ViewModifier {
    let id: String
    let namespace: Namespace.ID
    var staticSnapshot: Bool = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), !staticSnapshot {
            content
                .glassEffectID(id, in: namespace)
                .glassEffectTransition(.matchedGeometry)
        } else {
            content
        }
    }
}
