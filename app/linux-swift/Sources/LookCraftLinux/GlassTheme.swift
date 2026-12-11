import CGTK4
import Foundation

enum GlassTheme {
    private static var installed = false

    static func installCSS() {
        guard !installed else { return }
        installed = true

        let provider = gtk_css_provider_new()
        let css = """
        window.transparent-window {
            background-color: transparent;
            background-image: none;
        }
        .glass-surface {
            background-color: rgba(24, 27, 36, 0.84);
            border: 1px solid rgba(255, 255, 255, 0.16);
            border-radius: 22px;
            box-shadow: 0 14px 36px rgba(0, 0, 0, 0.45);
            color: #ffffff;
        }
        .glass-pill {
            background-color: rgba(26, 29, 38, 0.86);
            border: 1px solid rgba(255, 255, 255, 0.18);
            border-radius: 9999px;
            box-shadow: 0 10px 28px rgba(0, 0, 0, 0.40);
            color: #ffffff;
        }
        .glass-orb {
            background-color: rgba(26, 29, 38, 0.90);
            border: 1px solid rgba(255, 255, 255, 0.22);
            border-radius: 9999px;
            box-shadow: 0 8px 20px rgba(0, 0, 0, 0.38);
            color: #ffffff;
        }
        .glass-btn-primary {
            background: linear-gradient(135deg, rgba(72, 165, 255, 0.92), rgba(44, 114, 240, 0.92));
            border: 1px solid rgba(255, 255, 255, 0.24);
            border-radius: 9999px;
            color: #ffffff;
            font-weight: 600;
            padding: 6px 14px;
        }
        .glass-btn-primary:hover {
            background: linear-gradient(135deg, rgba(92, 178, 255, 0.98), rgba(62, 128, 248, 0.98));
        }
        .glass-btn-secondary {
            background-color: rgba(255, 255, 255, 0.10);
            border: 1px solid rgba(255, 255, 255, 0.16);
            border-radius: 9999px;
            color: #ffffff;
            font-weight: 500;
            padding: 6px 12px;
        }
        .glass-btn-secondary:hover {
            background-color: rgba(255, 255, 255, 0.18);
        }
        .settings-window {
            background-color: #16181f;
            color: #ffffff;
        }
        .settings-sidebar {
            background-color: rgba(255, 255, 255, 0.03);
            border-right: 1px solid rgba(255, 255, 255, 0.08);
        }
        .settings-card {
            background-color: rgba(255, 255, 255, 0.05);
            border: 1px solid rgba(255, 255, 255, 0.08);
            border-radius: 10px;
            padding: 12px 14px;
        }
        .sidebar-row {
            border-radius: 8px;
            padding: 6px 10px;
            color: rgba(255, 255, 255, 0.85);
            background-color: transparent;
            border: none;
        }
        .sidebar-row-active {
            background-color: rgba(56, 132, 255, 0.28);
            color: #ffffff;
            font-weight: 600;
        }
        .dim-label {
            color: rgba(255, 255, 255, 0.65);
        }
        .title-large {
            font-size: 38px;
            font-weight: 700;
            color: #ffffff;
        }
        .countdown-large {
            font-size: 32px;
            font-weight: 600;
            color: #f5ccb0;
        }
        .nudge-countdown {
            font-size: 20px;
            font-weight: 700;
            color: #ffffff;
        }
        """
        lc_css_provider_load_from_string(provider, css)
        if let display = gdk_display_get_default() {
            gtk_style_context_add_provider_for_display(
                display,
                OpaquePointer(provider),
                UInt32(GTK_STYLE_PROVIDER_PRIORITY_APPLICATION)
            )
        }
    }

    static func drawBlueClock(cr: OpaquePointer, width: Int32, height: Int32, remainingSecs: Double) {
        let w = Double(width)
        let h = Double(height)
        let cx = w * 0.5
        let cy = h * 0.5
        let r = min(w, h) * 0.46

        let pat = cairo_pattern_create_linear(cx + r, cy - r, cx - r, cy + r)
        cairo_pattern_add_color_stop_rgb(pat, 0.0, 0.38, 0.78, 1.0)
        cairo_pattern_add_color_stop_rgb(pat, 1.0, 0.14, 0.45, 0.95)
        cairo_arc(cr, cx, cy, r, 0, Double.pi * 2.0)
        cairo_set_source(cr, pat)
        cairo_fill(cr)
        cairo_pattern_destroy(pat)

        // 12 hour ticks
        cairo_set_source_rgba(cr, 1.0, 1.0, 1.0, 0.55)
        cairo_set_line_width(cr, 1.5)
        cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND)
        for i in 0..<12 {
            let theta = Double(i) * (Double.pi / 6.0) - Double.pi / 2.0
            cairo_move_to(cr, cx + cos(theta) * (r * 0.72), cy + sin(theta) * (r * 0.72))
            cairo_line_to(cr, cx + cos(theta) * (r * 0.86), cy + sin(theta) * (r * 0.86))
            cairo_stroke(cr)
        }

        // Clockwise hand
        let mod = remainingSecs.truncatingRemainder(dividingBy: 60.0)
        let elapsed = mod == 0 ? 0.0 : (60.0 - mod)
        let angle = (elapsed / 60.0) * Double.pi * 2.0 - Double.pi / 2.0
        cairo_set_source_rgba(cr, 1.0, 1.0, 1.0, 1.0)
        cairo_set_line_width(cr, 2.2)
        cairo_move_to(cr, cx, cy)
        cairo_line_to(cr, cx + cos(angle) * (r * 0.54), cy + sin(angle) * (r * 0.54))
        cairo_stroke(cr)

        cairo_arc(cr, cx, cy, 2.2, 0, Double.pi * 2.0)
        cairo_fill(cr)
    }

    static func drawLeatherPanel(cr: OpaquePointer, width: Int32, height: Int32) {
        let w = Double(width)
        let h = Double(height)
        let pat = cairo_pattern_create_radial(w * 0.5, h * 0.45, 20, w * 0.5, h * 0.5, max(w, h) * 0.75)
        cairo_pattern_add_color_stop_rgb(pat, 0.0, 0.24, 0.16, 0.12)
        cairo_pattern_add_color_stop_rgb(pat, 1.0, 0.10, 0.06, 0.05)
        cairo_rectangle(cr, 0, 0, w, h)
        cairo_set_source(cr, pat)
        cairo_fill(cr)
        cairo_pattern_destroy(pat)

        // Subtle stitched border
        cairo_set_source_rgba(cr, 0.92, 0.78, 0.62, 0.22)
        cairo_set_line_width(cr, 1.5)
        let dashes: [Double] = [6.0, 5.0]
        cairo_set_dash(cr, dashes, 2, 0)
        cairo_rectangle(cr, 18, 18, max(0, w - 36), max(0, h - 36))
        cairo_stroke(cr)
        cairo_set_dash(cr, nil, 0, 0)
    }

    static func drawStatsRings(
        cr: OpaquePointer,
        width: Int32,
        height: Int32,
        outer: Double,
        inner: Double
    ) {
        let cx = Double(width) * 0.5
        let cy = Double(height) * 0.5
        let outerR = min(cx, cy) - 10.0
        let innerR = outerR - 14.0
        let start = -Double.pi / 2.0

        cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND)
        cairo_set_line_width(cr, 9.0)

        // Outer track + arc
        cairo_set_source_rgba(cr, 1, 1, 1, 0.10)
        cairo_arc(cr, cx, cy, outerR, 0, Double.pi * 2.0)
        cairo_stroke(cr)

        cairo_set_source_rgba(cr, 0.28, 0.76, 1.0, 0.95)
        cairo_arc(cr, cx, cy, outerR, start, start + outer * Double.pi * 2.0)
        cairo_stroke(cr)

        // Inner track + arc
        cairo_set_source_rgba(cr, 1, 1, 1, 0.10)
        cairo_arc(cr, cx, cy, innerR, 0, Double.pi * 2.0)
        cairo_stroke(cr)

        cairo_set_source_rgba(cr, 0.42, 0.90, 0.65, 0.95)
        cairo_arc(cr, cx, cy, innerR, start, start + inner * Double.pi * 2.0)
        cairo_stroke(cr)
    }
}
