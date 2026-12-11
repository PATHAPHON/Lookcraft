import SwiftUI

enum SidebarSection: String, CaseIterable, Identifiable {
    case general = "General"
    case screenBreaks = "Screen Breaks"
    case smartPause = "Smart Pause"
    case wellnessReminders = "Wellness Reminders"
    case alertsNudges = "Alerts / Nudges"
    case sounds = "Sounds"
    case keyboardShortcuts = "Keyboard Shortcuts"
    case about = "About"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .screenBreaks: return "leaf.fill"
        case .smartPause: return "pause.fill"
        case .wellnessReminders: return "heart.fill"
        case .alertsNudges: return "bell.badge.fill"
        case .sounds: return "speaker.wave.2.fill"
        case .keyboardShortcuts: return "command"
        case .about: return "info.circle.fill"
        }
    }

    var badgeColor: Color {
        switch self {
        case .general, .screenBreaks, .smartPause, .wellnessReminders:
            return Color(red: 0.78, green: 0.27, blue: 0.70)
        case .alertsNudges, .sounds, .keyboardShortcuts:
            return Color(red: 0.85, green: 0.29, blue: 0.45)
        case .about:
            return Color(red: 0.84, green: 0.70, blue: 0.19)
        }
    }
}

enum ScreenBreaksSubPage {
    case main
    case customizeBreakScreen
    case longBreaks
    case officeHours
}

struct BadgeIconView: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 20

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(color.gradient)
            Image(systemName: symbol)
                .font(.system(size: size * 0.54, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )
        )
    }
}

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show(bridge: CoreBridge) {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let hostingController = NSHostingController(rootView: SettingsView(bridge: bridge))
        let win = NSWindow(contentViewController: hostingController)
        win.title = "LookCraft Settings"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.appearance = NSAppearance(named: .darkAqua)
        win.setContentSize(NSSize(width: 920, height: 700))
        win.minSize = NSSize(width: 880, height: 680)
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = win
    }
}

private struct SettingsSidebarBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

private struct SettingsNavState: Equatable {
    var section: SidebarSection
    var subPage: ScreenBreaksSubPage
}

struct SettingsView: View {
    @ObservedObject var bridge: CoreBridge
    @State private var selectedSection: SidebarSection? = .screenBreaks
    @State private var subPage: ScreenBreaksSubPage = .main
    @State private var backStack: [SettingsNavState] = []
    @State private var forwardStack: [SettingsNavState] = []
    @State private var isRestoringHistory = false
    @State private var isResettingSubPage = false
    @State private var previewBlurred: BlurredWallpaper? = nil
    @State private var previewUnblurred: NSImage? = nil
    @State private var hoveredMediaID: String? = nil
    @State private var editingReminder: CustomReminder? = nil
    @State private var isCreatingReminder = false

    var body: some View {
        HStack(spacing: 0) {
            sidebarPane
                .frame(width: 230)
                .frame(maxHeight: .infinity)
                .background(SettingsSidebarBackdrop())

            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(width: 1)
                .ignoresSafeArea(.container, edges: .top)

            VStack(spacing: 0) {
                detailTopBar
                detailContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(.dark)
        .frame(minWidth: 880, idealWidth: 920, minHeight: 680, idealHeight: 700)
        .onChange(of: selectedSection) { oldValue, newValue in
            guard !isRestoringHistory else { return }
            if let oldValue, oldValue != newValue {
                backStack.append(SettingsNavState(section: oldValue, subPage: subPage))
                forwardStack.removeAll()
            }
            if subPage != .main {
                isResettingSubPage = true
                subPage = .main
            }
        }
        .onChange(of: subPage) { oldValue, newValue in
            if isResettingSubPage {
                isResettingSubPage = false
                return
            }
            guard !isRestoringHistory else { return }
            if oldValue != newValue, let currentSection = selectedSection {
                backStack.append(SettingsNavState(section: currentSection, subPage: oldValue))
                forwardStack.removeAll()
            }
        }
    }

    private var sidebarPane: some View {
        VStack(spacing: 0) {
            // Reserve space for traffic lights in the hidden-titlebar window
            Color.clear
                .frame(height: 38)

            List(selection: $selectedSection) {
                sidebarRow(.general)

                Section("Focus & Wellbeing") {
                    sidebarRow(.screenBreaks)
                    sidebarRow(.smartPause)
                    sidebarRow(.wellnessReminders)
                }

                Section("Behavior & Feedback") {
                    sidebarRow(.alertsNudges)
                    sidebarRow(.sounds)
                    sidebarRow(.keyboardShortcuts)
                }

                Section("LookCraft") {
                    sidebarRow(.about)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
        }
    }

    private var detailTopBar: some View {
        let section = selectedSection ?? .screenBreaks
        return HStack(spacing: 12) {
            HStack(spacing: 0) {
                Button {
                    navigateBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 28, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(backStack.isEmpty)
                .foregroundStyle(backStack.isEmpty ? .tertiary : .primary)

                Rectangle()
                    .fill(Color.white.opacity(0.12))
                    .frame(width: 1, height: 14)

                Button {
                    navigateForward()
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 28, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(forwardStack.isEmpty)
                .foregroundStyle(forwardStack.isEmpty ? .tertiary : .primary)
            }
            .background(
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.06))
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(Color.white.opacity(0.10), lineWidth: 1)
                    )
            )

            Text(headerTitle(for: section))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)

            Spacer()
        }
        .padding(.horizontal, 18)
        .frame(height: 52)
    }

    private func navigateBack() {
        guard let target = backStack.popLast() else { return }
        if let currentSection = selectedSection {
            forwardStack.append(SettingsNavState(section: currentSection, subPage: subPage))
        }
        isRestoringHistory = true
        selectedSection = target.section
        subPage = target.subPage
        DispatchQueue.main.async {
            isRestoringHistory = false
        }
    }

    private func navigateForward() {
        guard let target = forwardStack.popLast() else { return }
        if let currentSection = selectedSection {
            backStack.append(SettingsNavState(section: currentSection, subPage: subPage))
        }
        isRestoringHistory = true
        selectedSection = target.section
        subPage = target.subPage
        DispatchQueue.main.async {
            isRestoringHistory = false
        }
    }

    private func sidebarRow(_ item: SidebarSection) -> some View {
        Label {
            Text(item.rawValue)
                .font(.system(size: 13))
        } icon: {
            BadgeIconView(symbol: item.symbol, color: item.badgeColor, size: 19)
        }
        .tag(item)
    }

    @ViewBuilder
    private var detailContent: some View {
        let section = selectedSection ?? .screenBreaks
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                detailHeader(section: section)

                switch section {
                case .general:
                    generalView
                case .screenBreaks:
                    screenBreaksContainer
                case .smartPause:
                    smartPauseView
                case .wellnessReminders:
                    wellnessView
                case .alertsNudges:
                    alertsView
                case .sounds:
                    soundsView
                case .keyboardShortcuts:
                    shortcutsView
                case .about:
                    aboutView
                }
            }
            .padding(24)
        }
    }

    @ViewBuilder
    private func detailHeader(section: SidebarSection) -> some View {
        HStack(spacing: 10) {
            if section == .screenBreaks && subPage != .main {
                Button {
                    subPage = .main
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            BadgeIconView(symbol: section.symbol, color: section.badgeColor, size: 24)

            Text(headerTitle(for: section))
                .font(.system(size: 20, weight: .semibold))
        }
    }

    private func headerTitle(for section: SidebarSection) -> String {
        if section == .screenBreaks {
            switch subPage {
            case .main: return "Screen Breaks"
            case .customizeBreakScreen: return "Customize break screen"
            case .longBreaks: return "Long breaks"
            case .officeHours: return "Office hours"
            }
        }
        return section.rawValue
    }

    // MARK: - Screen Breaks

    @ViewBuilder
    private var screenBreaksContainer: some View {
        switch subPage {
        case .main:
            screenBreaksMainView
        case .customizeBreakScreen:
            customizeBreakScreenView
        case .longBreaks:
            longBreaksView
        case .officeHours:
            officeHoursView
        }
    }

    private var screenBreaksMainView: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("General")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)

            SettingsCard {
                HStack(spacing: 12) {
                    ForEach(BreakSchedulePreset.allCases) { preset in
                        schedulePresetCard(preset)
                    }
                }
                .padding(.vertical, 4)

                if activeSchedulePreset == .custom {
                    Divider().padding(.vertical, 8)

                    HStack {
                        Text("Show breaks after")
                        Spacer()

                        Stepper("\(bridge.config.interval_hours) H", value: Binding(
                            get: { Int(bridge.config.interval_hours) },
                            set: {
                                bridge.config.interval_hours = UInt32($0)
                                bridge.config.interval_preset = BreakSchedulePreset.custom.rawValue
                                bridge.saveConfig()
                            }
                        ), in: 0...12)
                        .fixedSize()

                        Stepper("\(bridge.config.interval_minutes) M", value: Binding(
                            get: { Int(bridge.config.interval_minutes) },
                            set: {
                                bridge.config.interval_minutes = UInt32($0)
                                bridge.config.interval_preset = BreakSchedulePreset.custom.rawValue
                                bridge.saveConfig()
                            }
                        ), in: 1...59)
                        .fixedSize()

                        Text("of focused screen time")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)

                    Divider().padding(.vertical, 6)

                    HStack {
                        Text("Break duration")
                        Spacer()
                        Picker("", selection: Binding(
                            get: { bridge.config.break_duration_secs },
                            set: {
                                bridge.config.break_duration_secs = $0
                                bridge.config.interval_preset = BreakSchedulePreset.custom.rawValue
                                bridge.saveConfig()
                            }
                        )) {
                            ForEach([20, 30, 45, 60, 90, 120, 300, 600], id: \.self) { secs in
                                Text(formatBreakDurationOption(secs))
                                    .tag(UInt64(secs))
                            }
                        }
                        .labelsHidden()
                        .frame(width: 130)
                    }
                    .padding(.vertical, 4)
                }
            }

            SettingsCard {
                subPageRow(
                    icon: "paintbrush.fill",
                    title: "Customize break screen",
                    summary: activeBreakModeSummary
                ) {
                    subPage = .customizeBreakScreen
                }

                Divider().padding(.vertical, 6)

                subPageRow(
                    icon: "figure.walk",
                    title: "Long breaks",
                    summary: bridge.config.long_break_enabled
                        ? "Every \(bridge.config.long_break_threshold)rd break is a \(bridge.config.long_break_minutes) mins long break"
                        : "Disabled"
                ) {
                    subPage = .longBreaks
                }

                Divider().padding(.vertical, 6)

                subPageRow(
                    icon: "deskclock.fill",
                    title: "Office hours",
                    summary: bridge.config.office_hours_enabled
                        ? String(format: "%02d:%02d to %02d:%02d", bridge.config.office_start_hour, bridge.config.office_start_min, bridge.config.office_end_hour, bridge.config.office_end_min)
                        : "Disabled"
                ) {
                    subPage = .officeHours
                }
            }

            Text("Break enforcement")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)

            SettingsCard {
                HStack(spacing: 12) {
                    ForEach(BreakEnforcement.allCases) { mode in
                        enforcementCard(mode)
                    }
                }
                .padding(.vertical, 4)

                Divider().padding(.vertical, 8)

                HStack {
                    Text("Snoozes allowed per day")
                    Spacer()
                    Text("(\(bridge.state.snoozes_remaining) left today)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Stepper("\(bridge.config.snoozes_per_day)", value: Binding(
                        get: { Int(bridge.config.snoozes_per_day) },
                        set: { bridge.config.snoozes_per_day = UInt32($0); bridge.saveConfig() }
                    ), in: 0...20)
                    .fixedSize()
                }
                .padding(.vertical, 2)
            }

            Text("More")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)

            SettingsCard {
                HStack {
                    Text("Double escape action on break screen")
                    Spacer()
                    Picker("", selection: Binding(
                        get: { bridge.config.double_escape_action },
                        set: { bridge.config.double_escape_action = $0; bridge.saveConfig() }
                    )) {
                        ForEach(DoubleEscapeAction.allCases) { act in
                            Text(act.label).tag(act)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 195)
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func subPageRow(icon: String, title: String, summary: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                BadgeIconView(symbol: icon, color: Color(red: 0.78, green: 0.27, blue: 0.70), size: 22)
                Text(title)
                    .foregroundStyle(.primary)
                Spacer()
                Text(summary)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
    }

    private enum BreakSchedulePreset: String, CaseIterable, Identifiable {
        case light = "Light"
        case balanced = "Balanced"
        case intensive = "Intensive"
        case custom = "Custom"

        var id: String { rawValue }

        var pillLabel: String {
            switch self {
            case .light: return "50 · 5"
            case .balanced: return "25 · 5"
            case .intensive: return "20 · 1"
            case .custom: return "Custom"
            }
        }

        var title: String {
            switch self {
            case .light: return "Light"
            case .balanced: return "Balanced"
            case .intensive: return "Intensive"
            case .custom: return "Custom"
            }
        }

        var subtitle: String {
            switch self {
            case .light: return "50m · 5m break"
            case .balanced: return "25m · 5m break"
            case .intensive: return "20m · 1m break"
            case .custom: return ""
            }
        }

        var iconName: String {
            switch self {
            case .light: return "leaf"
            case .balanced: return "timer"
            case .intensive: return "eye"
            case .custom: return "slider.horizontal.3"
            }
        }

        var focusHours: UInt32 { 0 }

        var focusMinutes: UInt32 {
            switch self {
            case .light: return 50
            case .balanced: return 25
            case .intensive: return 20
            case .custom: return 20
            }
        }

        var breakDurationSecs: UInt64 {
            switch self {
            case .light: return 300
            case .balanced: return 300
            case .intensive: return 60
            case .custom: return 60
            }
        }
    }

    private var activeSchedulePreset: BreakSchedulePreset {
        if bridge.config.interval_preset == BreakSchedulePreset.custom.rawValue {
            return .custom
        }
        if let preset = BreakSchedulePreset(rawValue: bridge.config.interval_preset),
           bridge.config.interval_hours == preset.focusHours,
           bridge.config.interval_minutes == preset.focusMinutes,
           bridge.config.break_duration_secs == preset.breakDurationSecs {
            return preset
        }
        if let matched = BreakSchedulePreset.allCases.first(where: { preset in
            preset != .custom &&
            bridge.config.interval_hours == preset.focusHours &&
            bridge.config.interval_minutes == preset.focusMinutes &&
            bridge.config.break_duration_secs == preset.breakDurationSecs
        }) {
            return matched
        }
        return .custom
    }

    private func formatBreakDurationOption(_ secs: Int) -> String {
        if secs == 60 { return "1 minute" }
        if secs > 90 && secs % 60 == 0 { return "\(secs / 60) minutes" }
        return "\(secs) seconds"
    }

    private var customScheduleSubtitle: String {
        let focusPart: String = bridge.config.interval_hours > 0
            ? "\(bridge.config.interval_hours)h \(bridge.config.interval_minutes)m"
            : "\(bridge.config.interval_minutes)m"
        let breakSecs = bridge.config.break_duration_secs
        let breakPart: String = breakSecs >= 60 && breakSecs % 60 == 0
            ? "\(breakSecs / 60)m"
            : "\(breakSecs)s"
        return "\(focusPart) · \(breakPart) break"
    }

    private var presetCardGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.26, green: 0.23, blue: 0.45),
                Color(red: 0.76, green: 0.47, blue: 0.28),
                Color(red: 0.74, green: 0.26, blue: 0.24),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private func schedulePresetCard(_ preset: BreakSchedulePreset) -> some View {
        let selected = activeSchedulePreset == preset
        return Button {
            bridge.config.interval_preset = preset.rawValue
            if preset != .custom {
                bridge.config.interval_hours = preset.focusHours
                bridge.config.interval_minutes = preset.focusMinutes
                bridge.config.break_duration_secs = preset.breakDurationSecs
            }
            bridge.saveConfig()
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(presetCardGradient)
                        .frame(height: 82)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(selected ? Color.accentColor : Color.white.opacity(0.15), lineWidth: selected ? 2.5 : 1)
                        )

                    HStack(spacing: 5) {
                        Image(systemName: preset.iconName)
                            .font(.system(size: 11, weight: .bold))
                        Text(preset.pillLabel)
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(.white.opacity(0.26)))
                }

                Text(preset.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(preset == .custom ? customScheduleSubtitle : preset.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private func enforcementCard(_ mode: BreakEnforcement) -> some View {
        let selected = bridge.config.enforcement == mode
        return Button {
            bridge.config.enforcement = mode
            bridge.saveConfig()
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(presetCardGradient)
                        .frame(height: 82)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(selected ? Color.accentColor : Color.white.opacity(0.15), lineWidth: selected ? 2.5 : 1)
                        )

                    HStack(spacing: 6) {
                        Group {
                            switch mode {
                            case .casual:
                                Image(systemName: "forward.fill")
                            case .balanced:
                                Circle().stroke(.white, lineWidth: 2).frame(width: 12, height: 12)
                            case .hardcore:
                                Image(systemName: "nosign")
                            }
                        }
                        .font(.system(size: 12, weight: .bold))
                        Text("Skip Break")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(.white.opacity(mode == .hardcore ? 0.16 : 0.26)))
                }

                Text(mode.rawValue)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(mode.subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Sub-pages

    private var customizeBreakScreenView: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Mode")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    bridge.startBreak(isLong: false)
                } label: {
                    Label("Show Preview", systemImage: "play.fill")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
            }

            SettingsCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        ForEach(BreakMode.allCases) { mode in
                            let selected = bridge.config.break_mode == mode
                            let modeMedia = bridge.config.customMedia(for: mode)
                            let modeThumb = modeMedia.flatMap { CustomMediaStore.shared.thumbnail(for: $0) }

                            Button {
                                bridge.config.break_mode = mode
                                bridge.saveConfig()
                                if mode == .screen && !ScreenSnapshotService.hasPermission {
                                    ScreenSnapshotService.requestPermission()
                                }
                            } label: {
                                VStack(spacing: 8) {
                                    BreakModeBackdropView(
                                        mode: mode,
                                        wallpaper: previewBlurred,
                                        splitSnapshot: previewUnblurred,
                                        splitProgress: 1.0,
                                        customImage: modeThumb
                                    )
                                    .frame(width: 126, height: 68)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(
                                                selected ? Color.accentColor : Color.white.opacity(0.14),
                                                lineWidth: selected ? 2.5 : 1
                                            )
                                    )

                                    Text(mode.label)
                                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                                        .foregroundStyle(selected ? .primary : .secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)

                    if bridge.config.break_mode == .screen && !ScreenSnapshotService.hasPermission {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Text("Screen uses your current screen. Grant Screen Recording permission for live apps, or it will fall back to your wallpaper.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Open Settings") {
                                ScreenSnapshotService.openScreenRecordingSettings()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(.top, 2)
                    }
                }
            }
            .onAppear {
                loadModePreviewsIfNeeded()
            }

            Text("Backdrop for \(bridge.config.break_mode.label)")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)

            SettingsCard {
                let activeMode = bridge.config.break_mode
                let activeMediaID = bridge.config.mediaID(for: activeMode)
                let columns = [GridItem(.adaptive(minimum: 126, maximum: 126), spacing: 12)]

                LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                    let isDefaultSelected = activeMediaID == nil
                    Button {
                        bridge.config.setMediaID(nil, for: activeMode)
                        bridge.saveConfig()
                    } label: {
                        VStack(spacing: 8) {
                            BreakModeBackdropView(
                                mode: activeMode,
                                wallpaper: previewBlurred,
                                splitSnapshot: previewUnblurred,
                                splitProgress: 1.0
                            )
                            .frame(width: 126, height: 68)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(
                                        isDefaultSelected ? Color.accentColor : Color.white.opacity(0.14),
                                        lineWidth: isDefaultSelected ? 2.5 : 1
                                    )
                            )

                            Text("Default")
                                .font(.system(size: 12, weight: isDefaultSelected ? .semibold : .regular))
                                .foregroundStyle(isDefaultSelected ? .primary : .secondary)
                        }
                    }
                    .buttonStyle(.plain)

                    ForEach(bridge.config.custom_media_items) { item in
                        let selected = activeMediaID == item.id
                        let isHovered = hoveredMediaID == item.id

                        VStack(spacing: 8) {
                            ZStack(alignment: .topTrailing) {
                                Button {
                                    bridge.config.setMediaID(item.id, for: activeMode)
                                    bridge.saveConfig()
                                } label: {
                                    ZStack(alignment: .bottomLeading) {
                                        if let thumb = CustomMediaStore.shared.thumbnail(for: item) {
                                            Image(nsImage: thumb)
                                                .resizable()
                                                .aspectRatio(contentMode: .fill)
                                                .frame(width: 126, height: 68)
                                                .clipped()
                                        } else {
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .fill(Color.white.opacity(0.08))
                                                .frame(width: 126, height: 68)
                                                .overlay(
                                                    Image(systemName: item.kind == .video ? "video" : "photo")
                                                        .foregroundStyle(.secondary)
                                                )
                                        }

                                        if item.kind == .video {
                                            Image(systemName: "play.fill")
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(.white)
                                                .padding(5)
                                                .background(.black.opacity(0.55), in: Circle())
                                                .padding(6)
                                        }
                                    }
                                    .frame(width: 126, height: 68)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(
                                                selected ? Color.accentColor : Color.white.opacity(0.14),
                                                lineWidth: selected ? 2.5 : 1
                                            )
                                    )
                                }
                                .buttonStyle(.plain)

                                if isHovered {
                                    Button {
                                        deleteCustomMedia(item)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(.white)
                                            .frame(width: 18, height: 18)
                                            .background(.black.opacity(0.72), in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .padding(5)
                                    .help("Remove \(item.name)")
                                }
                            }
                            .onHover { hovering in
                                hoveredMediaID = hovering ? item.id : (hoveredMediaID == item.id ? nil : hoveredMediaID)
                            }
                            .contextMenu {
                                Button("Remove", role: .destructive) {
                                    deleteCustomMedia(item)
                                }
                            }

                            Text(item.name)
                                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                                .foregroundStyle(selected ? .primary : .secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(width: 126)
                        }
                    }

                    Button {
                        pickCustomMedia()
                    } label: {
                        VStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.white.opacity(0.04))
                                .frame(width: 126, height: 68)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(
                                            Color.white.opacity(0.22),
                                            style: StrokeStyle(lineWidth: 1, dash: [5, 4])
                                        )
                                )
                                .overlay(
                                    Image(systemName: "plus")
                                        .font(.system(size: 18, weight: .medium))
                                        .foregroundStyle(.secondary)
                                )

                            Text("Add")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 4)
            }

            Text("Message & Display")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)

            SettingsCard {
                HStack {
                    Text("Headline")
                    Spacer()
                    TextField("Rest your eyes", text: Binding(
                        get: { bridge.config.break_headline },
                        set: { bridge.config.break_headline = $0; bridge.saveConfig() }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 300)
                }
                .padding(.vertical, 4)

                Divider().padding(.vertical, 4)

                HStack {
                    Text("Subtext")
                    Spacer()
                    TextField("Look at something 20 feet away...", text: Binding(
                        get: { bridge.config.break_subtext },
                        set: { bridge.config.break_subtext = $0; bridge.saveConfig() }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 300)
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var activeBreakModeSummary: String {
        let mode = bridge.config.break_mode
        if let item = bridge.config.customMedia(for: mode) {
            return "\(mode.label) • \(item.name)"
        }
        return "\(mode.label) • Default"
    }

    private func pickCustomMedia() {
        let panel = NSOpenPanel()
        panel.title = "Choose Image or Video"
        panel.allowedContentTypes = CustomMediaStore.allowedContentTypes
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true

        guard panel.runModal() == .OK else { return }
        var lastAdded: CustomMediaItem?
        for url in panel.urls {
            if let item = CustomMediaStore.shared.importMedia(from: url) {
                bridge.config.custom_media_items.append(item)
                lastAdded = item
            }
        }
        if let lastAdded {
            bridge.config.setMediaID(lastAdded.id, for: bridge.config.break_mode)
            bridge.saveConfig()
        }
    }

    private func deleteCustomMedia(_ item: CustomMediaItem) {
        CustomMediaStore.shared.deleteMedia(item: item)
        bridge.config.custom_media_items.removeAll { $0.id == item.id }
        if bridge.config.frosted_media_id == item.id {
            bridge.config.frosted_media_id = nil
        }
        if bridge.config.screen_media_id == item.id {
            bridge.config.screen_media_id = nil
        }
        bridge.saveConfig()
    }

    private func loadModePreviewsIfNeeded() {
        LeatherTextureService.shared.prewarm()
        if let cached = WallpaperBackdropService.shared.cachedBlurredWallpaper(for: nil) {
            previewBlurred = cached
        }
        if let cachedUnblurred = WallpaperBackdropService.shared.cachedUnblurredWallpaper(for: nil, maxPixelSize: 400) {
            previewUnblurred = cachedUnblurred
        }
        if previewBlurred == nil || previewUnblurred == nil {
            DispatchQueue.global(qos: .userInitiated).async {
                Task { @MainActor in
                    if previewBlurred == nil {
                        previewBlurred = WallpaperBackdropService.shared.blurredWallpaper(for: nil)
                    }
                    if previewUnblurred == nil {
                        previewUnblurred = WallpaperBackdropService.shared.unblurredWallpaper(for: nil, maxPixelSize: 400)
                    }
                }
            }
        }
    }

    private var longBreaksView: some View {
        SettingsCard {
            Toggle("Enable long breaks", isOn: Binding(
                get: { bridge.config.long_break_enabled },
                set: { bridge.config.long_break_enabled = $0; bridge.saveConfig() }
            ))
            .toggleStyle(.switch)
            .padding(.vertical, 4)

            Divider().padding(.vertical, 6)

            HStack {
                Text("Trigger a long break every")
                Spacer()
                Stepper("\(bridge.config.long_break_threshold) breaks", value: Binding(
                    get: { Int(bridge.config.long_break_threshold) },
                    set: { bridge.config.long_break_threshold = UInt32($0); bridge.saveConfig() }
                ), in: 2...12)
                .fixedSize()
            }
            .padding(.vertical, 4)

            Divider().padding(.vertical, 6)

            HStack {
                Text("Long break duration")
                Spacer()
                Stepper("\(bridge.config.long_break_minutes) minutes", value: Binding(
                    get: { Int(bridge.config.long_break_minutes) },
                    set: { bridge.config.long_break_minutes = UInt32($0); bridge.saveConfig() }
                ), in: 1...30)
                .fixedSize()
            }
            .padding(.vertical, 4)
        }
    }

    private var officeHoursView: some View {
        let dayNames = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        return SettingsCard {
            Toggle("Only show breaks during office hours", isOn: Binding(
                get: { bridge.config.office_hours_enabled },
                set: { bridge.config.office_hours_enabled = $0; bridge.saveConfig() }
            ))
            .toggleStyle(.switch)
            .padding(.vertical, 4)

            Divider().padding(.vertical, 6)

            HStack {
                Text("Start time")
                Spacer()
                Stepper(String(format: "%02d h", bridge.config.office_start_hour), value: Binding(
                    get: { Int(bridge.config.office_start_hour) },
                    set: { bridge.config.office_start_hour = UInt8($0); bridge.saveConfig() }
                ), in: 0...23).fixedSize()
                Stepper(String(format: "%02d m", bridge.config.office_start_min), value: Binding(
                    get: { Int(bridge.config.office_start_min) },
                    set: { bridge.config.office_start_min = UInt8($0); bridge.saveConfig() }
                ), in: 0...59, step: 5).fixedSize()
            }
            .padding(.vertical, 4)

            Divider().padding(.vertical, 6)

            HStack {
                Text("End time")
                Spacer()
                Stepper(String(format: "%02d h", bridge.config.office_end_hour), value: Binding(
                    get: { Int(bridge.config.office_end_hour) },
                    set: { bridge.config.office_end_hour = UInt8($0); bridge.saveConfig() }
                ), in: 0...23).fixedSize()
                Stepper(String(format: "%02d m", bridge.config.office_end_min), value: Binding(
                    get: { Int(bridge.config.office_end_min) },
                    set: { bridge.config.office_end_min = UInt8($0); bridge.saveConfig() }
                ), in: 0...59, step: 5).fixedSize()
            }
            .padding(.vertical, 4)

            Divider().padding(.vertical, 6)

            HStack {
                Text("Active days")
                Spacer()
                ForEach(0..<7, id: \.self) { idx in
                    let active = bridge.config.office_days[idx]
                    Button(dayNames[idx]) {
                        bridge.config.office_days[idx].toggle()
                        bridge.saveConfig()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(active ? .accentColor : .gray.opacity(0.3))
                    .controlSize(.small)
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - Other Sidebar Views

    private var generalView: some View {
        SettingsCard {
            Toggle("Launch LookCraft at login", isOn: Binding(
                get: { bridge.config.launch_at_login },
                set: { bridge.setLaunchAtLogin($0) }
            ))
            .toggleStyle(.switch)
            .padding(.vertical, 4)

            Divider().padding(.vertical, 6)

            Toggle("Show countdown timer in Menu Bar", isOn: Binding(
                get: { bridge.config.show_timer_in_menu_bar },
                set: { bridge.config.show_timer_in_menu_bar = $0; bridge.saveConfig() }
            ))
            .toggleStyle(.switch)
            .padding(.vertical, 4)

            Divider().padding(.vertical, 6)

            Toggle("Start minimized to Menu Bar", isOn: Binding(
                get: { bridge.config.start_hidden },
                set: { bridge.config.start_hidden = $0; bridge.saveConfig() }
            ))
            .toggleStyle(.switch)
            .padding(.vertical, 4)
        }
    }

    private var smartPauseView: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsCard {
                Toggle("Smart Pause when idle or away", isOn: Binding(
                    get: { bridge.config.smart_pause_enabled },
                    set: { bridge.config.smart_pause_enabled = $0; bridge.saveConfig() }
                ))
                .toggleStyle(.switch)
                .padding(.vertical, 4)

                Divider().padding(.vertical, 6)

                HStack {
                    Text("Idle pause threshold")
                    Spacer()
                    Stepper("\(bridge.config.idle_pause_threshold_secs)s", value: Binding(
                        get: { Int(bridge.config.idle_pause_threshold_secs) },
                        set: { bridge.config.idle_pause_threshold_secs = UInt64($0); bridge.saveConfig() }
                    ), in: 30...600, step: 30)
                    .fixedSize()
                }
                .padding(.vertical, 4)

                Divider().padding(.vertical, 6)

                Toggle("Pause automatically during video calls & meetings", isOn: Binding(
                    get: { bridge.config.pause_on_meetings },
                    set: { bridge.config.pause_on_meetings = $0; bridge.saveConfig() }
                ))
                .toggleStyle(.switch)
                .padding(.vertical, 4)
            }

            SettingsCard {
                HStack {
                    Text("Live status")
                    Spacer()
                    Text("Idle: \(bridge.idleSecs)s · Meeting: \(bridge.activeMeeting ?? "None")")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var wellnessView: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsCard {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Custom Reminders")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("Create up to 5 personal reminders (\(bridge.config.custom_reminders.count)/5)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        isCreatingReminder = true
                        editingReminder = CustomReminder.makeNew()
                    } label: {
                        Label("Create New", systemImage: "plus")
                    }
                    .disabled(bridge.config.custom_reminders.count >= 5)
                }
                .padding(.vertical, 4)

                if !bridge.config.custom_reminders.isEmpty {
                    Divider().padding(.vertical, 6)
                    ForEach(Array(bridge.config.custom_reminders.enumerated()), id: \.element.id) { idx, reminder in
                        HStack(spacing: 10) {
                            Image(systemName: reminder.icon)
                                .font(.system(size: 14, weight: .semibold))
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(Color.white.opacity(0.10)))

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(reminder.title)
                                        .font(.system(size: 13, weight: .medium))
                                    if reminder.stay_until_dismissed {
                                        Text("Interactive")
                                            .font(.system(size: 10, weight: .semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(Capsule().fill(Color.green.opacity(0.22)))
                                            .foregroundStyle(Color.green)
                                    }
                                }
                                Text("Every \(reminder.interval_mins) min · \(reminder.size.label) · \(reminder.sound)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Toggle("", isOn: Binding(
                                get: { reminder.enabled },
                                set: { newVal in
                                    bridge.config.custom_reminders[idx].enabled = newVal
                                    bridge.saveConfig()
                                }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)

                            Button {
                                isCreatingReminder = false
                                editingReminder = reminder
                            } label: {
                                Image(systemName: "pencil")
                            }
                            .buttonStyle(.borderless)
                            .help("Edit reminder")

                            Button(role: .destructive) {
                                bridge.config.custom_reminders.removeAll { $0.id == reminder.id }
                                bridge.saveConfig()
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .help("Delete reminder")
                        }
                        .padding(.vertical, 4)

                        if idx < bridge.config.custom_reminders.count - 1 {
                            Divider().padding(.vertical, 4)
                        }
                    }
                }
            }

            SettingsCard {
                HStack {
                    Text("Ripple the screen when reminders appear")
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { bridge.config.ripple_on_reminder },
                        set: { bridge.config.ripple_on_reminder = $0; bridge.saveConfig() }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
                .padding(.vertical, 4)

                Divider().padding(.vertical, 6)

                HStack {
                    Text("Combine reminders due at the same time")
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { bridge.config.combine_due_reminders },
                        set: { bridge.config.combine_due_reminders = $0; bridge.saveConfig() }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
                .padding(.vertical, 4)

                Divider().padding(.vertical, 6)

                HStack {
                    Text("Reset timers after break")
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { bridge.config.reset_wellness_timers_after_break },
                        set: { bridge.config.reset_wellness_timers_after_break = $0; bridge.saveConfig() }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                }
                .padding(.vertical, 4)

                Divider().padding(.vertical, 6)

                HStack {
                    Spacer()
                    Button("Test Reminder") {
                        let sample = WellnessReminderItem(
                            reminderId: "preview-\(UUID().uuidString)",
                            title: bridge.config.custom_reminders.first?.title ?? "Drink water",
                            icon: bridge.config.custom_reminders.first?.icon ?? "drop.fill",
                            size: bridge.config.custom_reminders.first?.size ?? .medium,
                            sound: bridge.config.custom_reminders.first?.sound ?? "Tink",
                            stayUntilDismissed: bridge.config.custom_reminders.first?.stay_until_dismissed ?? false
                        )
                        WellnessReminderHUDController.shared.enqueue([sample], config: bridge.config)
                    }
                }
            }
        }
        .sheet(item: $editingReminder) { draft in
            CustomReminderEditorSheet(
                initial: draft,
                isNew: isCreatingReminder,
                onCancel: { editingReminder = nil },
                onSave: { saved in
                    if let idx = bridge.config.custom_reminders.firstIndex(where: { $0.id == saved.id }) {
                        bridge.config.custom_reminders[idx] = saved
                    } else if bridge.config.custom_reminders.count < 5 {
                        bridge.config.custom_reminders.append(saved)
                    }
                    bridge.saveConfig()
                    editingReminder = nil
                }
            )
        }
    }

    private var alertsView: some View {
        SettingsCard {
            Toggle("Show floating pre-break HUD before break", isOn: Binding(
                get: { bridge.config.pre_break_nudge_enabled },
                set: { bridge.config.pre_break_nudge_enabled = $0; bridge.saveConfig() }
            ))
            .toggleStyle(.switch)
            .padding(.vertical, 4)

            Divider().padding(.vertical, 6)

            HStack {
                Text("Lead time before break")
                Spacer()
                Picker("", selection: Binding(
                    get: { bridge.config.pre_break_nudge_secs },
                    set: { bridge.config.pre_break_nudge_secs = $0; bridge.saveConfig() }
                )) {
                    Text("10 seconds").tag(UInt64(10))
                    Text("30 seconds").tag(UInt64(30))
                    Text("1 minute").tag(UInt64(60))
                    Text("2 minutes").tag(UInt64(120))
                    Text("3 minutes").tag(UInt64(180))
                    Text("5 minutes").tag(UInt64(300))
                }
                .labelsHidden()
                .frame(width: 140)
            }
            .padding(.vertical, 4)

            Divider().padding(.vertical, 6)

            HStack {
                Spacer()
                Button("Test Nudge HUD") {
                    bridge.previewNudgeHUD()
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var soundsView: some View {
        let soundOptions = ["Glass", "Tink", "Submarine", "Ping", "Pop", "Hero"]
        return SettingsCard {
            Toggle("Play gentle chime on break start and end", isOn: Binding(
                get: { bridge.config.sounds_enabled },
                set: { bridge.config.sounds_enabled = $0; bridge.saveConfig() }
            ))
            .toggleStyle(.switch)
            .padding(.vertical, 4)

            Divider().padding(.vertical, 6)

            HStack {
                Text("Break start sound")
                Spacer()
                Picker("", selection: Binding(
                    get: { bridge.config.break_start_sound },
                    set: { bridge.config.break_start_sound = $0; bridge.saveConfig() }
                )) {
                    ForEach(soundOptions, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .frame(width: 130)
                Button("Preview") { SystemServices.playSound(named: bridge.config.break_start_sound) }
            }
            .padding(.vertical, 4)

            Divider().padding(.vertical, 6)

            HStack {
                Text("Break end sound")
                Spacer()
                Picker("", selection: Binding(
                    get: { bridge.config.break_end_sound },
                    set: { bridge.config.break_end_sound = $0; bridge.saveConfig() }
                )) {
                    ForEach(soundOptions, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .frame(width: 130)
                Button("Preview") { SystemServices.playSound(named: bridge.config.break_end_sound) }
            }
            .padding(.vertical, 4)
        }
    }

    private var shortcutsView: some View {
        SettingsCard {
            HStack {
                Text("Double-tap Escape on break screen")
                Spacer()
                Text(bridge.config.double_escape_action.label)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
    }

    private var aboutView: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    if let appIcon = NSApp.applicationIconImage {
                        Image(nsImage: appIcon)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("LookCraft — Rust Core + SwiftUI")
                            .font(.system(size: 16, weight: .semibold))
                        Text("Native macOS eye-break & wellness companion powered by a cross-platform Rust engine and Apple Liquid Glass UI.")
                            .foregroundStyle(.secondary)
                    }
                }
                Divider().padding(.vertical, 4)
                Text("Config: ~/Library/Application Support/LookCraft/config.json")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
    }

    private func placeholderCard(title: String, description: String) -> some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.system(size: 15, weight: .semibold))
                Text(description).foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
    }
}

private struct CustomReminderEditorSheet: View {
    @State private var reminder: CustomReminder
    let isNew: Bool
    let onCancel: () -> Void
    let onSave: (CustomReminder) -> Void

    private let iconOptions = [
        "drop.fill", "figure.stand", "lungs.fill", "cup.and.saucer.fill",
        "eye", "heart.fill", "leaf.fill", "sun.max.fill",
        "figure.walk", "bolt.heart.fill", "hand.raised.fill", "sparkles"
    ]

    private let soundOptions = [
        "None", "Glass", "Tink", "Submarine", "Ping", "Pop",
        "Hero", "Purr", "Bottle", "Frog", "Funk", "Sosumi"
    ]

    init(
        initial: CustomReminder,
        isNew: Bool,
        onCancel: @escaping () -> Void,
        onSave: @escaping (CustomReminder) -> Void
    ) {
        _reminder = State(initialValue: initial)
        self.isNew = isNew
        self.onCancel = onCancel
        self.onSave = onSave
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isNew ? "New Custom Reminder" : "Edit Custom Reminder")
                .font(.system(size: 16, weight: .semibold))

            TextField("Title (e.g. Drink water)", text: $reminder.title)
                .textFieldStyle(.roundedBorder)

            VStack(alignment: .leading, spacing: 6) {
                Text("Icon")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                    ForEach(iconOptions, id: \.self) { symbol in
                        Button {
                            reminder.icon = symbol
                        } label: {
                            Image(systemName: symbol)
                                .font(.system(size: 15, weight: .semibold))
                                .frame(width: 34, height: 34)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(reminder.icon == symbol ? Color.accentColor.opacity(0.32) : Color.white.opacity(0.08))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(reminder.icon == symbol ? Color.accentColor : Color.clear, lineWidth: 1.5)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack {
                Text("Size")
                Spacer()
                Picker("", selection: $reminder.size) {
                    ForEach(ReminderSize.allCases) { s in
                        Text(s.label).tag(s)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 210)
            }

            HStack {
                Text("Interval")
                Spacer()
                Stepper("Every \(reminder.interval_mins) min", value: Binding(
                    get: { Int(reminder.interval_mins) },
                    set: { reminder.interval_mins = UInt32($0) }
                ), in: 1...180)
                .fixedSize()
            }

            HStack {
                Text("Sound")
                Spacer()
                Picker("", selection: $reminder.sound) {
                    ForEach(soundOptions, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden()
                .frame(width: 140)
                Button("Preview") {
                    if reminder.sound != "None" {
                        SystemServices.playSound(named: reminder.sound)
                    }
                }
                .disabled(reminder.sound == "None")
            }

            Toggle("Stay on screen until ticked off", isOn: $reminder.stay_until_dismissed)
                .toggleStyle(.switch)

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    let trimmed = reminder.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        reminder.title = trimmed
                        onSave(reminder)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(reminder.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 390)
        .preferredColorScheme(.dark)
    }
}

private extension Comparable {
    func clamped(to limits: ClosedRange<Self>) -> Self {
        min(max(self, limits.lowerBound), limits.upperBound)
    }
}
