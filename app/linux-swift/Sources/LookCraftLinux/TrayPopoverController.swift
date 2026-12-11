import CGTK4
import Foundation

final class TrayPopoverController {
    static let shared = TrayPopoverController()

    private enum Tab {
        case now
        case stats
    }

    private var window: UnsafeMutablePointer<GtkWindow>?
    private var activeTab: Tab = .now
    private var statusLabel: OpaquePointer?
    private var timerLabel: OpaquePointer?
    private var ringsArea: UnsafeMutablePointer<GtkDrawingArea>?
    private var scoreLabel: OpaquePointer?
    private weak var bridge: CoreBridge?
    private var app: UnsafeMutablePointer<GtkApplication>?

    private init() {}

    func setup(app: UnsafeMutablePointer<GtkApplication>, bridge: CoreBridge) {
        self.app = app
        self.bridge = bridge
        registerStatusNotifier()
    }

    func togglePopover() {
        if let win = window {
            let visible = gtk_widget_get_visible(UnsafeMutablePointer(OpaquePointer(win))) != 0
            if visible {
                gtk_widget_set_visible(UnsafeMutablePointer(OpaquePointer(win)), 0)
            } else {
                refresh()
                gtk_window_present(win)
            }
            return
        }
        buildPopover()
    }

    func showPopover() {
        if window == nil {
            buildPopover()
        } else if let win = window {
            refresh()
            gtk_window_present(win)
        }
    }

    func refresh() {
        guard let bridge else { return }
        if let statusLabel {
            let text: String
            switch bridge.state.mode {
            case "working": text = "Next break in"
            case "paused": text = bridge.state.paused_until.map { "Paused until \($0)" } ?? "Paused"
            case "smart_paused": text = "Smart Paused (\(bridge.state.smart_pause_reason ?? "Idle"))"
            case "outside_office_hours": text = "Outside Office Hours"
            case "stopped": text = "LookCraft Stopped"
            case "break": text = "Break in progress"
            default: text = bridge.state.mode
            }
            gtk_label_set_text(statusLabel, text)
        }
        if let timerLabel {
            gtk_label_set_text(timerLabel, bridge.state.isStopped ? "--:--" : bridge.state.formatted_remaining)
        }
        if let scoreLabel {
            if let s = bridge.stats.score {
                gtk_label_set_text(scoreLabel, "Score \(s)")
            } else {
                gtk_label_set_text(scoreLabel, bridge.stats.status_message)
            }
        }
        if let ringsArea {
            gtk_widget_queue_draw(UnsafeMutablePointer(OpaquePointer(ringsArea)))
        }
    }

    private func buildPopover() {
        guard let bridge else { return }
        let winPtr = gtk_window_new()!
        let win = UnsafeMutablePointer<GtkWindow>(OpaquePointer(winPtr))
        gtk_widget_add_css_class(winPtr, "transparent-window")
        gtk_window_set_default_size(win, 340, 420)
        gtk_window_set_resizable(win, 0)
        gtk_window_set_title(win, "LookCraft")

        let card = gtk_box_new(GTK_ORIENTATION_VERTICAL, 12)!
        gtk_widget_add_css_class(card, "glass-surface")
        gtk_widget_set_margin_top(card, 16)
        gtk_widget_set_margin_bottom(card, 16)
        gtk_widget_set_margin_start(card, 16)
        gtk_widget_set_margin_end(card, 16)

        // Header + Segmented Tabs
        let header = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8)!
        let title = gtk_label_new("LookCraft")!
        gtk_widget_set_hexpand(title, 1)
        gtk_widget_set_halign(title, GTK_ALIGN_START)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(header)), title)

        let nowBtn = gtk_button_new_with_label("Now")!
        let statsBtn = gtk_button_new_with_label("Stats")!
        gtk_widget_add_css_class(nowBtn, activeTab == .now ? "glass-btn-primary" : "glass-btn-secondary")
        gtk_widget_add_css_class(statsBtn, activeTab == .stats ? "glass-btn-primary" : "glass-btn-secondary")

        let stackPtr = gtk_stack_new()!
        let stack = OpaquePointer(stackPtr)

        connectSignal(nowBtn, signal: "clicked") { [weak self] in
            self?.activeTab = .now
            gtk_stack_set_visible_child_name(stack, "now")
        }
        connectSignal(statsBtn, signal: "clicked") { [weak self] in
            self?.activeTab = .stats
            gtk_stack_set_visible_child_name(stack, "stats")
        }

        gtk_box_append(UnsafeMutablePointer(OpaquePointer(header)), nowBtn)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(header)), statsBtn)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(card)), header)

        // NOW TAB
        let nowBox = gtk_box_new(GTK_ORIENTATION_VERTICAL, 10)!
        let sLblPtr = gtk_label_new("Next break in")!
        gtk_widget_add_css_class(sLblPtr, "dim-label")
        statusLabel = OpaquePointer(sLblPtr)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(nowBox)), sLblPtr)

        let tLblPtr = gtk_label_new(bridge.state.formatted_remaining)!
        gtk_widget_add_css_class(tLblPtr, "countdown-large")
        timerLabel = OpaquePointer(tLblPtr)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(nowBox)), tLblPtr)

        let startBreakBtn = gtk_button_new_with_label("Start Break Now")!
        gtk_widget_add_css_class(startBreakBtn, "glass-btn-primary")
        connectSignal(startBreakBtn, signal: "clicked") { [weak self] in
            self?.bridge?.startBreak(isLong: false)
        }
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(nowBox)), startBreakBtn)

        let row2 = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8)!
        let pauseBtn = gtk_button_new_with_label("Pause / Resume")!
        gtk_widget_add_css_class(pauseBtn, "glass-btn-secondary")
        gtk_widget_set_hexpand(pauseBtn, 1)
        connectSignal(pauseBtn, signal: "clicked") { [weak self] in
            self?.bridge?.togglePause()
        }
        let resetBtn = gtk_button_new_with_label("Reset")!
        gtk_widget_add_css_class(resetBtn, "glass-btn-secondary")
        connectSignal(resetBtn, signal: "clicked") { [weak self] in
            self?.bridge?.resetTimer()
        }
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(row2)), pauseBtn)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(row2)), resetBtn)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(nowBox)), row2)

        let testNudgeBtn = gtk_button_new_with_label("Preview Nudge HUD")!
        gtk_widget_add_css_class(testNudgeBtn, "glass-btn-secondary")
        connectSignal(testNudgeBtn, signal: "clicked") { [weak self] in
            guard let b = self?.bridge else { return }
            PreBreakNudgeWindowController.shared.show(bridge: b, preview: true)
        }
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(nowBox)), testNudgeBtn)

        gtk_stack_add_named(stack, nowBox, "now")

        // STATS TAB
        let statsBox = gtk_box_new(GTK_ORIENTATION_VERTICAL, 10)!
        let areaPtr = gtk_drawing_area_new()!
        let area = UnsafeMutablePointer<GtkDrawingArea>(OpaquePointer(areaPtr))
        gtk_drawing_area_set_content_width(area, 150)
        gtk_drawing_area_set_content_height(area, 150)
        setDrawFunc(area) { [weak self] cr, w, h in
            let outer = Double(self?.bridge?.stats.outer_ring_progress ?? 0)
            let inner = Double(self?.bridge?.stats.inner_ring_progress ?? 0)
            GlassTheme.drawStatsRings(cr: cr, width: w, height: h, outer: outer, inner: inner)
        }
        ringsArea = area
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(statsBox)), areaPtr)

        let scLblPtr = gtk_label_new(bridge.stats.status_message)!
        gtk_widget_add_css_class(scLblPtr, "dim-label")
        scoreLabel = OpaquePointer(scLblPtr)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(statsBox)), scLblPtr)

        gtk_stack_add_named(stack, statsBox, "stats")
        gtk_stack_set_visible_child_name(stack, activeTab == .now ? "now" : "stats")
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(card)), stackPtr)

        // Footer
        let footer = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8)!
        let prefsBtn = gtk_button_new_with_label("Preferences...")!
        gtk_widget_add_css_class(prefsBtn, "glass-btn-secondary")
        gtk_widget_set_hexpand(prefsBtn, 1)
        connectSignal(prefsBtn, signal: "clicked") { [weak self] in
            guard let b = self?.bridge else { return }
            SettingsWindowController.shared.show(bridge: b)
        }
        let quitBtn = gtk_button_new_with_label("Quit")!
        gtk_widget_add_css_class(quitBtn, "glass-btn-secondary")
        connectSignal(quitBtn, signal: "clicked") { [weak self] in
            if let app = self?.app {
                g_application_quit(UnsafeMutablePointer(OpaquePointer(app)))
            } else {
                exit(0)
            }
        }
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(footer)), prefsBtn)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(footer)), quitBtn)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(card)), footer)

        gtk_window_set_child(win, card)
        gtk_window_present(win)
        window = win
        refresh()
    }

    private func registerStatusNotifier() {
        // Lightweight DBus StatusNotifierItem registration check (non-blocking)
        // Full SNI menu servers can be hosted via GDBus; tray icon clicks open showPopover().
    }
}
