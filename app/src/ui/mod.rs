pub mod break_screen;
pub mod settings;

use eframe::egui::{self, Color32, FontData, FontDefinitions, FontFamily, FontId, Margin, Mesh, Pos2, Rect, Rounding, Stroke, Vec2};
use eframe::epaint::Vertex;

/// Install Apple system fonts (SF Pro, SF Pro Rounded, SF Mono) with Thai fallback.
pub fn install_apple_fonts(ctx: &egui::Context) {
    let mut fonts = FontDefinitions::default();

    let load = |path: &str| std::fs::read(path).ok().map(FontData::from_owned);

    if let Some(sf_pro) = load("/System/Library/Fonts/SFNS.ttf") {
        fonts.font_data.insert("sf_pro".to_owned(), sf_pro.into());
        if let Some(list) = fonts.families.get_mut(&FontFamily::Proportional) {
            list.insert(0, "sf_pro".to_owned());
        }
    }

    if let Some(sf_mono) = load("/System/Library/Fonts/SFNSMono.ttf") {
        fonts.font_data.insert("sf_mono".to_owned(), sf_mono.into());
        if let Some(list) = fonts.families.get_mut(&FontFamily::Monospace) {
            list.insert(0, "sf_mono".to_owned());
        }
    }

    let rounded_family = FontFamily::Name("SF-Rounded".into());
    let mut rounded_list = Vec::new();
    if let Some(sf_rounded) = load("/System/Library/Fonts/SFNSRounded.ttf") {
        fonts.font_data.insert("sf_rounded".to_owned(), sf_rounded.into());
        rounded_list.push("sf_rounded".to_owned());
    } else if fonts.font_data.contains_key("sf_pro") {
        rounded_list.push("sf_pro".to_owned());
    }

    // Add Thai fallback if available
    if let Some(thonburi) = load("/System/Library/Fonts/Thonburi.ttc")
        .or_else(|| load("/System/Library/Fonts/Supplemental/Thonburi.ttc"))
    {
        fonts.font_data.insert("thonburi".to_owned(), thonburi.into());
        if let Some(list) = fonts.families.get_mut(&FontFamily::Proportional) {
            list.push("thonburi".to_owned());
        }
        rounded_list.push("thonburi".to_owned());
    }

    if let Some(prop) = fonts.families.get(&FontFamily::Proportional).cloned() {
        for name in prop {
            if !rounded_list.contains(&name) {
                rounded_list.push(name);
            }
        }
    }
    fonts.families.insert(rounded_family, rounded_list);

    ctx.set_fonts(fonts);
}

/// Apple SF Pro Rounded font helper for calm Break screen headlines and pills.
pub fn rounded_font(size: f32) -> FontId {
    FontId::new(size, FontFamily::Name("SF-Rounded".into()))
}

/// LookAway dark-mode color palette.
pub struct Palette;

impl Palette {
    pub const SIDEBAR_BG: Color32 = Color32::from_rgb(28, 28, 35);
    pub const SIDEBAR_BORDER: Color32 = Color32::from_rgb(46, 46, 56);
    pub const SIDEBAR_SELECTED: Color32 = Color32::from_rgb(54, 54, 65);
    pub const SIDEBAR_HOVER: Color32 = Color32::from_rgb(42, 42, 52);

    pub const PANEL_BG: Color32 = Color32::from_rgb(24, 24, 30);
    pub const CARD_BG: Color32 = Color32::from_rgb(35, 35, 43);
    pub const CARD_BORDER: Color32 = Color32::from_rgb(50, 50, 60);
    pub const SEPARATOR: Color32 = Color32::from_rgb(48, 48, 58);

    pub const TEXT_PRIMARY: Color32 = Color32::from_rgb(240, 240, 246);
    pub const TEXT_SECONDARY: Color32 = Color32::from_rgb(160, 160, 175);
    pub const TEXT_MUTED: Color32 = Color32::from_rgb(120, 120, 134);
    pub const SECTION_HEADER: Color32 = Color32::from_rgb(200, 200, 212);

    pub const ACCENT_BLUE: Color32 = Color32::from_rgb(45, 130, 245);
    pub const TOGGLE_OFF: Color32 = Color32::from_rgb(78, 78, 90);

    pub const BADGE_PURPLE: Color32 = Color32::from_rgb(198, 68, 178);
    pub const BADGE_CORAL: Color32 = Color32::from_rgb(218, 74, 114);
    pub const BADGE_ORANGE: Color32 = Color32::from_rgb(224, 126, 46);
    pub const BADGE_AMBER: Color32 = Color32::from_rgb(220, 162, 42);
    pub const BADGE_GOLD: Color32 = Color32::from_rgb(214, 178, 48);
}

/// Vector icon glyphs drawn inside rounded colored badges.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum BadgeIcon {
    Gear,
    EyeLeaf,
    Pause,
    Heart,
    Bell,
    Speaker,
    Command,
    Phone,
    Automation,
    Info,
    Brush,
    LongBreak,
    OfficeHours,
}

/// Draw a rounded square badge with a crisp white vector icon inside.
pub fn paint_badge_icon(ui: &mut egui::Ui, size: f32, bg: Color32, icon: BadgeIcon) -> Rect {
    let (rect, _) = ui.allocate_exact_size(Vec2::splat(size), egui::Sense::hover());
    let p = ui.painter();
    let rounding = (size * 0.24).round();
    p.rect_filled(rect, rounding, bg);

    let c = rect.center();
    let r = size * 0.28;
    let white = Color32::WHITE;
    let stroke = Stroke::new((size * 0.085).max(1.2), white);

    match icon {
        BadgeIcon::Gear => {
            p.circle_stroke(c, r * 0.62, stroke);
            for i in 0..8 {
                let a = (i as f32) * std::f32::consts::FRAC_PI_4;
                let p1 = c + Vec2::angled(a) * (r * 0.68);
                let p2 = c + Vec2::angled(a) * (r * 1.05);
                p.line_segment([p1, p2], stroke);
            }
        }
        BadgeIcon::EyeLeaf => {
            // Stylized leaf/eye curve
            let pts = [
                c + Vec2::new(-r, r * 0.15),
                c + Vec2::new(-r * 0.35, -r * 0.75),
                c + Vec2::new(r * 0.65, -r * 0.55),
                c + Vec2::new(r, r * 0.25),
                c + Vec2::new(r * 0.2, r * 0.75),
                c + Vec2::new(-r, r * 0.15),
            ];
            for w in pts.windows(2) {
                p.line_segment([w[0], w[1]], stroke);
            }
            p.line_segment(
                [c + Vec2::new(-r * 0.7, r * 0.15), c + Vec2::new(r * 0.5, -r * 0.1)],
                stroke,
            );
        }
        BadgeIcon::Pause => {
            let bw = (r * 0.42).max(1.8);
            let bh = r * 1.35;
            let gap = r * 0.38;
            p.rect_filled(
                Rect::from_center_size(c - Vec2::new(gap, 0.0), Vec2::new(bw, bh)),
                1.0,
                white,
            );
            p.rect_filled(
                Rect::from_center_size(c + Vec2::new(gap, 0.0), Vec2::new(bw, bh)),
                1.0,
                white,
            );
        }
        BadgeIcon::Heart => {
            let hr = r * 0.48;
            p.circle_filled(c + Vec2::new(-hr * 0.72, -hr * 0.35), hr, white);
            p.circle_filled(c + Vec2::new(hr * 0.72, -hr * 0.35), hr, white);
            p.add(egui::Shape::convex_polygon(
                vec![
                    c + Vec2::new(-hr * 1.55, -hr * 0.1),
                    c + Vec2::new(hr * 1.55, -hr * 0.1),
                    c + Vec2::new(0.0, hr * 1.55),
                ],
                white,
                Stroke::NONE,
            ));
        }
        BadgeIcon::Bell => {
            let box_r = Rect::from_center_size(c, Vec2::new(r * 1.65, r * 1.35));
            p.rect_stroke(box_r, 2.0, stroke);
            p.line_segment(
                [
                    Pos2::new(box_r.left() + 2.0, box_r.top() + r * 0.45),
                    Pos2::new(box_r.right() - 2.0, box_r.top() + r * 0.45),
                ],
                stroke,
            );
        }
        BadgeIcon::Speaker => {
            p.add(egui::Shape::convex_polygon(
                vec![
                    c + Vec2::new(-r * 0.9, -r * 0.35),
                    c + Vec2::new(-r * 0.3, -r * 0.35),
                    c + Vec2::new(r * 0.35, -r * 0.85),
                    c + Vec2::new(r * 0.35, r * 0.85),
                    c + Vec2::new(-r * 0.3, r * 0.35),
                    c + Vec2::new(-r * 0.9, r * 0.35),
                ],
                white,
                Stroke::NONE,
            ));
            p.line_segment(
                [c + Vec2::new(r * 0.75, -r * 0.45), c + Vec2::new(r * 0.95, 0.0)],
                stroke,
            );
            p.line_segment(
                [c + Vec2::new(r * 0.95, 0.0), c + Vec2::new(r * 0.75, r * 0.45)],
                stroke,
            );
        }
        BadgeIcon::Command => {
            let d = r * 0.42;
            p.rect_stroke(
                Rect::from_center_size(c, Vec2::splat(d * 2.0)),
                0.0,
                stroke,
            );
            let lr = d * 0.85;
            for (dx, dy) in [(-1.0, -1.0), (1.0, -1.0), (-1.0, 1.0), (1.0, 1.0)] {
                let lc = c + Vec2::new(dx * (d + lr * 0.75), dy * (d + lr * 0.75));
                p.circle_stroke(lc, lr * 0.75, stroke);
            }
        }
        BadgeIcon::Phone => {
            let pr = Rect::from_center_size(c, Vec2::new(r * 1.15, r * 1.8));
            p.rect_stroke(pr, 2.0, stroke);
            p.circle_filled(Pos2::new(c.x, pr.bottom() - r * 0.35), 1.0, white);
        }
        BadgeIcon::Automation => {
            p.circle_stroke(c, r * 0.78, stroke);
            p.line_segment(
                [c + Vec2::new(-r * 0.4, -r * 0.85), c + Vec2::new(r * 0.25, -r * 0.85)],
                stroke,
            );
            p.line_segment(
                [c + Vec2::new(-r * 0.25, r * 0.85), c + Vec2::new(r * 0.4, r * 0.85)],
                stroke,
            );
        }
        BadgeIcon::Info => {
            p.circle_stroke(c, r * 0.92, stroke);
            p.circle_filled(c + Vec2::new(0.0, -r * 0.42), (size * 0.06).max(1.1), white);
            p.line_segment(
                [c + Vec2::new(0.0, -r * 0.08), c + Vec2::new(0.0, r * 0.52)],
                stroke,
            );
        }
        BadgeIcon::Brush => {
            p.line_segment(
                [c + Vec2::new(-r * 0.75, r * 0.75), c + Vec2::new(r * 0.65, -r * 0.65)],
                Stroke::new((size * 0.13).max(1.8), white),
            );
            p.circle_filled(c + Vec2::new(r * 0.65, -r * 0.65), r * 0.28, white);
        }
        BadgeIcon::LongBreak => {
            // Cup / figure rest glyph
            p.circle_filled(c + Vec2::new(0.0, -r * 0.6), r * 0.26, white);
            p.line_segment(
                [c + Vec2::new(0.0, -r * 0.25), c + Vec2::new(0.0, r * 0.75)],
                stroke,
            );
            p.line_segment(
                [c + Vec2::new(-r * 0.65, r * 0.1), c + Vec2::new(r * 0.65, r * 0.1)],
                stroke,
            );
        }
        BadgeIcon::OfficeHours => {
            p.circle_stroke(c, r * 0.88, stroke);
            p.line_segment([c, c + Vec2::new(0.0, -r * 0.5)], stroke);
            p.line_segment([c, c + Vec2::new(r * 0.42, r * 0.15)], stroke);
        }
    }

    rect
}

/// Linearly interpolate between two `Color32` values.
pub fn lerp_color(a: Color32, b: Color32, t: f32) -> Color32 {
    let t = t.clamp(0.0, 1.0);
    Color32::from_rgba_unmultiplied(
        (a.r() as f32 + (b.r() as f32 - a.r() as f32) * t).round() as u8,
        (a.g() as f32 + (b.g() as f32 - a.g() as f32) * t).round() as u8,
        (a.b() as f32 + (b.b() as f32 - a.b() as f32) * t).round() as u8,
        (a.a() as f32 + (b.a() as f32 - a.a() as f32) * t).round() as u8,
    )
}

/// Bilinearly sample a 4-corner gradient at normalized `(u, v)` in `[0, 1]^2`.
pub fn sample_quad_gradient(
    top_left: Color32,
    top_right: Color32,
    bottom_left: Color32,
    bottom_right: Color32,
    u: f32,
    v: f32,
) -> Color32 {
    let top = lerp_color(top_left, top_right, u);
    let bottom = lerp_color(bottom_left, bottom_right, u);
    lerp_color(top, bottom, v)
}

/// Paint a smooth multi-stop 4-corner gradient inside `rect` with rounded corners using `egui::Mesh`.
pub fn paint_rounded_gradient_rect(
    painter: &egui::Painter,
    rect: Rect,
    rounding: f32,
    top_left: Color32,
    top_right: Color32,
    bottom_left: Color32,
    bottom_right: Color32,
) {
    let r = rounding.min(rect.width() * 0.5).min(rect.height() * 0.5).max(0.0);
    let color_at = |p: Pos2| {
        let u = if rect.width() > 0.0 {
            (p.x - rect.left()) / rect.width()
        } else {
            0.0
        };
        let v = if rect.height() > 0.0 {
            (p.y - rect.top()) / rect.height()
        } else {
            0.0
        };
        sample_quad_gradient(top_left, top_right, bottom_left, bottom_right, u, v)
    };

    let mut mesh = Mesh::default();

    // Build perimeter points (clockwise) around the rounded rect, then fan from center.
    let mut perimeter: Vec<Pos2> = Vec::with_capacity(36);
    if r <= 0.5 {
        perimeter.push(rect.left_top());
        perimeter.push(rect.right_top());
        perimeter.push(rect.right_bottom());
        perimeter.push(rect.left_bottom());
    } else {
        let segs = 6usize;
        let corners = [
            (
                Pos2::new(rect.right() - r, rect.top() + r),
                -std::f32::consts::FRAC_PI_2,
                0.0,
            ),
            (
                Pos2::new(rect.right() - r, rect.bottom() - r),
                0.0,
                std::f32::consts::FRAC_PI_2,
            ),
            (
                Pos2::new(rect.left() + r, rect.bottom() - r),
                std::f32::consts::FRAC_PI_2,
                std::f32::consts::PI,
            ),
            (
                Pos2::new(rect.left() + r, rect.top() + r),
                std::f32::consts::PI,
                std::f32::consts::PI * 1.5,
            ),
        ];
        for (center, start_a, end_a) in corners {
            for i in 0..=segs {
                let t = i as f32 / segs as f32;
                let a = start_a + (end_a - start_a) * t;
                perimeter.push(center + Vec2::new(a.cos() * r, a.sin() * r));
            }
        }
    }

    let center = rect.center();
    mesh.vertices.push(Vertex {
        pos: center,
        uv: Pos2::ZERO,
        color: color_at(center),
    });

    for &p in &perimeter {
        mesh.vertices.push(Vertex {
            pos: p,
            uv: Pos2::ZERO,
            color: color_at(p),
        });
    }

    let n = perimeter.len() as u32;
    for i in 0..n {
        let next = (i + 1) % n;
        mesh.indices.push(0);
        mesh.indices.push(1 + i);
        mesh.indices.push(1 + next);
    }

    painter.add(egui::Shape::mesh(mesh));
}

/// Standard LookAway card container frame.
pub fn card_frame() -> egui::Frame {
    egui::Frame::none()
        .fill(Palette::CARD_BG)
        .stroke(Stroke::new(1.0, Palette::CARD_BORDER))
        .rounding(Rounding::same(10.0))
        .inner_margin(Margin::symmetric(14.0, 11.0))
}

/// Subtle 1px horizontal divider inside cards.
pub fn card_separator(ui: &mut egui::Ui) {
    ui.add_space(6.0);
    let (rect, _) = ui.allocate_exact_size(Vec2::new(ui.available_width(), 1.0), egui::Sense::hover());
    ui.painter().rect_filled(rect, 0.0, Palette::SEPARATOR);
    ui.add_space(6.0);
}

/// macOS-style pill toggle switch.
pub fn toggle_switch(ui: &mut egui::Ui, on: &mut bool) -> egui::Response {
    let desired_size = Vec2::new(34.0, 18.0);
    let (rect, mut response) = ui.allocate_exact_size(desired_size, egui::Sense::click());
    if response.clicked() {
        *on = !*on;
        response.mark_changed();
    }
    let bg = if *on {
        Palette::ACCENT_BLUE
    } else {
        Palette::TOGGLE_OFF
    };
    ui.painter().rect_filled(rect, 9.0, bg);
    let knob_x = if *on {
        rect.right() - 9.0
    } else {
        rect.left() + 9.0
    };
    ui.painter()
        .circle_filled(Pos2::new(knob_x, rect.center().y), 7.0, Color32::WHITE);
    response
}

/// Format seconds as `MM:SS`.
pub fn format_mm_ss(secs: f64) -> String {
    let total = secs.max(0.0).ceil() as u64;
    let mins = total / 60;
    let rem = total % 60;
    format!("{:02}:{:02}", mins, rem)
}
