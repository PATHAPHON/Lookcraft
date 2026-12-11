import CGTK4
import Foundation

final class SettingsWindowController {
    static let shared = SettingsWindowController()

    private enum Section: String, CaseIterable {
        case general = "General"
        case screenBreaks = "Screen Breaks"
        case officeHours = "Office Hours"
        case enforcement = "Break Enforcement"
        case smartPause = "Smart Pause"
        case wellness = "Wellness Reminders"
        case alerts = "Alerts & Nudges"
        case sounds = "Sounds"
        case about = "About"

        var icon: String {
            switch self {
            case .general: return "emblem-system-symbolic"
            case .screenBreaks: return "video-display-symbolic"
            case .officeHours: return "preferences-system-time-symbolic"
            case .enforcement: return "security-high-symbolic"
            case .smartPause: return "media-playback-pause-symbolic"
            case .wellness: return "emblem-favorite-symbolic"
            case .alerts: return "preferences-system-notifications-symbolic"
            case .sounds: return "audio-speakers-symbolic"
            case .about: return "help-about-symbolic"
            }
        }
    }

    private var window: UnsafeMutablePointer<GtkWindow>?
    private var detailContainer: UnsafeMutablePointer<GtkBox>?
    private var selectedSection: Section = .wellness
    private var sidebarButtons: [Section: UnsafeMutablePointer<GtkWidget>] = [:]
    private weak var bridge: CoreBridge?

    private init() {}

    func show(bridge: CoreBridge) {
        self.bridge = bridge
        if let win = window {
            gtk_window_present(win)
            return
        }

        let winPtr = gtk_window_new()!
        let win = UnsafeMutablePointer<GtkWindow>(OpaquePointer(winPtr))
        gtk_widget_add_css_class(winPtr, "settings-window")
        gtk_window_set_title(win, "LookCraft Settings")
        gtk_window_set_default_size(win, 880, 680)

        let root = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0)!

        // Sidebar
        let sidebar = gtk_box_new(GTK_ORIENTATION_VERTICAL, 4)!
        gtk_widget_add_css_class(sidebar, "settings-sidebar")
        gtk_widget_set_size_request(sidebar, 230, -1)
        gtk_widget_set_margin_top(sidebar, 16)
        gtk_widget_set_margin_bottom(sidebar, 16)
        gtk_widget_set_margin_start(sidebar, 12)
        gtk_widget_set_margin_end(sidebar, 12)

        sidebarButtons.removeAll()
        for sec in Section.allCases {
            let btn = gtk_button_new()!
            gtk_widget_add_css_class(btn, "sidebar-row")
            if sec == selectedSection {
                gtk_widget_add_css_class(btn, "sidebar-row-active")
            }
            let rowBox = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 10)!
            let img = gtk_image_new_from_icon_name(sec.icon)!
            let lbl = gtk_label_new(sec.rawValue)!
            gtk_widget_set_halign(lbl, GTK_ALIGN_START)
            gtk_box_append(UnsafeMutablePointer(OpaquePointer(rowBox)), img)
            gtk_box_append(UnsafeMutablePointer(OpaquePointer(rowBox)), lbl)
            gtk_button_set_child(UnsafeMutablePointer(OpaquePointer(btn)), rowBox)

            connectSignal(btn, signal: "clicked") { [weak self] in
                self?.selectSection(sec)
            }
            gtk_box_append(UnsafeMutablePointer(OpaquePointer(sidebar)), btn)
            sidebarButtons[sec] = btn
        }
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(root)), sidebar)

        // Detail pane with ScrolledWindow
        let scrollPtr = gtk_scrolled_window_new()!
        gtk_widget_set_hexpand(scrollPtr, 1)
        gtk_widget_set_vexpand(scrollPtr, 1)

        let detail = gtk_box_new(GTK_ORIENTATION_VERTICAL, 14)!
        gtk_widget_set_margin_top(detail, 24)
        gtk_widget_set_margin_bottom(detail, 24)
        gtk_widget_set_margin_start(detail, 26)
        gtk_widget_set_margin_end(detail, 26)
        detailContainer = UnsafeMutablePointer<GtkBox>(OpaquePointer(detail))

        gtk_scrolled_window_set_child(OpaquePointer(scrollPtr), detail)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(root)), scrollPtr)

        connectSignal(winPtr, signal: "destroy") { [weak self] in
            self?.window = nil
            self?.detailContainer = nil
            self?.sidebarButtons.removeAll()
        }

        gtk_window_set_child(win, root)
        window = win
        renderDetail()
        gtk_window_present(win)
    }

    private func selectSection(_ section: Section) {
        selectedSection = section
        for (sec, btn) in sidebarButtons {
            if sec == section {
                gtk_widget_add_css_class(btn, "sidebar-row-active")
            } else {
                gtk_widget_remove_css_class(btn, "sidebar-row-active")
            }
        }
        renderDetail()
    }

    private func renderDetail() {
        guard let detail = detailContainer, let bridge else { return }
        while let child = gtk_widget_get_first_child(UnsafeMutablePointer(OpaquePointer(detail))) {
            gtk_box_remove(detail, child)
        }

        let heading = gtk_label_new(selectedSection.rawValue)!
        gtk_widget_set_halign(heading, GTK_ALIGN_START)
        gtk_widget_add_css_class(heading, "nudge-countdown")
        gtk_box_append(detail, heading)

        switch selectedSection {
        case .general:
            let card = makeCard()
            addSwitchRow(to: card, title: "Launch at login", value: bridge.config.launch_at_login) { val in
                bridge.config.launch_at_login = val
                bridge.saveConfig()
            }
            addSwitchRow(to: card, title: "Show timer in menu bar", value: bridge.config.show_timer_in_menu_bar) { val in
                bridge.config.show_timer_in_menu_bar = val
                bridge.saveConfig()
            }
            gtk_box_append(detail, card)

        case .screenBreaks:
            let card = makeCard()
            addSpinRow(to: card, title: "Break interval (minutes)", value: Double(bridge.config.interval_minutes), min: 1, max: 180) { val in
                bridge.config.interval_minutes = UInt32(val)
                bridge.saveConfig()
            }
            addSpinRow(to: card, title: "Break duration (seconds)", value: Double(bridge.config.break_duration_secs), min: 5, max: 600) { val in
                bridge.config.break_duration_secs = UInt64(val)
                bridge.saveConfig()
            }
            addSwitchRow(
                to: card,
                title: "Split Screen break style",
                value: bridge.config.break_style == .splitScreen
            ) { val in
                bridge.config.break_style = val ? .splitScreen : .fullscreen
                bridge.saveConfig()
            }
            addSwitchRow(to: card, title: "Show progress bar", value: bridge.config.show_progress_bar) { val in
                bridge.config.show_progress_bar = val
                bridge.saveConfig()
            }
            gtk_box_append(detail, card)

        case .officeHours:
            let card = makeCard()
            addSwitchRow(to: card, title: "Enable Office Hours", value: bridge.config.office_hours_enabled) { val in
                bridge.config.office_hours_enabled = val
                bridge.saveConfig()
            }
            gtk_box_append(detail, card)

        case .enforcement:
            let card = makeCard()
            addSpinRow(to: card, title: "Balanced skip delay (seconds)", value: Double(bridge.config.balanced_skip_delay_secs), min: 0, max: 60) { val in
                bridge.config.balanced_skip_delay_secs = UInt64(val)
                bridge.saveConfig()
            }
            addSwitchRow(to: card, title: "Allow ending break early (last 10s)", value: bridge.config.end_break_early) { val in
                bridge.config.end_break_early = val
                bridge.saveConfig()
            }
            addSwitchRow(to: card, title: "Lock screen when break starts", value: bridge.config.lock_mac_on_break) { val in
                bridge.config.lock_mac_on_break = val
                bridge.saveConfig()
            }
            gtk_box_append(detail, card)

        case .smartPause:
            let card = makeCard()
            addSwitchRow(to: card, title: "Smart Pause (idle & meetings)", value: bridge.config.smart_pause_enabled) { val in
                bridge.config.smart_pause_enabled = val
                bridge.saveConfig()
            }
            addSwitchRow(to: card, title: "Pause during meetings", value: bridge.config.pause_on_meetings) { val in
                bridge.config.pause_on_meetings = val
                bridge.saveConfig()
            }
            gtk_box_append(detail, card)

        case .wellness:
            renderWellnessSection(into: detail, bridge: bridge)

        case .alerts:
            let card = makeCard()
            addSwitchRow(to: card, title: "Show floating pre-break HUD before break", value: bridge.config.pre_break_nudge_enabled) { val in
                bridge.config.pre_break_nudge_enabled = val
                bridge.saveConfig()
            }
            let previewBtn = gtk_button_new_with_label("Preview Pre-Break HUD")!
            gtk_widget_add_css_class(previewBtn, "glass-btn-secondary")
            connectSignal(previewBtn, signal: "clicked") {
                PreBreakNudgeWindowController.shared.show(bridge: bridge, preview: true)
            }
            gtk_box_append(UnsafeMutablePointer(OpaquePointer(card)), previewBtn)
            gtk_box_append(detail, card)

        case .sounds:
            let card = makeCard()
            addSwitchRow(to: card, title: "Enable sounds", value: bridge.config.sounds_enabled) { val in
                bridge.config.sounds_enabled = val
                bridge.saveConfig()
            }
            gtk_box_append(detail, card)

        case .about:
            let card = makeCard()
            let lbl = gtk_label_new("LookCraft for Linux (Swift 6 + GTK4 + Rust Core)\nNative eye-break & wellness companion.")!
            gtk_widget_set_halign(lbl, GTK_ALIGN_START)
            gtk_box_append(UnsafeMutablePointer(OpaquePointer(card)), lbl)
            gtk_box_append(detail, card)
        }
    }

    private func renderWellnessSection(into detail: UnsafeMutablePointer<GtkBox>, bridge: CoreBridge) {
        let customCard = makeCard()
        let header = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8)!
        let title = gtk_label_new("Custom Reminders (\(bridge.config.custom_reminders.count)/5)")!
        gtk_widget_set_hexpand(title, 1)
        gtk_widget_set_halign(title, GTK_ALIGN_START)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(header)), title)

        let addBtn = gtk_button_new_with_label("+ Create New")!
        gtk_widget_add_css_class(addBtn, "glass-btn-primary")
        gtk_widget_set_sensitive(addBtn, bridge.config.custom_reminders.count < 5 ? 1 : 0)
        connectSignal(addBtn, signal: "clicked") { [weak self] in
            self?.openCustomReminderEditor(initial: CustomReminder.makeNew(), isNew: true)
        }
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(header)), addBtn)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(customCard)), header)

        for (idx, rem) in bridge.config.custom_reminders.enumerated() {
            let row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 10)!
            let icon = gtk_image_new_from_icon_name(LinuxSystemServices.sfSymbolToGtkIcon(rem.icon))!
            let info = gtk_label_new("\(rem.title)  ·  Every \(rem.interval_mins)m  ·  \(rem.size.label)\(rem.stay_until_dismissed ? "  ·  Interactive" : "")")!
            gtk_widget_set_hexpand(info, 1)
            gtk_widget_set_halign(info, GTK_ALIGN_START)

            let sw = gtk_switch_new()!
            gtk_switch_set_active(OpaquePointer(sw), rem.enabled ? 1 : 0)
            connectSignal(sw, signal: "notify::active") { [weak self] in
                guard let b = self?.bridge, idx < b.config.custom_reminders.count else { return }
                b.config.custom_reminders[idx].enabled = gtk_switch_get_active(OpaquePointer(sw)) != 0
                b.saveConfig()
            }

            let editBtn = gtk_button_new_from_icon_name("document-edit-symbolic")!
            connectSignal(editBtn, signal: "clicked") { [weak self] in
                self?.openCustomReminderEditor(initial: rem, isNew: false)
            }

            let delBtn = gtk_button_new_from_icon_name("user-trash-symbolic")!
            connectSignal(delBtn, signal: "clicked") { [weak self] in
                bridge.config.custom_reminders.removeAll { $0.id == rem.id }
                bridge.saveConfig()
                self?.renderDetail()
            }

            gtk_box_append(UnsafeMutablePointer(OpaquePointer(row)), icon)
            gtk_box_append(UnsafeMutablePointer(OpaquePointer(row)), info)
            gtk_box_append(UnsafeMutablePointer(OpaquePointer(row)), sw)
            gtk_box_append(UnsafeMutablePointer(OpaquePointer(row)), editBtn)
            gtk_box_append(UnsafeMutablePointer(OpaquePointer(row)), delBtn)
            gtk_box_append(UnsafeMutablePointer(OpaquePointer(customCard)), row)
        }
        gtk_box_append(detail, customCard)

        let behaviorCard = makeCard()
        addSwitchRow(to: behaviorCard, title: "Ripple the screen when reminders appear", value: bridge.config.ripple_on_reminder) { val in
            bridge.config.ripple_on_reminder = val
            bridge.saveConfig()
        }
        addSwitchRow(to: behaviorCard, title: "Combine reminders due at the same time", value: bridge.config.combine_due_reminders) { val in
            bridge.config.combine_due_reminders = val
            bridge.saveConfig()
        }
        addSwitchRow(to: behaviorCard, title: "Reset timers after break", value: bridge.config.reset_wellness_timers_after_break) { val in
            bridge.config.reset_wellness_timers_after_break = val
            bridge.saveConfig()
        }

        let testBtn = gtk_button_new_with_label("Test Reminder")!
        gtk_widget_add_css_class(testBtn, "glass-btn-secondary")
        connectSignal(testBtn, signal: "clicked") {
            let sample = WellnessReminderItem(
                reminderId: "preview-\(UUID().uuidString)",
                title: bridge.config.custom_reminders.first?.title ?? "Drink water",
                icon: bridge.config.custom_reminders.first?.icon ?? "drop.fill",
                size: bridge.config.custom_reminders.first?.size ?? .medium,
                sound: bridge.config.custom_reminders.first?.sound ?? "Tink",
                stayUntilDismissed: bridge.config.custom_reminders.first?.stay_until_dismissed ?? false
            )
            WellnessHUDWindowController.shared.enqueue([sample], config: bridge.config)
        }
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(behaviorCard)), testBtn)
        gtk_box_append(detail, behaviorCard)
    }

    private func openCustomReminderEditor(initial: CustomReminder, isNew: Bool) {
        guard let bridge, let parent = window else { return }
        var draft = initial

        let winPtr = gtk_window_new()!
        let win = UnsafeMutablePointer<GtkWindow>(OpaquePointer(winPtr))
        gtk_widget_add_css_class(winPtr, "settings-window")
        gtk_window_set_title(win, isNew ? "New Custom Reminder" : "Edit Custom Reminder")
        gtk_window_set_default_size(win, 380, 320)
        gtk_window_set_transient_for(win, parent)
        gtk_window_set_modal(win, 1)

        let box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 12)!
        gtk_widget_set_margin_top(box, 18)
        gtk_widget_set_margin_bottom(box, 18)
        gtk_widget_set_margin_start(box, 18)
        gtk_widget_set_margin_end(box, 18)

        let entryPtr = gtk_entry_new()!
        let entry = OpaquePointer(entryPtr)
        gtk_editable_set_text(entry, draft.title)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(box)), entryPtr)

        addSpinRow(to: box, title: "Interval (minutes)", value: Double(draft.interval_mins), min: 1, max: 180) { v in
            draft.interval_mins = UInt32(v)
        }
        addSwitchRow(to: box, title: "Stay on screen until ticked off", value: draft.stay_until_dismissed) { v in
            draft.stay_until_dismissed = v
        }

        let btnRow = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8)!
        gtk_widget_set_halign(btnRow, GTK_ALIGN_END)
        let cancelBtn = gtk_button_new_with_label("Cancel")!
        gtk_widget_add_css_class(cancelBtn, "glass-btn-secondary")
        connectSignal(cancelBtn, signal: "clicked") {
            gtk_window_destroy(win)
        }
        let saveBtn = gtk_button_new_with_label("Save")!
        gtk_widget_add_css_class(saveBtn, "glass-btn-primary")
        connectSignal(saveBtn, signal: "clicked") { [weak self] in
            if let cText = gtk_editable_get_text(entry) {
                let t = String(cString: cText).trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { draft.title = t }
            }
            if let idx = bridge.config.custom_reminders.firstIndex(where: { $0.id == draft.id }) {
                bridge.config.custom_reminders[idx] = draft
            } else if bridge.config.custom_reminders.count < 5 {
                bridge.config.custom_reminders.append(draft)
            }
            bridge.saveConfig()
            gtk_window_destroy(win)
            self?.renderDetail()
        }
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(btnRow)), cancelBtn)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(btnRow)), saveBtn)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(box)), btnRow)

        gtk_window_set_child(win, box)
        gtk_window_present(win)
    }

    private func makeCard() -> UnsafeMutablePointer<GtkWidget> {
        let card = gtk_box_new(GTK_ORIENTATION_VERTICAL, 10)!
        gtk_widget_add_css_class(card, "settings-card")
        return card
    }

    private func addSwitchRow(
        to container: UnsafeMutablePointer<GtkWidget>,
        title: String,
        value: Bool,
        onChange: @escaping (Bool) -> Void
    ) {
        let row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 10)!
        let lbl = gtk_label_new(title)!
        gtk_widget_set_hexpand(lbl, 1)
        gtk_widget_set_halign(lbl, GTK_ALIGN_START)
        let swPtr = gtk_switch_new()!
        let sw = OpaquePointer(swPtr)
        gtk_switch_set_active(sw, value ? 1 : 0)
        connectSignal(swPtr, signal: "notify::active") {
            onChange(gtk_switch_get_active(sw) != 0)
        }
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(row)), lbl)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(row)), swPtr)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(container)), row)
    }

    private func addSpinRow(
        to container: UnsafeMutablePointer<GtkWidget>,
        title: String,
        value: Double,
        min: Double,
        max: Double,
        onChange: @escaping (Double) -> Void
    ) {
        let row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 10)!
        let lbl = gtk_label_new(title)!
        gtk_widget_set_hexpand(lbl, 1)
        gtk_widget_set_halign(lbl, GTK_ALIGN_START)
        let spinPtr = gtk_spin_button_new_with_range(min, max, 1)!
        let spin = OpaquePointer(spinPtr)
        gtk_spin_button_set_value(spin, value)
        connectSignal(spinPtr, signal: "value-changed") {
            onChange(gtk_spin_button_get_value(spin))
        }
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(row)), lbl)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(row)), spinPtr)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(container)), row)
    }
}
