use eframe::egui::{self, Color32, Margin, Pos2, Rect, Sense, Stroke, Vec2};

use crate::config::{AppConfig, BreakEnforcement, BreakTheme, DoubleEscapeAction};
use crate::engine::BreakEngine;
use crate::ui::{format_mm_ss, paint_rounded_gradient_rect, rounded_font};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BreakAction {
    Snooze(u64),
    Skip,
    EndEarly,
}

fn ease_out_cubic(t: f32) -> f32 {
    let t = t.clamp(0.0, 1.0);
    1.0 - (1.0 - t).powi(3)
}

fn fade_segment(elapsed: f64, start: f64, end: f64) -> f32 {
    if elapsed <= start {
        return 0.0;
    }
    if elapsed >= end {
        return 1.0;
    }
    let raw = ((elapsed - start) / (end - start)) as f32;
    ease_out_cubic(raw)
}

fn with_alpha(color: Color32, alpha_factor: f32) -> Color32 {
    let a = ((color.a() as f32) * alpha_factor.clamp(0.0, 1.0)).round() as u8;
    Color32::from_rgba_unmultiplied(color.r(), color.g(), color.b(), a)
}

fn white_alpha(base_alpha: u8, fade: f32) -> Color32 {
    let a = ((base_alpha as f32) * fade.clamp(0.0, 1.0)).round() as u8;
    Color32::from_rgba_unmultiplied(255, 255, 255, a)
}

/// 4-corner translucent tint stops `(top_left, top_right, bottom_left, bottom_right)`
/// layered over the macOS `NSVisualEffectView` frosted desktop blur.
pub fn theme_colors(config: &AppConfig, fade: f32) -> (Color32, Color32, Color32, Color32) {
    let (p, s) = if config.break_theme == BreakTheme::Custom {
        (config.break_tint_primary, config.break_tint_secondary)
    } else {
        config.break_theme.default_tints()
    };

    let mix = |a: [u8; 3], b: [u8; 3], t: f32| -> [u8; 3] {
        [
            ((a[0] as f32) * (1.0 - t) + (b[0] as f32) * t).round() as u8,
            ((a[1] as f32) * (1.0 - t) + (b[1] as f32) * t).round() as u8,
            ((a[2] as f32) * (1.0 - t) + (b[2] as f32) * t).round() as u8,
        ]
    };

    let alpha = ((config.break_tint_opacity.clamp(0.15, 0.95)) * fade * 255.0).round() as u8;
    let tl = p;
    let tr = mix(p, s, 0.45);
    let bl = mix(p, s, 0.55);
    let br = s;

    (
        Color32::from_rgba_unmultiplied(tl[0], tl[1], tl[2], alpha),
        Color32::from_rgba_unmultiplied(tr[0], tr[1], tr[2], alpha),
        Color32::from_rgba_unmultiplied(bl[0], bl[1], bl[2], alpha),
        Color32::from_rgba_unmultiplied(br[0], br[1], br[2], alpha),
    )
}

/// Paint an Apple Liquid Glass pill surface with drop shadow, frosted fill,
/// upper specular sheen, and crisp rim highlight.
pub fn paint_liquid_glass_pill(
    p: &egui::Painter,
    rect: Rect,
    hovered: bool,
    enabled: bool,
    fade: f32,
) {
    let rounding = rect.height() * 0.5;

    // 1. Soft drop shadow
    let shadow_rect = rect.translate(Vec2::new(0.0, 3.0)).expand(1.0);
    p.rect_filled(
        shadow_rect,
        rounding + 1.0,
        Color32::from_rgba_unmultiplied(0, 0, 0, ((if enabled { 55.0 } else { 25.0 }) * fade) as u8),
    );

    // 2. Frosted dark-glass backing + translucent white layer
    let base_alpha = if !enabled {
        42.0
    } else if hovered {
        92.0
    } else {
        72.0
    };
    p.rect_filled(
        rect,
        rounding,
        Color32::from_rgba_unmultiplied(18, 20, 30, (base_alpha * fade) as u8),
    );
    let glass_alpha = if !enabled {
        16.0
    } else if hovered {
        46.0
    } else {
        30.0
    };
    p.rect_filled(
        rect,
        rounding,
        white_alpha(glass_alpha as u8, fade),
    );

    // 3. Upper specular highlight sheen (subtle top-half glass reflection)
    let sheen_rect = Rect::from_min_max(
        Pos2::new(rect.left() + 6.0, rect.top() + 1.5),
        Pos2::new(rect.right() - 6.0, rect.center().y),
    );
    p.rect_filled(
        sheen_rect,
        (sheen_rect.height() * 0.5).max(4.0),
        white_alpha(if hovered && enabled { 26 } else { 16 }, fade),
    );

    // 4. Crisp rim highlight
    let rim_alpha = if !enabled {
        38
    } else if hovered {
        165
    } else {
        105
    };
    p.rect_stroke(
        rect,
        rounding,
        Stroke::new(1.0_f32, white_alpha(rim_alpha, fade)),
    );
}

fn liquid_glass_button(ui: &mut egui::Ui, label: &str, enabled: bool, fade: f32) -> bool {
    let size = Vec2::new(128.0, 40.0);
    let sense = if enabled && fade > 0.5 {
        Sense::click()
    } else {
        Sense::hover()
    };
    let (rect, resp) = ui.allocate_exact_size(size, sense);
    let p = ui.painter();

    paint_liquid_glass_pill(p, rect, resp.hovered(), enabled, fade);

    let text_color = white_alpha(if enabled { 248 } else { 115 }, fade);
    p.text(
        rect.center(),
        egui::Align2::CENTER_CENTER,
        label,
        rounded_font(14.0),
        text_color,
    );

    enabled && fade > 0.5 && resp.clicked()
}

fn enforcement_skip_button(
    ui: &mut egui::Ui,
    enforcement: BreakEnforcement,
    balanced_progress: f32,
    can_skip: bool,
    fade: f32,
) -> bool {
    if enforcement == BreakEnforcement::Hardcore {
        return false;
    }

    let size = Vec2::new(150.0, 40.0);
    let sense = if can_skip && fade > 0.5 {
        Sense::click()
    } else {
        Sense::hover()
    };
    let (rect, resp) = ui.allocate_exact_size(size, sense);
    let p = ui.painter();

    paint_liquid_glass_pill(p, rect, resp.hovered(), can_skip, fade);

    let icon_center = Pos2::new(rect.left() + 23.0, rect.center().y);
    let fg = white_alpha(if can_skip { 248 } else { 165 }, fade);

    match enforcement {
        BreakEnforcement::Casual => {
            let s = Stroke::new(1.8_f32, fg);
            for dx in [-3.5f32, 2.5f32] {
                let c = icon_center + Vec2::new(dx, 0.0);
                p.line_segment([c + Vec2::new(-3.0, -4.5), c + Vec2::new(1.8, 0.0)], s);
                p.line_segment([c + Vec2::new(1.8, 0.0), c + Vec2::new(-3.0, 4.5)], s);
            }
        }
        BreakEnforcement::Balanced => {
            p.circle_stroke(
                icon_center,
                8.0,
                Stroke::new(2.0_f32, white_alpha(65, fade)),
            );
            let prog = balanced_progress.clamp(0.0, 1.0);
            if prog > 0.01 {
                let steps = ((prog * 24.0).ceil() as usize).max(2);
                let mut pts = Vec::with_capacity(steps + 1);
                for i in 0..=steps {
                    let a = -std::f32::consts::FRAC_PI_2
                        + (i as f32 / steps as f32) * prog * std::f32::consts::TAU;
                    pts.push(icon_center + Vec2::new(a.cos() * 8.0, a.sin() * 8.0));
                }
                p.add(egui::Shape::line(pts, Stroke::new(2.2_f32, white_alpha(255, fade))));
            }
        }
        BreakEnforcement::Hardcore => {}
    }

    p.text(
        Pos2::new(rect.left() + 40.0, rect.center().y),
        egui::Align2::LEFT_CENTER,
        "Skip Break",
        rounded_font(14.0),
        fg,
    );

    can_skip && fade > 0.5 && resp.clicked()
}

/// Render the fullscreen break overlay with staggered fade-in, macOS vibrancy tint,
/// Apple SF Pro Rounded / SF Mono typography, and Liquid Glass pill controls.
pub fn render_break_screen(
    ctx: &egui::Context,
    config: &AppConfig,
    engine: &BreakEngine,
    is_long: bool,
    elapsed_secs: f64,
    total_secs: f64,
) -> Option<BreakAction> {
    let mut action = None;

    // 1.2s staggered Apple-style fade-in timings
    let bg_fade = fade_segment(elapsed_secs, 0.00, 0.45);
    let header_fade = fade_segment(elapsed_secs, 0.35, 0.75);
    let timer_fade = fade_segment(elapsed_secs, 0.55, 0.95);
    let controls_fade = fade_segment(elapsed_secs, 0.75, 1.15);

    let (tl, tr, bl, br) = theme_colors(config, bg_fade);

    egui::CentralPanel::default()
        .frame(egui::Frame::none().inner_margin(Margin::ZERO))
        .show(ctx, |ui| {
            let screen_rect = ui.max_rect();
            paint_rounded_gradient_rect(ui.painter(), screen_rect, 0.0, tl, tr, bl, br);

            let top_pad = (screen_rect.height() * 0.28).max(56.0);
            let header_float = (1.0 - header_fade) * 6.0;
            ui.vertical_centered(|ui| {
                ui.add_space(top_pad + header_float);

                // Stage 2: Headline + Subtext
                if header_fade > 0.01 {
                    let headline = if is_long {
                        format!("Long Break · {} min", config.long_break_minutes)
                    } else if config.break_headline.trim().is_empty() {
                        "Rest your eyes".to_string()
                    } else {
                        config.break_headline.clone()
                    };
                    ui.label(
                        egui::RichText::new(headline)
                            .font(rounded_font(36.0))
                            .color(white_alpha(255, header_fade)),
                    );

                    ui.add_space(8.0);

                    let subtext = if config.break_subtext.trim().is_empty() {
                        "Look at something 20 feet away and blink slowly.".to_string()
                    } else {
                        config.break_subtext.clone()
                    };
                    ui.label(
                        egui::RichText::new(subtext)
                            .size(16.0)
                            .color(white_alpha(205, header_fade)),
                    );
                } else {
                    ui.add_space(64.0);
                }

                ui.add_space(26.0);

                // Stage 3: Large SF Mono countdown + Progress bar
                if timer_fade > 0.01 {
                    let remaining = (total_secs - elapsed_secs).max(0.0);
                    ui.label(
                        egui::RichText::new(format_mm_ss(remaining))
                            .size(76.0)
                            .monospace()
                            .color(white_alpha(255, timer_fade)),
                    );

                    if config.show_progress_bar {
                        ui.add_space(16.0);
                        let progress = (elapsed_secs / total_secs.max(1.0)).clamp(0.0, 1.0) as f32;
                        let (bar_rect, _) =
                            ui.allocate_exact_size(Vec2::new(380.0, 6.0), Sense::hover());
                        ui.painter().rect_filled(
                            bar_rect,
                            3.0,
                            white_alpha(45, timer_fade),
                        );
                        let fill_rect = Rect::from_min_size(
                            bar_rect.min,
                            Vec2::new(bar_rect.width() * progress, bar_rect.height()),
                        );
                        ui.painter().rect_filled(
                            fill_rect,
                            3.0,
                            with_alpha(Color32::WHITE, timer_fade),
                        );
                    }
                } else {
                    ui.add_space(116.0);
                }

                ui.add_space(32.0);

                // Stage 4: Liquid Glass action buttons + Double-escape hint
                if controls_fade > 0.01 {
                    let snoozes_left = engine.snoozes_remaining(config);
                    let can_snooze = snoozes_left > 0;
                    let can_skip = engine.can_skip_break(config);
                    let balanced_prog = engine.balanced_skip_progress(config);
                    let can_end_early = engine.can_end_early(config);

                    ui.horizontal(|ui| {
                        let mut total_w = 128.0 + 10.0 + 128.0;
                        if config.enforcement != BreakEnforcement::Hardcore {
                            total_w += 10.0 + 150.0;
                        }
                        if can_end_early {
                            total_w += 10.0 + 128.0;
                        }
                        let pad = ((ui.available_width() - total_w) * 0.5).max(0.0);
                        ui.add_space(pad);

                        if liquid_glass_button(ui, "Snooze +1 min", can_snooze, controls_fade) {
                            action = Some(BreakAction::Snooze(1));
                        }
                        ui.add_space(10.0);
                        if liquid_glass_button(ui, "Snooze +5 min", can_snooze, controls_fade) {
                            action = Some(BreakAction::Snooze(5));
                        }

                        if config.enforcement != BreakEnforcement::Hardcore {
                            ui.add_space(10.0);
                            if enforcement_skip_button(
                                ui,
                                config.enforcement,
                                balanced_prog,
                                can_skip,
                                controls_fade,
                            ) {
                                action = Some(BreakAction::Skip);
                            }
                        }

                        if can_end_early {
                            ui.add_space(10.0);
                            if liquid_glass_button(ui, "End Break Early", true, controls_fade) {
                                action = Some(BreakAction::EndEarly);
                            }
                        }
                    });

                    ui.add_space(16.0);

                    let esc_hint = match config.double_escape_action {
                        DoubleEscapeAction::Snooze5Min => {
                            if can_snooze {
                                "Double-tap Esc to snooze 5 min"
                            } else {
                                "No snoozes left today"
                            }
                        }
                        DoubleEscapeAction::SkipBreak => {
                            if config.enforcement == BreakEnforcement::Hardcore {
                                "Hardcore mode: skips disabled"
                            } else {
                                "Double-tap Esc to skip break"
                            }
                        }
                    };
                    ui.label(
                        egui::RichText::new(format!(
                            "{snoozes_left} snooze{} left today  ·  {esc_hint}",
                            if snoozes_left == 1 { "" } else { "s" }
                        ))
                        .size(12.5)
                        .color(white_alpha(165, controls_fade)),
                    );
                }
            });
        });

    action
}
