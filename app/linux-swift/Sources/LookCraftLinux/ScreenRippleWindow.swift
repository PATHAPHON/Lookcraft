import CGTK4
import Foundation

final class ScreenRippleWindowController {
    static let shared = ScreenRippleWindowController()

    private var window: UnsafeMutablePointer<GtkWindow>?
    private var timerId: guint = 0
    private var startTime: Date = Date()
    private let duration: Double = 0.9

    private init() {}

    func trigger() {
        stop()

        let winPtr = gtk_window_new()!
        let win = UnsafeMutablePointer<GtkWindow>(OpaquePointer(winPtr))
        gtk_widget_add_css_class(winPtr, "transparent-window")
        LinuxWindowPlacement.configure(win, role: .clickThroughFullscreen)
        LinuxWindowPlacement.makeClickThroughAfterRealize(win)

        let areaPtr = gtk_drawing_area_new()!
        let area = UnsafeMutablePointer<GtkDrawingArea>(OpaquePointer(areaPtr))
        startTime = Date()

        setDrawFunc(area) { [weak self] cr, width, height in
            guard let self else { return }
            let elapsed = Date().timeIntervalSince(self.startTime)
            let progress = min(max(elapsed / self.duration, 0.0), 1.0)
            guard progress < 1.0 else { return }

            let w = Double(width)
            let h = Double(height)
            let ox = w * 0.5
            let oy = 56.0
            let maxRadius = hypot(max(ox, w - ox), max(oy, h - oy)) * 1.08

            let eased = 1.0 - pow(1.0 - progress, 3.0)
            let mainR = maxRadius * eased
            let fade = 1.0 - progress

            cairo_set_source_rgba(cr, 1.0, 1.0, 1.0, 0.28 * fade)
            cairo_set_line_width(cr, max(1.5, 22.0 * (1.0 - progress * 0.65)))
            cairo_arc(cr, ox, oy, mainR, 0, Double.pi * 2.0)
            cairo_stroke(cr)

            let secProgress = max(0.0, progress - 0.08)
            if secProgress > 0.0 {
                let secEased = 1.0 - pow(1.0 - secProgress, 2.6)
                let secR = maxRadius * secEased * 0.92
                cairo_set_source_rgba(cr, 0.35, 0.88, 1.0, 0.16 * fade)
                cairo_set_line_width(cr, max(1.0, 10.0 * (1.0 - secProgress)))
                cairo_arc(cr, ox, oy, secR, 0, Double.pi * 2.0)
                cairo_stroke(cr)
            }

            if progress < 0.35 {
                let bloomFade = (1.0 - progress / 0.35) * 0.25
                let bloomR = 110.0 * (0.4 + progress)
                let pat = cairo_pattern_create_radial(ox, oy, 0, ox, oy, bloomR)
                cairo_pattern_add_color_stop_rgba(pat, 0, 1, 1, 1, bloomFade)
                cairo_pattern_add_color_stop_rgba(pat, 1, 1, 1, 1, 0)
                cairo_arc(cr, ox, oy, bloomR, 0, Double.pi * 2.0)
                cairo_set_source(cr, pat)
                cairo_fill(cr)
                cairo_pattern_destroy(pat)
            }
        }

        gtk_window_set_child(win, areaPtr)
        gtk_window_present(win)
        window = win

        timerId = scheduleRepeatingTimer(intervalMs: 16) { [weak self] in
            guard let self else { return false }
            let elapsed = Date().timeIntervalSince(self.startTime)
            if elapsed >= self.duration {
                self.stop()
                return false
            }
            gtk_widget_queue_draw(areaPtr)
            return true
        }
    }

    func stop() {
        if timerId != 0 {
            g_source_remove(timerId)
            timerId = 0
        }
        if let win = window {
            window = nil
            gtk_window_destroy(win)
        }
    }
}
