import Combine
import Foundation
import SwiftUI

enum BreakStyle: String, Codable, CaseIterable, Identifiable {
    case fullscreen = "Fullscreen"
    case splitScreen = "SplitScreen"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fullscreen: return "Fullscreen"
        case .splitScreen: return "Split the screen"
        }
    }
}

enum BreakMode: String, Codable, CaseIterable, Identifiable {
    case frosted = "Frosted"
    case screen = "Screen"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .frosted: return "Frosted"
        case .screen: return "Screen"
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        switch raw {
        case "Screen", "Split":
            self = .screen
        default:
            self = .frosted
        }
    }
}

enum CustomMediaKind: String, Codable, Equatable {
    case image = "Image"
    case video = "Video"
}

struct CustomMediaItem: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var filename: String
    var kind: CustomMediaKind
}

enum BreakEnforcement: String, Codable, CaseIterable, Identifiable {
    case casual = "Casual"
    case balanced = "Balanced"
    case hardcore = "Hardcore"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .casual: return "Skip anytime"
        case .balanced: return "Skip after a pause"
        case .hardcore: return "No skips allowed"
        }
    }
}

enum DoubleEscapeAction: String, Codable, CaseIterable, Identifiable {
    case snooze5Min = "Snooze5Min"
    case skipBreak = "SkipBreak"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .snooze5Min: return "Snooze for 5 minutes"
        case .skipBreak: return "Skip break"
        }
    }
}

enum ReminderSize: String, Codable, CaseIterable, Identifiable {
    case small = "Small"
    case medium = "Medium"
    case large = "Large"

    var id: String { rawValue }
    var label: String { rawValue }
}

struct CustomReminder: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var icon: String
    var size: ReminderSize
    var interval_mins: UInt32
    var sound: String
    var stay_until_dismissed: Bool
    var enabled: Bool

    static func makeNew() -> CustomReminder {
        CustomReminder(
            id: UUID().uuidString,
            title: "Drink water",
            icon: "drop.fill",
            size: .medium,
            interval_mins: 30,
            sound: "Tink",
            stay_until_dismissed: false,
            enabled: true
        )
    }
}

struct CoreConfig: Codable, Equatable {
    var launch_at_login: Bool
    var show_timer_in_menu_bar: Bool
    var start_hidden: Bool

    var interval_preset: String
    var interval_hours: UInt32
    var interval_minutes: UInt32
    var break_duration_secs: UInt64
    var long_break_enabled: Bool
    var long_break_threshold: UInt32
    var long_break_minutes: UInt32

    var break_style: BreakStyle
    var break_mode: BreakMode
    var custom_media_items: [CustomMediaItem]
    var frosted_media_id: String?
    var screen_media_id: String?
    var break_headline: String

    func mediaID(for mode: BreakMode) -> String? {
        switch mode {
        case .frosted: return frosted_media_id
        case .screen: return screen_media_id
        }
    }

    mutating func setMediaID(_ id: String?, for mode: BreakMode) {
        switch mode {
        case .frosted: frosted_media_id = id
        case .screen: screen_media_id = id
        }
    }

    func customMedia(for mode: BreakMode) -> CustomMediaItem? {
        guard let id = mediaID(for: mode) else { return nil }
        return custom_media_items.first(where: { $0.id == id })
    }
    var break_subtext: String
    var show_progress_bar: Bool

    var office_hours_enabled: Bool
    var office_start_hour: UInt8
    var office_start_min: UInt8
    var office_end_hour: UInt8
    var office_end_min: UInt8
    var office_days: [Bool]

    var enforcement: BreakEnforcement
    var balanced_skip_delay_secs: UInt64
    var snoozes_per_day: UInt32
    var snoozes_used_today: UInt32
    var snooze_date: String
    var double_escape_action: DoubleEscapeAction
    var end_break_early: Bool
    var lock_mac_on_break: Bool

    var smart_pause_enabled: Bool
    var idle_pause_threshold_secs: UInt64
    var pause_on_meetings: Bool

    var blink_reminder_enabled: Bool
    var blink_interval_mins: UInt32
    var posture_reminder_enabled: Bool
    var posture_interval_mins: UInt32
    var custom_reminders: [CustomReminder]
    var reset_wellness_timers_after_break: Bool
    var combine_due_reminders: Bool
    var ripple_on_reminder: Bool

    var pre_break_nudge_enabled: Bool
    var pre_break_nudge_secs: UInt64
    var sounds_enabled: Bool
    var break_start_sound: String
    var break_end_sound: String
}

struct CoreState: Codable, Equatable {
    var mode: String
    var smart_pause_reason: String?
    var paused_until: String?
    var is_long_break: Bool
    var elapsed_secs: Double
    var total_secs: Double
    var remaining_secs: Double
    var formatted_remaining: String
    var completed_breaks: UInt32
    var can_skip_break: Bool
    var balanced_skip_progress: Float
    var can_end_early: Bool
    var snoozes_remaining: UInt32
    var nudge_active: Bool

    var isInBreak: Bool { mode == "break" }
    var isPaused: Bool { mode == "paused" }
    var isStopped: Bool { mode == "stopped" }

    static func == (lhs: CoreState, rhs: CoreState) -> Bool {
        lhs.mode == rhs.mode
            && lhs.smart_pause_reason == rhs.smart_pause_reason
            && lhs.paused_until == rhs.paused_until
            && lhs.is_long_break == rhs.is_long_break
            && lhs.formatted_remaining == rhs.formatted_remaining
            && lhs.completed_breaks == rhs.completed_breaks
            && lhs.can_skip_break == rhs.can_skip_break
            && lhs.balanced_skip_progress == rhs.balanced_skip_progress
            && lhs.can_end_early == rhs.can_end_early
            && lhs.snoozes_remaining == rhs.snoozes_remaining
            && lhs.nudge_active == rhs.nudge_active
            && (!lhs.nudge_active || Int(lhs.remaining_secs.rounded(.up)) == Int(rhs.remaining_secs.rounded(.up)))
    }
}

struct StatsSnapshot: Codable {
    var selected_date: String
    var is_today: Bool
    var available_dates: [String]
    var active_screen_secs: Double
    var break_secs: Double
    var breaks_completed: UInt32
    var breaks_skipped: UInt32
    var breaks_snoozed: UInt32
    var score: UInt32?
    var outer_ring_progress: Float
    var inner_ring_progress: Float
    var has_enough_data: Bool
    var status_message: String
}

private struct FfiEvent: Codable {
    var type: String
    var secs_remaining: UInt64?
    var is_long: Bool?
    var skipped: Bool?
    var id: String?
    var kind: String?
    var title: String?
    var icon: String?
    var size: String?
    var sound: String?
    var stay_until_dismissed: Bool?
}

@MainActor
final class CoreBridge: ObservableObject {
    private var handle: OpaquePointer
    private var tickTimer: Timer?
    private var lastSystemPoll = Date.distantPast

    @Published var config: CoreConfig
    @Published var state: CoreState
    @Published var stats: StatsSnapshot
    @Published var selectedStatsDate: String? = nil
    @Published var idleSecs: UInt64 = 0
    @Published var activeMeeting: String? = nil

    init() {
        self.handle = lookcraft_core_new()
        let initialConfig = Self.readConfig(handle: handle)
        self.config = initialConfig
        self.state = Self.readState(handle: handle)
        self.stats = Self.readStats(handle: handle, date: nil)

        // Sync Launch at Login with actual system status
        self.config.launch_at_login = SystemServices.isLaunchAtLoginEnabled()
        SystemServices.requestNotificationPermission()
        WallpaperBackdropService.shared.prewarmAllScreens()
        LeatherTextureService.shared.prewarm()

        self.tickTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
    }

    deinit {
        tickTimer?.invalidate()
        lookcraft_core_free(handle)
    }

    func saveConfig() {
        guard let data = try? JSONEncoder().encode(config),
              let json = String(data: data, encoding: .utf8)
        else { return }
        json.withCString { ptr in
            _ = lookcraft_core_update_config_json(handle, ptr)
        }
        refreshState()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        config.launch_at_login = enabled
        SystemServices.setLaunchAtLogin(enabled)
        saveConfig()
    }

    func tick() {
        let now = Date()
        let shouldPollSystem = now.timeIntervalSince(lastSystemPoll) >= 5.0
        if shouldPollSystem {
            lastSystemPoll = now
            idleSecs = SystemServices.queryIdleSeconds()
            activeMeeting = SystemServices.detectActiveMeeting()
        }

        let eventsJson: String
        if let meeting = activeMeeting {
            eventsJson = meeting.withCString { ptr in
                Self.takeString(lookcraft_core_tick(handle, idleSecs, ptr))
            }
        } else {
            eventsJson = Self.takeString(lookcraft_core_tick(handle, idleSecs, nil))
        }

        refreshState()
        if shouldPollSystem {
            refreshStats()
        }
        handleEvents(json: eventsJson)

        if PreBreakNudgeController.shared.shouldAutoHideOnInactive && !state.nudge_active {
            PreBreakNudgeController.shared.hide()
        }
    }

    func postponeWork(minutes: UInt64) {
        lookcraft_core_postpone_work(handle, minutes * 60)
        PreBreakNudgeController.shared.hide()
        refreshState()
    }

    func previewNudgeHUD() {
        PreBreakNudgeController.shared.show(bridge: self, preview: true)
    }

    func startBreak(isLong: Bool) {
        let json = Self.takeString(lookcraft_core_start_break(handle, isLong))
        refreshState()
        refreshStats()
        handleEvents(json: json)
    }

    func skipBreak() {
        let json = Self.takeString(lookcraft_core_skip_break(handle))
        refreshState()
        refreshStats()
        handleEvents(json: json)
    }

    func endBreakEarly() {
        let json = Self.takeString(lookcraft_core_end_break_early(handle))
        refreshState()
        refreshStats()
        handleEvents(json: json)
    }

    func snoozeBreak(minutes: UInt64) {
        let json = Self.takeString(lookcraft_core_snooze_break(handle, minutes))
        config = Self.readConfig(handle: handle)
        refreshState()
        refreshStats()
        handleEvents(json: json)
    }

    func registerEscapePress() {
        let json = Self.takeString(lookcraft_core_register_escape(handle))
        config = Self.readConfig(handle: handle)
        refreshState()
        handleEvents(json: json)
    }

    func togglePause() {
        lookcraft_core_toggle_pause(handle)
        refreshState()
    }

    func pauseForMinutes(_ mins: UInt64) {
        lookcraft_core_pause_for_minutes(handle, mins)
        refreshState()
    }

    func resetTimer() {
        lookcraft_core_reset_timer(handle)
        refreshState()
    }

    func stopLookCraft() {
        PreBreakNudgeController.shared.hide()
        BreakOverlayController.shared.hide()
        lookcraft_core_stop(handle)
        refreshState()
        refreshStats()
    }

    func startLookCraft() {
        lookcraft_core_start(handle)
        refreshState()
        refreshStats()
    }

    func selectStatsDate(_ date: String?) {
        selectedStatsDate = date
        refreshStats()
    }

    func refreshStats() {
        stats = Self.readStats(handle: handle, date: selectedStatsDate)
    }

    var menuBarTitle: String {
        if state.isStopped || !config.show_timer_in_menu_bar { return "" }
        let minutesRemaining = "\(max(1, Int(state.remaining_secs) / 60))m"
        switch state.mode {
        case "working": return minutesRemaining
        case "break": return "Break \(state.formatted_remaining)"
        case "paused": return "Paused"
        case "smart_paused": return "Smart Paused"
        case "outside_office_hours": return "Off Hours"
        default: return minutesRemaining
        }
    }

    var statusLine: String {
        switch state.mode {
        case "stopped":
            return "LookCraft is stopped"
        case "working":
            return "Next break in \(state.formatted_remaining)"
        case "break":
            return state.is_long_break
                ? "Long break (\(state.formatted_remaining))"
                : "Eye break (\(state.formatted_remaining))"
        case "paused":
            if let until = state.paused_until {
                return "Paused until \(until)"
            }
            return "Paused"
        case "smart_paused":
            return "Smart Paused (\(state.smart_pause_reason ?? "Active"))"
        case "outside_office_hours":
            return "Outside Office Hours"
        default:
            return "Working"
        }
    }

    private func refreshState() {
        let next = Self.readState(handle: handle)
        if next != state {
            state = next
        }
    }

    private func handleEvents(json: String) {
        guard let data = json.data(using: .utf8),
              let events = try? JSONDecoder().decode([FfiEvent].self, from: data)
        else { return }

        var pendingWellnessReminders: [WellnessReminderItem] = []

        for ev in events {
            switch ev.type {
            case "PreBreakNudge":
                PreBreakNudgeController.shared.show(bridge: self, preview: false)
                if config.sounds_enabled {
                    SystemServices.playSound(named: "Tink")
                }
            case "BreakStarted":
                PreBreakNudgeController.shared.hide()
                WellnessReminderHUDController.shared.hideForBreak()
                BreakOverlayController.shared.show(bridge: self)
                if config.sounds_enabled {
                    SystemServices.playSound(named: config.break_start_sound)
                }
                if config.lock_mac_on_break {
                    SystemServices.lockScreen()
                }
            case "BreakEnded":
                BreakOverlayController.shared.hide()
                WellnessReminderHUDController.shared.restoreAfterBreak()
                if config.sounds_enabled {
                    SystemServices.playSound(named: config.break_end_sound)
                }
            case "WellnessReminder":
                let size = ReminderSize(rawValue: ev.size ?? "Medium") ?? .medium
                pendingWellnessReminders.append(
                    WellnessReminderItem(
                        reminderId: ev.id ?? UUID().uuidString,
                        title: ev.title ?? "Wellness Reminder",
                        icon: ev.icon ?? "heart.fill",
                        size: size,
                        sound: ev.sound ?? "Tink",
                        stayUntilDismissed: ev.stay_until_dismissed ?? false
                    )
                )
            default:
                break
            }
        }

        if !pendingWellnessReminders.isEmpty {
            WellnessReminderHUDController.shared.enqueue(pendingWellnessReminders, config: config)
        }
    }

    private static func takeString(_ ptr: UnsafeMutablePointer<CChar>?) -> String {
        guard let ptr else { return "" }
        defer { lookcraft_free_string(ptr) }
        return String(cString: ptr)
    }

    private static func readState(handle: OpaquePointer) -> CoreState {
        let json = takeString(lookcraft_core_get_state_json(handle))
        if let data = json.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(CoreState.self, from: data)
        {
            return decoded
        }
        return CoreState(
            mode: "working",
            smart_pause_reason: nil,
            paused_until: nil,
            is_long_break: false,
            elapsed_secs: 0,
            total_secs: 45,
            remaining_secs: 1500,
            formatted_remaining: "25:00",
            completed_breaks: 0,
            can_skip_break: false,
            balanced_skip_progress: 0,
            can_end_early: false,
            snoozes_remaining: 3,
            nudge_active: false
        )
    }

    private static func readConfig(handle: OpaquePointer) -> CoreConfig {
        let json = takeString(lookcraft_core_get_config_json(handle))
        let data = json.data(using: .utf8)!
        return try! JSONDecoder().decode(CoreConfig.self, from: data)
    }

    private static func readStats(handle: OpaquePointer, date: String?) -> StatsSnapshot {
        let json: String
        if let date {
            json = date.withCString { ptr in
                takeString(lookcraft_core_get_stats_json(handle, ptr))
            }
        } else {
            json = takeString(lookcraft_core_get_stats_json(handle, nil))
        }
        if let data = json.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(StatsSnapshot.self, from: data)
        {
            return decoded
        }
        return StatsSnapshot(
            selected_date: "",
            is_today: true,
            available_dates: [],
            active_screen_secs: 0,
            break_secs: 0,
            breaks_completed: 0,
            breaks_skipped: 0,
            breaks_snoozed: 0,
            score: nil,
            outer_ring_progress: 0,
            inner_ring_progress: 0,
            has_enough_data: false,
            status_message: "Not enough screen time to calculate the score"
        )
    }
}
