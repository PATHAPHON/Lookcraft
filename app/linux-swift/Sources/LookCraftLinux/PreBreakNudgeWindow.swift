import CGTK4
import Foundation

final class PreBreakNudgeWindowController {
    static let shared = PreBreakNudgeWindowController()

    private var window: UnsafeMutablePointer<GtkWindow>?
    private var clockArea: UnsafeMutablePointer<GtkDrawingArea>?
    private var countdownLabel: OpaquePointer?
    private var previewTimerId: guint = 0
    private var previewRemaining: Double = 0
    private var isPreview = false
    private weak var bridge: CoreBridge?

    private init() {}

    func show(bridge: CoreBridge, preview: Bool = false) {
        self.bridge = bridge
        self.isPreview = preview
        if preview {
            self.previewRemaining = Double(max(1, bridge.config.pre_break_nudge_secs))
        }

        if let existing = window {
            refresh()
            gtk_window_present(existing)
            return
        }

        let winPtr = gtk_window_new()!
        let win = UnsafeMutablePointer<GtkWindow>(OpaquePointer(winPtr))
        gtk_widget_add_css_class(winPtr, "transparent-window")
        gtk_window_set_default_size(win, 430, 138)
        LinuxWindowPlacement.configure(win, role: .topHUD)

        let card = gtk_box_new(GTK_ORIENTATION_VERTICAL, 12)!
        gtk_widget_add_css_class(card, "glass-surface")
        gtk_widget_set_margin_top(card, 14)
        gtk_widget_set_margin_bottom(card, 14)
        gtk_widget_set_margin_start(card, 20)
        gtk_widget_set_margin_end(card, 20)

        let topRow = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 14)!
        gtk_widget_set_halign(topRow, GTK_ALIGN_CENTER)

        let areaPtr = gtk_drawing_area_new()!
        let area = UnsafeMutablePointer<GtkDrawingArea>(OpaquePointer(areaPtr))
        gtk_drawing_area_set_content_width(area, 46)
        gtk_drawing_area_set_content_height(area, 46)
        setDrawFunc(area) { [weak self] cr, w, h in
            let secs = self?.currentRemainingSecs() ?? 60
            GlassTheme.drawBlueClock(cr: cr, width: w, height: h, remainingSecs: secs)
        }
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(topRow)), areaPtr)
        self.clockArea = area

        let textCol = gtk_box_new(GTK_ORIENTATION_VERTICAL, 2)!
        let cLabelPtr = gtk_label_new("01:00")!
        let cLabel = OpaquePointer(cLabelPtr)
        gtk_widget_add_css_class(cLabelPtr, "nudge-countdown")
        gtk_widget_set_halign(cLabelPtr, GTK_ALIGN_START)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(textCol)), cLabelPtr)
        self.countdownLabel = cLabel

        let subLabel = gtk_label_new("Almost time. Your eyes will appreciate this.")!
        gtk_widget_add_css_class(subLabel, "dim-label")
        gtk_widget_set_halign(subLabel, GTK_ALIGN_START)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(textCol)), subLabel)

        gtk_box_append(UnsafeMutablePointer(OpaquePointer(topRow)), textCol)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(card)), topRow)

        let btnRow = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8)!
        gtk_widget_set_halign(btnRow, GTK_ALIGN_CENTER)

        let startBtn = gtk_button_new_with_label("Start this break now")!
        gtk_widget_add_css_class(startBtn, "glass-btn-primary")
        connectSignal(startBtn, signal: "clicked") { [weak self] in
            self?.hide()
            self?.bridge?.startBreak(isLong: false)
        }
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(btnRow)), startBtn)

        for mins in [1, 5, 15] {
            let btn = gtk_button_new_with_label("+\(mins)m")!
            gtk_widget_add_css_class(btn, "glass-btn-secondary")
            connectSignal(btn, signal: "clicked") { [weak self] in
                guard let self else { return }
                if self.isPreview {
                    self.hide()
                } else {
                    self.bridge?.postponeWork(minutes: UInt64(mins))
                }
            }
            gtk_box_append(UnsafeMutablePointer(OpaquePointer(btnRow)), btn)
        }

        gtk_box_append(UnsafeMutablePointer(OpaquePointer(card)), btnRow)
        gtk_window_set_child(win, card)
        gtk_window_present(win)
        self.window = win

        if preview {
            previewTimerId = scheduleRepeatingTimer(intervalMs: 1000) { [weak self] in
                guard let self, self.isPreview else { return false }
                if self.previewRemaining > 1 {
                    self.previewRemaining -= 1
                } else {
                    self.previewRemaining = Double(max(1, self.bridge?.config.pre_break_nudge_secs ?? 60))
                }
                self.refresh()
                return true
            }
        }
        refresh()
    }

    func refresh() {
        guard let cLabel = countdownLabel, let area = clockArea else { return }
        let secs = currentRemainingSecs()
        let total = max(0, Int(ceil(secs)))
        let text = String(format: "%02d:%02d", total / 60, total % 60)
        gtk_label_set_text(cLabel, text)
        gtk_widget_queue_draw(UnsafeMutablePointer(OpaquePointer(area)))
    }

    func hide() {
        if previewTimerId != 0 {
            g_source_remove(previewTimerId)
            previewTimerId = 0
        }
        isPreview = false
        if let win = window {
            window = nil
            clockArea = nil
            countdownLabel = nil
            gtk_window_destroy(win)
        }
    }

    private func currentRemainingSecs() -> Double {
        if isPreview {
            return previewRemaining
        }
        return bridge?.state.remaining_secs ?? 60
    }
}
