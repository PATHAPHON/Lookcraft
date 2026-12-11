import CGTK4
import CLookCraftCore
import Foundation

enum BreakMode: String, Codable, CaseIterable, Identifiable {
    case frosted = "Frosted"
    case screen = "Screen"

    var id: String { rawValue }
    var label: String { rawValue }
}

enum CustomMediaKind: String, Codable {
    case image = "Image"
    case video = "Video"
}

struct CustomMediaItem: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var filename: String
    var kind: CustomMediaKind
}

enum BreakStyle: String, Codable, CaseIterable, Identifiable {
    case fullscreen = "Fullscreen"
    case splitScreen = "SplitScreen"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .fullscreen: return "Fullscreen"
        case .splitScreen: return "Split Screen"
        }
    }
}

enum BreakEnforcement: String, Codable, CaseIterable, Identifiable {
    case casual = "Casual"
    case balanced = "Balanced"
    case hardcore = "Hardcore"

    var id: String { rawValue }
    var label: String { rawValue }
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

final class CoreBridge {
    static let shared = CoreBridge()

    private let handle: OpaquePointer
    private var tickTimerId: guint = 0
    private var lastSystemPoll = Date.distantPast

    var config: CoreConfig
    var state: CoreState
    var stats: StatsSnapshot
    var selectedStatsDate: String? = nil
    var idleSecs: UInt64 = 0
    var activeMeeting: String? = nil

    var onStateChanged: (() -> Void)?

    private init() {
        guard let ptr = lookcraft_core_new() else {
            fatalError("Failed to initialize lookcraft_core")
        }
        self.handle = ptr
        self.config = Self.readConfig(handle: ptr)
        self.state = Self.readState(handle: ptr)
        self.stats = Self.readStats(handle: ptr, date: nil)
    }

    deinit {
        if tickTimerId != 0 {
            g_source_remove(tickTimerId)
        }
        lookcraft_core_free(handle)
    }

    func startLoop() {
        guard tickTimerId == 0 else { return }
        tickTimerId = scheduleRepeatingTimer(intervalMs: 1000) { [weak self] in
            self?.tick()
            return true
        }
    }

    var menuBarTitle: String {
        if state.isStopped { return "" }
        guard config.show_timer_in_menu_bar else { return "" }
        if state.isPaused { return "Paused" }
        if state.mode == "smart_paused" { return "Smart" }
        if state.mode == "outside_office_hours" { return "Off" }
        let mins = max(0, Int(ceil(state.remaining_secs / 60.0)))
        return "\(mins)m"
    }

    func tick() {
        let now = Date()
        if now.timeIntervalSince(lastSystemPoll) >= 2.0 {
            lastSystemPoll = now
            idleSecs = LinuxSystemServices.idleSeconds()
            activeMeeting = LinuxSystemServices.activeMeetingApp()
        }

        let eventsJson: String = if let meeting = activeMeeting {
            meeting.withCString { cStr in
                Self.takeString(lookcraft_core_tick(handle, idleSecs, cStr))
            }
        } else {
            Self.takeString(lookcraft_core_tick(handle, idleSecs, nil))
        }

        handleEvents(json: eventsJson)
        refreshState()
        stats = Self.readStats(handle: handle, date: selectedStatsDate)
        onStateChanged?()
    }

    func saveConfig() {
        guard let data = try? JSONEncoder().encode(config),
              let json = String(data: data, encoding: .utf8)
        else { return }
        _ = json.withCString { lookcraft_core_update_config_json(handle, $0) }
        LinuxSystemServices.setAutostart(enabled: config.launch_at_login)
        refreshState()
        onStateChanged?()
    }

    func startBreak(isLong: Bool) {
        let json = Self.takeString(lookcraft_core_start_break(handle, isLong))
        handleEvents(json: json)
        refreshState()
        onStateChanged?()
    }

    func skipBreak() {
        let json = Self.takeString(lookcraft_core_skip_break(handle))
        handleEvents(json: json)
        refreshState()
        onStateChanged?()
    }

    func endBreakEarly() {
        let json = Self.takeString(lookcraft_core_end_break_early(handle))
        handleEvents(json: json)
        refreshState()
        onStateChanged?()
    }

    func snoozeBreak(minutes: UInt64 = 5) {
        let json = Self.takeString(lookcraft_core_snooze_break(handle, minutes))
        handleEvents(json: json)
        refreshState()
        onStateChanged?()
    }

    func registerEscape() {
        let json = Self.takeString(lookcraft_core_register_escape(handle))
        handleEvents(json: json)
        refreshState()
        onStateChanged?()
    }

    func postponeWork(minutes: UInt64) {
        lookcraft_core_postpone_work(handle, minutes * 60)
        PreBreakNudgeWindowController.shared.hide()
        refreshState()
        onStateChanged?()
    }

    func togglePause() {
        lookcraft_core_toggle_pause(handle)
        refreshState()
        onStateChanged?()
    }

    func pauseForMinutes(_ mins: UInt64) {
        lookcraft_core_pause_for_minutes(handle, mins)
        refreshState()
        onStateChanged?()
    }

    func resetTimer() {
        lookcraft_core_reset_timer(handle)
        PreBreakNudgeWindowController.shared.hide()
        refreshState()
        onStateChanged?()
    }

    func stopLookCraft() {
        lookcraft_core_stop(handle)
        PreBreakNudgeWindowController.shared.hide()
        BreakOverlayWindowController.shared.hide()
        refreshState()
        onStateChanged?()
    }

    func startLookCraft() {
        lookcraft_core_start(handle)
        refreshState()
        onStateChanged?()
    }

    func selectStatsDate(_ date: String?) {
        selectedStatsDate = date
        stats = Self.readStats(handle: handle, date: date)
        onStateChanged?()
    }

    private func refreshState() {
        state = Self.readState(handle: handle)
    }

    private func handleEvents(json: String) {
        guard let data = json.data(using: .utf8),
              let events = try? JSONDecoder().decode([FfiEvent].self, from: data)
        else { return }

        var pendingWellness: [WellnessReminderItem] = []

        for ev in events {
            switch ev.type {
            case "PreBreakNudge":
                PreBreakNudgeWindowController.shared.show(bridge: self, preview: false)
                if config.sounds_enabled {
                    LinuxSystemServices.playSound(named: "Tink")
                }
            case "BreakStarted":
                PreBreakNudgeWindowController.shared.hide()
                WellnessHUDWindowController.shared.hideForBreak()
                BreakOverlayWindowController.shared.show(bridge: self)
                if config.sounds_enabled {
                    LinuxSystemServices.playSound(named: config.break_start_sound)
                }
                if config.lock_mac_on_break {
                    LinuxSystemServices.lockScreen()
                }
            case "BreakEnded":
                BreakOverlayWindowController.shared.hide()
                WellnessHUDWindowController.shared.restoreAfterBreak()
                if config.sounds_enabled {
                    LinuxSystemServices.playSound(named: config.break_end_sound)
                }
            case "WellnessReminder":
                let size = ReminderSize(rawValue: ev.size ?? "Medium") ?? .medium
                pendingWellness.append(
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

        if !pendingWellness.isEmpty {
            WellnessHUDWindowController.shared.enqueue(pendingWellness, config: config)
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
            total_secs: 0,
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
        let data = json.data(using: .utf8) ?? Data()
        return try! JSONDecoder().decode(CoreConfig.self, from: data)
    }

    private static func readStats(handle: OpaquePointer, date: String?) -> StatsSnapshot {
        let json: String = if let date {
            date.withCString { takeString(lookcraft_core_get_stats_json(handle, $0)) }
        } else {
            takeString(lookcraft_core_get_stats_json(handle, nil))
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
            status_message: "Loading..."
        )
    }
}
