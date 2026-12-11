import CGTK4
import Foundation

final class BreakOverlayWindowController {
    static let shared = BreakOverlayWindowController()

    private var window: UnsafeMutablePointer<GtkWindow>?
    private var clockLabel: OpaquePointer?
    private var countdownLabel: OpaquePointer?
    private var progressBar: OpaquePointer?
    private var skipBtn: UnsafeMutablePointer<GtkWidget>?
    private var endEarlyBtn: UnsafeMutablePointer<GtkWidget>?
    private var snoozeBtn: UnsafeMutablePointer<GtkWidget>?
    private var refreshTimerId: guint = 0
    private weak var bridge: CoreBridge?

    private var splitProgress: Double = 0.0
    private var splitAnimTimerId: guint = 0
    private var splitArea: UnsafeMutablePointer<GtkDrawingArea>?
    private var desktopSurface: OpaquePointer?

    private init() {}

    func show(bridge: CoreBridge) {
        self.bridge = bridge
        if let win = window {
            refresh()
            gtk_window_present(win)
            return
        }

        let winPtr = gtk_window_new()!
        let win = UnsafeMutablePointer<GtkWindow>(OpaquePointer(winPtr))
        let isHardcore = bridge.config.enforcement == .hardcore
        LinuxWindowPlacement.configure(win, role: .fullscreenOverlay, exclusiveKeyboard: isHardcore)

        let overlay = gtk_overlay_new()!

        // Backdrop (SplitScreen Leather / Desktop or Fullscreen Dark Glass)
        if bridge.config.break_style == .splitScreen {
            if let path = LinuxSystemServices.captureDesktopOrWallpaperPath() {
                desktopSurface = path.withCString { cairo_image_surface_create_from_png($0) }
            }
            splitProgress = 0.0
            let areaPtr = gtk_drawing_area_new()!
            let area = UnsafeMutablePointer<GtkDrawingArea>(OpaquePointer(areaPtr))
            setDrawFunc(area) { [weak self] cr, width, height in
                guard let self else { return }
                GlassTheme.drawLeatherPanel(cr: cr, width: width, height: height)
                if let surf = self.desktopSurface,
                   cairo_surface_status(surf) == CAIRO_STATUS_SUCCESS
                {
                    let sw = Double(cairo_image_surface_get_width(surf))
                    let sh = Double(cairo_image_surface_get_height(surf))
                    let w = Double(width)
                    let h = Double(height)
                    if sw > 0 && sh > 0 {
                        let travel = h * 0.42 * self.splitProgress
                        // Top half
                        cairo_save(cr)
                        cairo_rectangle(cr, 0, -travel, w, h * 0.5)
                        cairo_clip(cr)
                        cairo_translate(cr, 0, -travel)
                        cairo_scale(cr, w / sw, h / sh)
                        cairo_set_source_surface(cr, surf, 0, 0)
                        cairo_paint(cr)
                        cairo_restore(cr)

                        // Bottom half
                        cairo_save(cr)
                        cairo_rectangle(cr, 0, h * 0.5 + travel, w, h * 0.5)
                        cairo_clip(cr)
                        cairo_translate(cr, 0, travel)
                        cairo_scale(cr, w / sw, h / sh)
                        cairo_set_source_surface(cr, surf, 0, 0)
                        cairo_paint(cr)
                        cairo_restore(cr)
                    }
                }
            }
            gtk_overlay_set_child(OpaquePointer(overlay), areaPtr)
            splitArea = area
            splitAnimTimerId = scheduleRepeatingTimer(intervalMs: 16) { [weak self] in
                guard let self else { return false }
                self.splitProgress = min(1.0, self.splitProgress + 0.035)
                gtk_widget_queue_draw(areaPtr)
                return self.splitProgress < 1.0
            }
        } else {
            let areaPtr = gtk_drawing_area_new()!
            let area = UnsafeMutablePointer<GtkDrawingArea>(OpaquePointer(areaPtr))
            setDrawFunc(area) { cr, width, height in
                let pat = cairo_pattern_create_linear(0, 0, Double(width), Double(height))
                cairo_pattern_add_color_stop_rgb(pat, 0, 0.07, 0.09, 0.14)
                cairo_pattern_add_color_stop_rgb(pat, 1, 0.12, 0.14, 0.22)
                cairo_rectangle(cr, 0, 0, Double(width), Double(height))
                cairo_set_source(cr, pat)
                cairo_fill(cr)
                cairo_pattern_destroy(pat)
            }
            gtk_overlay_set_child(OpaquePointer(overlay), areaPtr)
        }

        // Foreground content
        let content = gtk_box_new(GTK_ORIENTATION_VERTICAL, 18)!
        gtk_widget_set_halign(content, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(content, GTK_ALIGN_CENTER)

        let cTimePtr = gtk_label_new("12:00")!
        let cTime = OpaquePointer(cTimePtr)
        gtk_widget_add_css_class(cTimePtr, "dim-label")
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(content)), cTimePtr)
        clockLabel = cTime

        let headline = gtk_label_new(bridge.config.break_headline)!
        gtk_widget_add_css_class(headline, "title-large")
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(content)), headline)

        let subtext = gtk_label_new(bridge.config.break_subtext)!
        gtk_widget_add_css_class(subtext, "dim-label")
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(content)), subtext)

        let cDownPtr = gtk_label_new(bridge.state.formatted_remaining)!
        let cDown = OpaquePointer(cDownPtr)
        gtk_widget_add_css_class(cDownPtr, "countdown-large")
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(content)), cDownPtr)
        countdownLabel = cDown

        if bridge.config.show_progress_bar {
            let barPtr = gtk_progress_bar_new()!
            let bar = OpaquePointer(barPtr)
            gtk_widget_set_size_request(barPtr, 280, -1)
            gtk_box_append(UnsafeMutablePointer(OpaquePointer(content)), barPtr)
            progressBar = bar
        }

        let controls = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 12)!
        gtk_widget_set_halign(controls, GTK_ALIGN_CENTER)

        let skipPtr = gtk_button_new_with_label("Skip Break")!
        gtk_widget_add_css_class(skipPtr, "glass-btn-secondary")
        connectSignal(skipPtr, signal: "clicked") { [weak self] in
            self?.bridge?.skipBreak()
        }
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(controls)), skipPtr)
        skipBtn = skipPtr

        let endPtr = gtk_button_new_with_label("End Break")!
        gtk_widget_add_css_class(endPtr, "glass-btn-primary")
        connectSignal(endPtr, signal: "clicked") { [weak self] in
            self?.bridge?.endBreakEarly()
        }
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(controls)), endPtr)
        endEarlyBtn = endPtr

        let snoozePtr = gtk_button_new_with_label("Snooze 5m")!
        gtk_widget_add_css_class(snoozePtr, "glass-btn-secondary")
        connectSignal(snoozePtr, signal: "clicked") { [weak self] in
            self?.bridge?.snoozeBreak(minutes: 5)
        }
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(controls)), snoozePtr)
        snoozeBtn = snoozePtr

        let lockPtr = gtk_button_new_with_label("Lock Screen")!
        gtk_widget_add_css_class(lockPtr, "glass-btn-secondary")
        connectSignal(lockPtr, signal: "clicked") {
            LinuxSystemServices.lockScreen()
        }
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(controls)), lockPtr)

        gtk_box_append(UnsafeMutablePointer(OpaquePointer(content)), controls)
        gtk_overlay_add_overlay(OpaquePointer(overlay), content)

        // Escape key handler
        let keyCtrl = gtk_event_controller_key_new()!
        connectObjectSignal(keyCtrl, signal: "key-pressed") { [weak self] in
            self?.bridge?.registerEscape()
        }
        gtk_widget_add_controller(winPtr, keyCtrl)

        gtk_window_set_child(win, overlay)
        gtk_window_present(win)
        window = win

        refreshTimerId = scheduleRepeatingTimer(intervalMs: 250) { [weak self] in
            self?.refresh()
            return self?.window != nil
        }
        refresh()
    }

    func refresh() {
        guard let bridge else { return }
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        if let clockLabel {
            gtk_label_set_text(clockLabel, df.string(from: Date()))
        }
        if let countdownLabel {
            gtk_label_set_text(countdownLabel, bridge.state.formatted_remaining)
        }
        if let progressBar, bridge.state.total_secs > 0 {
            let frac = min(max(bridge.state.elapsed_secs / bridge.state.total_secs, 0), 1)
            gtk_progress_bar_set_fraction(progressBar, frac)
        }
        if let skipBtn {
            gtk_widget_set_sensitive(skipBtn, bridge.state.can_skip_break ? 1 : 0)
        }
        if let endEarlyBtn {
            gtk_widget_set_visible(endEarlyBtn, bridge.state.can_end_early ? 1 : 0)
        }
        if let snoozeBtn {
            gtk_widget_set_sensitive(snoozeBtn, bridge.state.snoozes_remaining > 0 ? 1 : 0)
        }
    }

    func hide() {
        if refreshTimerId != 0 {
            g_source_remove(refreshTimerId)
            refreshTimerId = 0
        }
        if splitAnimTimerId != 0 {
            g_source_remove(splitAnimTimerId)
            splitAnimTimerId = 0
        }
        if let surf = desktopSurface {
            cairo_surface_destroy(surf)
            desktopSurface = nil
        }
        splitArea = nil
        clockLabel = nil
        countdownLabel = nil
        progressBar = nil
        skipBtn = nil
        endEarlyBtn = nil
        snoozeBtn = nil
        if let win = window {
            window = nil
            gtk_window_destroy(win)
        }
    }
}
