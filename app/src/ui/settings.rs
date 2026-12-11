use eframe::egui::{self, Color32, Margin, Pos2, Rect, Rounding, Sense, Stroke, Vec2};

use crate::config::{AppConfig, BreakEnforcement, BreakTheme, DoubleEscapeAction};
use crate::engine::{AppMode, BreakEngine, SmartPauseReason};
use crate::ui::{
    card_frame, card_separator, format_mm_ss, paint_badge_icon, paint_rounded_gradient_rect,
    toggle_switch, BadgeIcon, Palette,
};

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum SidebarItem {
    General,
    ScreenBreaks,
    SmartPause,
    WellnessReminders,
    AlertsNudges,
    Sounds,
    KeyboardShortcuts,
    PhoneSync,
    Automation,
    About,
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum ScreenBreaksSubPage {
    Main,
    CustomizeBreakScreen,
    LongBreaks,
    OfficeHours,
}

#[derive(Debug)]
pub struct SettingsUiState {
    pub selected_nav: SidebarItem,
    pub screen_breaks_subpage: ScreenBreaksSubPage,
}

impl Default for SettingsUiState {
    fn default() -> Self {
        Self {
            selected_nav: SidebarItem::ScreenBreaks,
            screen_breaks_subpage: ScreenBreaksSubPage::Main,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum SettingsAction {
    ConfigChanged,
    LaunchAtLoginChanged(bool),
    TestWellnessNotification,
    TestPreBreakNudge,
    PreviewSound(String),
    BreakNow,
    LongBreakNow,
    TogglePause,
    ResetTimer,
}

const MACOS_SOUNDS: &[&str] = &[
    "Glass",
    "Ping",
    "Pop",
    "Purr",
    "Submarine",
    "Tink",
    "Blow",
    "Bottle",
    "Frog",
    "Funk",
    "Hero",
    "Morse",
    "Sosumi",
    "Basso",
];

fn nav_meta(item: SidebarItem) -> (&'static str, Color32, BadgeIcon) {
    match item {
        SidebarItem::General => ("General", Palette::BADGE_PURPLE, BadgeIcon::Gear),
        SidebarItem::ScreenBreaks => ("Screen Breaks", Palette::BADGE_PURPLE, BadgeIcon::EyeLeaf),
        SidebarItem::SmartPause => ("Smart Pause", Palette::BADGE_PURPLE, BadgeIcon::Pause),
        SidebarItem::WellnessReminders => {
            ("Wellness Reminders", Palette::BADGE_PURPLE, BadgeIcon::Heart)
        }
        SidebarItem::AlertsNudges => ("Alerts / Nudges", Palette::BADGE_CORAL, BadgeIcon::Bell),
        SidebarItem::Sounds => ("Sounds", Palette::BADGE_CORAL, BadgeIcon::Speaker),
        SidebarItem::KeyboardShortcuts => {
            ("Keyboard Shortcuts", Palette::BADGE_CORAL, BadgeIcon::Command)
        }
        SidebarItem::PhoneSync => ("iPhone Sync", Palette::BADGE_ORANGE, BadgeIcon::Phone),
        SidebarItem::Automation => ("Automation", Palette::BADGE_AMBER, BadgeIcon::Automation),
        SidebarItem::About => ("About", Palette::BADGE_GOLD, BadgeIcon::Info),
    }
}

fn nav_button(ui: &mut egui::Ui, state: &mut SettingsUiState, item: SidebarItem) {
    let (label, badge_color, icon) = nav_meta(item);
    let selected = state.selected_nav == item;
    let fill = if selected {
        Palette::SIDEBAR_SELECTED
    } else {
        Color32::TRANSPARENT
    };

    let frame = egui::Frame::none()
        .fill(fill)
        .rounding(Rounding::same(7.0))
        .inner_margin(Margin::symmetric(8.0, 5.0));

    let resp = frame.show(ui, |ui| {
        ui.set_width(ui.available_width());
        ui.horizontal(|ui| {
            paint_badge_icon(ui, 18.0, badge_color, icon);
            ui.add_space(7.0);
            ui.label(
                egui::RichText::new(label)
                    .size(13.0)
                    .color(if selected {
                        Color32::WHITE
                    } else {
                        Color32::from_rgb(212, 212, 222)
                    }),
            );
        });
    });

    let click_resp = resp.response.interact(Sense::click());
    if click_resp.clicked() {
        if state.selected_nav != item {
            state.selected_nav = item;
            state.screen_breaks_subpage = ScreenBreaksSubPage::Main;
        } else if item == SidebarItem::ScreenBreaks {
            state.screen_breaks_subpage = ScreenBreaksSubPage::Main;
        }
    }
}

fn section_label(ui: &mut egui::Ui, text: &str) {
    ui.label(
        egui::RichText::new(text)
            .size(13.0)
            .strong()
            .color(Palette::SECTION_HEADER),
    );
    ui.add_space(6.0);
}

fn sidebar_group_label(ui: &mut egui::Ui, text: &str) {
    ui.add_space(10.0);
    ui.label(
        egui::RichText::new(text)
            .size(11.0)
            .color(Palette::TEXT_MUTED),
    );
    ui.add_space(4.0);
}

fn office_hours_summary(config: &AppConfig) -> String {
    if !config.office_hours_enabled {
        return "Disabled".to_string();
    }
    let time_str = format!(
        "{:02}:{:02} to {:02}:{:02}",
        config.office_start_hour,
        config.office_start_min,
        config.office_end_hour,
        config.office_end_min
    );
    let active_count = config.office_days.iter().filter(|&&d| d).count();
    if active_count == 7 {
        format!("{time_str} everyday")
    } else if active_count == 5 && config.office_days[0..5].iter().all(|&d| d) {
        format!("{time_str} weekdays")
    } else if active_count == 0 {
        "No active days".to_string()
    } else {
        let names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"];
        let days: Vec<&str> = config
            .office_days
            .iter()
            .enumerate()
            .filter_map(|(i, &on)| if on { Some(names[i]) } else { None })
            .collect();
        format!("{time_str} ({})", days.join(", "))
    }
}

fn long_breaks_summary(config: &AppConfig) -> String {
    if !config.long_break_enabled {
        return "Disabled".to_string();
    }
    let ord = match config.long_break_threshold {
        1 => "1st".to_string(),
        2 => "2nd".to_string(),
        3 => "3rd".to_string(),
        n => format!("{n}th"),
    };
    format!(
        "Every {ord} break is a {} mins long break",
        config.long_break_minutes
    )
}

fn clickable_nav_row(
    ui: &mut egui::Ui,
    icon: BadgeIcon,
    title: &str,
    summary: Option<&str>,
) -> bool {
    let resp = ui
        .horizontal(|ui| {
            paint_badge_icon(ui, 20.0, Palette::BADGE_PURPLE, icon);
            ui.add_space(8.0);
            ui.label(egui::RichText::new(title).size(13.5).color(Palette::TEXT_PRIMARY));
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                ui.label(egui::RichText::new(">").size(13.0).color(Palette::TEXT_MUTED));
                if let Some(s) = summary {
                    ui.add_space(4.0);
                    ui.label(
                        egui::RichText::new(s)
                            .size(12.5)
                            .color(Palette::TEXT_SECONDARY),
                    );
                }
            });
        })
        .response;
    resp.interact(Sense::click()).clicked()
}

fn paint_enforcement_card(
    ui: &mut egui::Ui,
    mode: BreakEnforcement,
    selected: bool,
) -> bool {
    let desired = Vec2::new(ui.available_width(), 82.0);
    let (rect, resp) = ui.allocate_exact_size(desired, Sense::click());
    let p = ui.painter();

    // Sunset-style multi-stop gradient matching LookAway enforcement preview cards
    paint_rounded_gradient_rect(
        p,
        rect,
        9.0,
        Color32::from_rgb(92, 68, 128),
        Color32::from_rgb(138, 72, 114),
        Color32::from_rgb(198, 134, 72),
        Color32::from_rgb(206, 78, 56),
    );

    // Subtle dark overlay for Hardcore
    if mode == BreakEnforcement::Hardcore {
        p.rect_filled(rect, 9.0, Color32::from_rgba_unmultiplied(20, 16, 28, 70));
    }

    // Border (blue 2px when selected, subtle 1px otherwise)
    let border_stroke = if selected {
        Stroke::new(2.0, Palette::ACCENT_BLUE)
    } else {
        Stroke::new(1.0, Color32::from_rgba_unmultiplied(255, 255, 255, 35))
    };
    p.rect_stroke(rect, 9.0, border_stroke);

    // Frosted "Skip Break" pill inside the preview card
    let pill_w = (rect.width() * 0.72).min(132.0);
    let pill_h = 30.0;
    let pill_rect = Rect::from_center_size(
        Pos2::new(rect.center().x + 8.0, rect.center().y),
        Vec2::new(pill_w, pill_h),
    );
    let pill_alpha = if mode == BreakEnforcement::Hardcore { 32 } else { 72 };
    p.rect_filled(
        pill_rect,
        pill_h * 0.5,
        Color32::from_rgba_unmultiplied(255, 255, 255, pill_alpha),
    );

    let icon_center = Pos2::new(pill_rect.left() + 18.0, pill_rect.center().y);
    let icon_color = if mode == BreakEnforcement::Hardcore {
        Color32::from_rgba_unmultiplied(255, 255, 255, 135)
    } else {
        Color32::WHITE
    };

    match mode {
        BreakEnforcement::Casual => {
            // ">>" double chevron
            let s = Stroke::new(1.7, icon_color);
            for dx in [-3.5f32, 2.0f32] {
                let c = icon_center + Vec2::new(dx, 0.0);
                p.line_segment([c + Vec2::new(-3.0, -4.0), c + Vec2::new(1.5, 0.0)], s);
                p.line_segment([c + Vec2::new(1.5, 0.0), c + Vec2::new(-3.0, 4.0)], s);
            }
        }
        BreakEnforcement::Balanced => {
            // Circular progress ring
            p.circle_stroke(
                icon_center,
                7.5,
                Stroke::new(2.0, Color32::from_rgba_unmultiplied(255, 255, 255, 80)),
            );
            // Partial bright arc (~240 deg)
            let mut pts = Vec::new();
            for i in 0..=14 {
                let a = -std::f32::consts::FRAC_PI_2 + (i as f32 / 14.0) * std::f32::consts::PI * 1.35;
                pts.push(icon_center + Vec2::new(a.cos() * 7.5, a.sin() * 7.5));
            }
            p.add(egui::Shape::line(pts, Stroke::new(2.0, Color32::WHITE)));
        }
        BreakEnforcement::Hardcore => {
            // Prohibited circle-slash icon
            let s = Stroke::new(1.6, icon_color);
            p.circle_stroke(icon_center, 7.0, s);
            p.line_segment(
                [
                    icon_center + Vec2::new(-4.8, 4.8),
                    icon_center + Vec2::new(4.8, -4.8),
                ],
                s,
            );
        }
    }

    p.text(
        Pos2::new(pill_rect.left() + 31.0, pill_rect.center().y),
        egui::Align2::LEFT_CENTER,
        "Skip Break",
        egui::FontId::proportional(12.5),
        icon_color,
    );

    resp.clicked()
}

fn render_screen_breaks_main(
    ui: &mut egui::Ui,
    state: &mut SettingsUiState,
    config: &mut AppConfig,
    engine: &BreakEngine,
    actions: &mut Vec<SettingsAction>,
) {
    section_label(ui, "General");

    card_frame().show(ui, |ui| {
        ui.horizontal(|ui| {
            ui.label(egui::RichText::new("Show breaks after").color(Palette::TEXT_PRIMARY));
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                ui.label(
                    egui::RichText::new("of focused screen time")
                        .color(Palette::TEXT_SECONDARY)
                        .size(12.5),
                );
                if ui
                    .add(
                        egui::DragValue::new(&mut config.interval_minutes)
                            .range(0..=59)
                            .suffix(" M"),
                    )
                    .changed()
                {
                    if config.interval_hours == 0 && config.interval_minutes == 0 {
                        config.interval_minutes = 1;
                    }
                    config.interval_preset = "Custom".to_string();
                    actions.push(SettingsAction::ConfigChanged);
                }
                if ui
                    .add(
                        egui::DragValue::new(&mut config.interval_hours)
                            .range(0..=12)
                            .suffix(" H"),
                    )
                    .changed()
                {
                    if config.interval_hours == 0 && config.interval_minutes == 0 {
                        config.interval_minutes = 1;
                    }
                    config.interval_preset = "Custom".to_string();
                    actions.push(SettingsAction::ConfigChanged);
                }
                egui::ComboBox::from_id_salt("interval_preset")
                    .selected_text(&config.interval_preset)
                    .width(96.0)
                    .show_ui(ui, |ui| {
                        if ui
                            .selectable_value(
                                &mut config.interval_preset,
                                "Custom".to_string(),
                                "Custom",
                            )
                            .clicked()
                        {
                            actions.push(SettingsAction::ConfigChanged);
                        }
                        if ui
                            .selectable_value(
                                &mut config.interval_preset,
                                "20-20-20".to_string(),
                                "20-20-20",
                            )
                            .clicked()
                        {
                            config.interval_hours = 0;
                            config.interval_minutes = 20;
                            config.break_duration_secs = 20;
                            actions.push(SettingsAction::ConfigChanged);
                        }
                        if ui
                            .selectable_value(
                                &mut config.interval_preset,
                                "Pomodoro".to_string(),
                                "Pomodoro",
                            )
                            .clicked()
                        {
                            config.interval_hours = 0;
                            config.interval_minutes = 25;
                            config.break_duration_secs = 45;
                            actions.push(SettingsAction::ConfigChanged);
                        }
                        if ui
                            .selectable_value(
                                &mut config.interval_preset,
                                "Hourly".to_string(),
                                "Hourly",
                            )
                            .clicked()
                        {
                            config.interval_hours = 1;
                            config.interval_minutes = 0;
                            config.break_duration_secs = 60;
                            actions.push(SettingsAction::ConfigChanged);
                        }
                    });
            });
        });

        card_separator(ui);

        ui.horizontal(|ui| {
            ui.label(egui::RichText::new("Break duration").color(Palette::TEXT_PRIMARY));
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                egui::ComboBox::from_id_salt("break_dur")
                    .selected_text(format!("{} seconds", config.break_duration_secs))
                    .width(120.0)
                    .show_ui(ui, |ui| {
                        for s in [20u64, 30, 45, 60, 90, 120] {
                            if ui
                                .selectable_value(
                                    &mut config.break_duration_secs,
                                    s,
                                    format!("{s} seconds"),
                                )
                                .clicked()
                            {
                                actions.push(SettingsAction::ConfigChanged);
                            }
                        }
                    });
            });
        });
    });

    ui.add_space(12.0);

    card_frame().show(ui, |ui| {
        if clickable_nav_row(ui, BadgeIcon::Brush, "Customize break screen", None) {
            state.screen_breaks_subpage = ScreenBreaksSubPage::CustomizeBreakScreen;
        }
        card_separator(ui);
        let lb_summary = long_breaks_summary(config);
        if clickable_nav_row(ui, BadgeIcon::LongBreak, "Long breaks", Some(&lb_summary)) {
            state.screen_breaks_subpage = ScreenBreaksSubPage::LongBreaks;
        }
        card_separator(ui);
        let oh_summary = office_hours_summary(config);
        if clickable_nav_row(ui, BadgeIcon::OfficeHours, "Office hours", Some(&oh_summary)) {
            state.screen_breaks_subpage = ScreenBreaksSubPage::OfficeHours;
        }
    });

    ui.add_space(14.0);
    section_label(ui, "Break enforcement");

    card_frame().show(ui, |ui| {
        ui.columns(3, |cols| {
            for (idx, &mode) in BreakEnforcement::ALL.iter().enumerate() {
                let col_ui = &mut cols[idx];
                let selected = config.enforcement == mode;
                if paint_enforcement_card(col_ui, mode, selected) {
                    config.enforcement = mode;
                    actions.push(SettingsAction::ConfigChanged);
                }
                col_ui.add_space(6.0);
                col_ui.vertical_centered(|ui| {
                    ui.label(
                        egui::RichText::new(mode.label())
                            .size(13.0)
                            .strong()
                            .color(if selected {
                                Color32::WHITE
                            } else {
                                Palette::TEXT_PRIMARY
                            }),
                    );
                    ui.label(
                        egui::RichText::new(mode.description())
                            .size(11.5)
                            .color(Palette::TEXT_SECONDARY),
                    );
                });
            }
        });

        card_separator(ui);

        ui.horizontal(|ui| {
            ui.label(egui::RichText::new("Snoozes allowed per day").color(Palette::TEXT_PRIMARY));
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui
                    .add(egui::DragValue::new(&mut config.snoozes_per_day).range(0..=20))
                    .changed()
                {
                    actions.push(SettingsAction::ConfigChanged);
                }
                ui.add_space(6.0);
                ui.label(
                    egui::RichText::new(format!("({} left today)", engine.snoozes_remaining(config)))
                        .size(12.0)
                        .color(Palette::TEXT_MUTED),
                );
            });
        });
    });

    ui.add_space(14.0);
    section_label(ui, "More");

    card_frame().show(ui, |ui| {
        ui.horizontal(|ui| {
            ui.label(
                egui::RichText::new("Double escape action on break screen")
                    .color(Palette::TEXT_PRIMARY),
            );
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                egui::ComboBox::from_id_salt("dbl_esc")
                    .selected_text(config.double_escape_action.label())
                    .width(170.0)
                    .show_ui(ui, |ui| {
                        for opt in DoubleEscapeAction::ALL {
                            if ui
                                .selectable_value(
                                    &mut config.double_escape_action,
                                    opt,
                                    opt.label(),
                                )
                                .clicked()
                            {
                                actions.push(SettingsAction::ConfigChanged);
                            }
                        }
                    });
            });
        });

        card_separator(ui);

        ui.horizontal(|ui| {
            ui.label(
                egui::RichText::new("Let me \"End break\" early if nearly done")
                    .color(Palette::TEXT_PRIMARY),
            );
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if toggle_switch(ui, &mut config.end_break_early).changed() {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });

        card_separator(ui);

        ui.horizontal(|ui| {
            ui.label(
                egui::RichText::new("Lock my Mac automatically when a break starts")
                    .color(Palette::TEXT_PRIMARY),
            );
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if toggle_switch(ui, &mut config.lock_mac_on_break).changed() {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
    });
}

fn render_customize_break_screen(
    ui: &mut egui::Ui,
    config: &mut AppConfig,
    actions: &mut Vec<SettingsAction>,
) {
    section_label(ui, "Frosted Glass Preset");
    card_frame().show(ui, |ui| {
        ui.columns(BreakTheme::ALL.len(), |cols| {
            for (idx, &theme) in BreakTheme::ALL.iter().enumerate() {
                let col_ui = &mut cols[idx];
                let (p, s) = if theme == BreakTheme::Custom {
                    (config.break_tint_primary, config.break_tint_secondary)
                } else {
                    theme.default_tints()
                };
                let tl = Color32::from_rgb(p[0], p[1], p[2]);
                let br = Color32::from_rgb(s[0], s[1], s[2]);
                let mix = Color32::from_rgb(
                    ((p[0] as u16 + s[0] as u16) / 2) as u8,
                    ((p[1] as u16 + s[1] as u16) / 2) as u8,
                    ((p[2] as u16 + s[2] as u16) / 2) as u8,
                );
                let (rect, resp) =
                    col_ui.allocate_exact_size(Vec2::new(col_ui.available_width(), 58.0), Sense::click());
                paint_rounded_gradient_rect(col_ui.painter(), rect, 8.0, tl, mix, mix, br);
                let selected = config.break_theme == theme;
                let stroke = if selected {
                    Stroke::new(2.0_f32, Palette::ACCENT_BLUE)
                } else {
                    Stroke::new(1.0_f32, Color32::from_rgba_unmultiplied(255, 255, 255, 40))
                };
                col_ui.painter().rect_stroke(rect, 8.0, stroke);
                if resp.clicked() {
                    config.break_theme = theme;
                    if theme != BreakTheme::Custom {
                        let (dp, ds) = theme.default_tints();
                        config.break_tint_primary = dp;
                        config.break_tint_secondary = ds;
                    }
                    actions.push(SettingsAction::ConfigChanged);
                }
                col_ui.add_space(4.0);
                col_ui.vertical_centered(|ui| {
                    ui.label(egui::RichText::new(theme.label()).size(12.0));
                });
            }
        });
    });

    ui.add_space(12.0);
    section_label(ui, "Custom Tint & Glass");
    card_frame().show(ui, |ui| {
        ui.horizontal(|ui| {
            ui.label("Primary tint color");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui.color_edit_button_srgb(&mut config.break_tint_primary).changed() {
                    config.break_theme = BreakTheme::Custom;
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Secondary tint color");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui.color_edit_button_srgb(&mut config.break_tint_secondary).changed() {
                    config.break_theme = BreakTheme::Custom;
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Tint opacity");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui
                    .add(
                        egui::Slider::new(&mut config.break_tint_opacity, 0.20..=0.92)
                            .custom_formatter(|v, _| format!("{:.0}%", v * 100.0)),
                    )
                    .changed()
                {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            let (tl, tr, bl, br) = crate::ui::break_screen::theme_colors(config, 1.0);
            let (preview_rect, _) = ui.allocate_exact_size(Vec2::new(170.0, 44.0), Sense::hover());
            paint_rounded_gradient_rect(ui.painter(), preview_rect, 8.0, tl, tr, bl, br);
            let mini_pill = Rect::from_center_size(preview_rect.center(), Vec2::new(96.0, 24.0));
            crate::ui::break_screen::paint_liquid_glass_pill(ui.painter(), mini_pill, false, true, 1.0);
            ui.painter().text(
                mini_pill.center(),
                egui::Align2::CENTER_CENTER,
                "Skip Break",
                egui::FontId::proportional(11.0),
                Color32::WHITE,
            );

            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui.button("Preview Break Screen").clicked() {
                    actions.push(SettingsAction::BreakNow);
                }
            });
        });
    });

    ui.add_space(12.0);
    section_label(ui, "Message & Display");
    card_frame().show(ui, |ui| {
        ui.horizontal(|ui| {
            ui.label("Headline");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui
                    .add(egui::TextEdit::singleline(&mut config.break_headline).desired_width(300.0))
                    .changed()
                {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Subtext");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui
                    .add(egui::TextEdit::singleline(&mut config.break_subtext).desired_width(300.0))
                    .changed()
                {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Show progress bar on break screen");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if toggle_switch(ui, &mut config.show_progress_bar).changed() {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
    });
}

fn render_long_breaks_page(
    ui: &mut egui::Ui,
    config: &mut AppConfig,
    actions: &mut Vec<SettingsAction>,
) {
    section_label(ui, "Long Breaks");
    card_frame().show(ui, |ui| {
        ui.horizontal(|ui| {
            ui.label("Enable long breaks");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if toggle_switch(ui, &mut config.long_break_enabled).changed() {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Trigger a long break every");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                ui.label(egui::RichText::new("breaks").color(Palette::TEXT_SECONDARY));
                if ui
                    .add(egui::DragValue::new(&mut config.long_break_threshold).range(2..=12))
                    .changed()
                {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Long break duration");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                ui.label(egui::RichText::new("minutes").color(Palette::TEXT_SECONDARY));
                if ui
                    .add(egui::DragValue::new(&mut config.long_break_minutes).range(1..=30))
                    .changed()
                {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
    });
}

fn render_office_hours_page(
    ui: &mut egui::Ui,
    config: &mut AppConfig,
    actions: &mut Vec<SettingsAction>,
) {
    section_label(ui, "Office Hours Schedule");
    card_frame().show(ui, |ui| {
        ui.horizontal(|ui| {
            ui.label("Only show breaks during office hours");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if toggle_switch(ui, &mut config.office_hours_enabled).changed() {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Start time");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui
                    .add(egui::DragValue::new(&mut config.office_start_min).range(0..=59).suffix(" m"))
                    .changed()
                {
                    actions.push(SettingsAction::ConfigChanged);
                }
                if ui
                    .add(egui::DragValue::new(&mut config.office_start_hour).range(0..=23).suffix(" h"))
                    .changed()
                {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("End time (supports overnight, e.g. 08:00 to 02:00)");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui
                    .add(egui::DragValue::new(&mut config.office_end_min).range(0..=59).suffix(" m"))
                    .changed()
                {
                    actions.push(SettingsAction::ConfigChanged);
                }
                if ui
                    .add(egui::DragValue::new(&mut config.office_end_hour).range(0..=23).suffix(" h"))
                    .changed()
                {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Active days");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                let day_names = ["Sun", "Sat", "Fri", "Thu", "Wed", "Tue", "Mon"];
                for (rev_idx, name) in day_names.iter().enumerate() {
                    let idx = 6 - rev_idx;
                    let on = config.office_days[idx];
                    let btn = egui::Button::new(
                        egui::RichText::new(*name)
                            .size(12.0)
                            .color(if on { Color32::WHITE } else { Palette::TEXT_SECONDARY }),
                    )
                    .fill(if on {
                        Palette::ACCENT_BLUE
                    } else {
                        Color32::from_rgb(50, 50, 62)
                    })
                    .rounding(Rounding::same(6.0));
                    if ui.add(btn).clicked() {
                        config.office_days[idx] = !config.office_days[idx];
                        actions.push(SettingsAction::ConfigChanged);
                    }
                }
            });
        });
    });
}

fn render_general_page(
    ui: &mut egui::Ui,
    config: &mut AppConfig,
    actions: &mut Vec<SettingsAction>,
) {
    section_label(ui, "Startup & Menu Bar");
    card_frame().show(ui, |ui| {
        ui.horizontal(|ui| {
            ui.label("Launch LookCraft automatically at login");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if toggle_switch(ui, &mut config.launch_at_login).changed() {
                    actions.push(SettingsAction::LaunchAtLoginChanged(config.launch_at_login));
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Show break countdown in menu bar");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if toggle_switch(ui, &mut config.show_timer_in_menu_bar).changed() {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Start hidden in menu bar");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if toggle_switch(ui, &mut config.start_hidden).changed() {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
    });
}

fn render_smart_pause_page(
    ui: &mut egui::Ui,
    config: &mut AppConfig,
    idle_secs: u64,
    active_meeting: Option<&str>,
    actions: &mut Vec<SettingsAction>,
) {
    section_label(ui, "Automatic Pause");
    card_frame().show(ui, |ui| {
        ui.horizontal(|ui| {
            ui.label("Enable Smart Pause");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if toggle_switch(ui, &mut config.smart_pause_enabled).changed() {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Pause when idle for");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                ui.label(egui::RichText::new("seconds").color(Palette::TEXT_SECONDARY));
                if ui
                    .add(
                        egui::DragValue::new(&mut config.idle_pause_threshold_secs)
                            .range(15..=900),
                    )
                    .changed()
                {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Pause automatically during video calls & meetings");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if toggle_switch(ui, &mut config.pause_on_meetings).changed() {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
    });

    ui.add_space(12.0);
    section_label(ui, "Live Detection Status");
    card_frame().show(ui, |ui| {
        ui.horizontal(|ui| {
            ui.label("System idle time");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                ui.label(
                    egui::RichText::new(format!("{idle_secs}s"))
                        .color(Palette::TEXT_SECONDARY),
                );
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Detected meeting app");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                ui.label(
                    egui::RichText::new(active_meeting.unwrap_or("None"))
                        .color(Palette::TEXT_SECONDARY),
                );
            });
        });
    });
}

fn render_wellness_page(
    ui: &mut egui::Ui,
    config: &mut AppConfig,
    actions: &mut Vec<SettingsAction>,
) {
    section_label(ui, "Gentle Reminders");
    card_frame().show(ui, |ui| {
        ui.horizontal(|ui| {
            ui.label("Blink reminder");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if toggle_switch(ui, &mut config.blink_reminder_enabled).changed() {
                    actions.push(SettingsAction::ConfigChanged);
                }
                ui.add_space(8.0);
                ui.label(egui::RichText::new("mins").color(Palette::TEXT_SECONDARY));
                if ui
                    .add(egui::DragValue::new(&mut config.blink_interval_mins).range(1..=60))
                    .changed()
                {
                    actions.push(SettingsAction::ConfigChanged);
                }
                ui.label(egui::RichText::new("Every").color(Palette::TEXT_SECONDARY));
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Posture check reminder");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if toggle_switch(ui, &mut config.posture_reminder_enabled).changed() {
                    actions.push(SettingsAction::ConfigChanged);
                }
                ui.add_space(8.0);
                ui.label(egui::RichText::new("mins").color(Palette::TEXT_SECONDARY));
                if ui
                    .add(egui::DragValue::new(&mut config.posture_interval_mins).range(5..=120))
                    .changed()
                {
                    actions.push(SettingsAction::ConfigChanged);
                }
                ui.label(egui::RichText::new("Every").color(Palette::TEXT_SECONDARY));
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Verify macOS notification delivery");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui.button("Test Notification").clicked() {
                    actions.push(SettingsAction::TestWellnessNotification);
                }
            });
        });
    });
}

fn render_alerts_page(
    ui: &mut egui::Ui,
    config: &mut AppConfig,
    actions: &mut Vec<SettingsAction>,
) {
    section_label(ui, "Pre-Break Nudges");
    card_frame().show(ui, |ui| {
        ui.horizontal(|ui| {
            ui.label("Show pre-break nudge before screen locks");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if toggle_switch(ui, &mut config.pre_break_nudge_enabled).changed() {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Nudge lead time");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                ui.label(egui::RichText::new("seconds before break").color(Palette::TEXT_SECONDARY));
                if ui
                    .add(egui::DragValue::new(&mut config.pre_break_nudge_secs).range(5..=60))
                    .changed()
                {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Preview pre-break nudge");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui.button("Test Nudge").clicked() {
                    actions.push(SettingsAction::TestPreBreakNudge);
                }
            });
        });
    });
}

fn render_sounds_page(
    ui: &mut egui::Ui,
    config: &mut AppConfig,
    actions: &mut Vec<SettingsAction>,
) {
    section_label(ui, "Sound Effects");
    card_frame().show(ui, |ui| {
        ui.horizontal(|ui| {
            ui.label("Play gentle chime on break start and end");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if toggle_switch(ui, &mut config.sounds_enabled).changed() {
                    actions.push(SettingsAction::ConfigChanged);
                }
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Break start sound");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui.button("Preview").clicked() {
                    actions.push(SettingsAction::PreviewSound(config.break_start_sound.clone()));
                }
                egui::ComboBox::from_id_salt("start_sound")
                    .selected_text(&config.break_start_sound)
                    .width(120.0)
                    .show_ui(ui, |ui| {
                        for &s in MACOS_SOUNDS {
                            if ui
                                .selectable_value(
                                    &mut config.break_start_sound,
                                    s.to_string(),
                                    s,
                                )
                                .clicked()
                            {
                                actions.push(SettingsAction::ConfigChanged);
                            }
                        }
                    });
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Break end sound");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui.button("Preview").clicked() {
                    actions.push(SettingsAction::PreviewSound(config.break_end_sound.clone()));
                }
                egui::ComboBox::from_id_salt("end_sound")
                    .selected_text(&config.break_end_sound)
                    .width(120.0)
                    .show_ui(ui, |ui| {
                        for &s in MACOS_SOUNDS {
                            if ui
                                .selectable_value(
                                    &mut config.break_end_sound,
                                    s.to_string(),
                                    s,
                                )
                                .clicked()
                            {
                                actions.push(SettingsAction::ConfigChanged);
                            }
                        }
                    });
            });
        });
    });
}

fn render_shortcuts_page(ui: &mut egui::Ui, config: &AppConfig) {
    section_label(ui, "Break Screen & Controls");
    card_frame().show(ui, |ui| {
        ui.horizontal(|ui| {
            ui.label("Double-tap Escape on break screen");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                ui.label(
                    egui::RichText::new(config.double_escape_action.label())
                        .color(Palette::TEXT_SECONDARY),
                );
            });
        });
        card_separator(ui);
        ui.horizontal(|ui| {
            ui.label("Menu Bar quick controls");
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                ui.label(
                    egui::RichText::new("Break Now, Pause, Snooze +5m, Settings")
                        .color(Palette::TEXT_SECONDARY),
                );
            });
        });
    });
}

fn render_phone_sync_page(ui: &mut egui::Ui) {
    section_label(ui, "iPhone Sync");
    card_frame().show(ui, |ui| {
        ui.label(
            egui::RichText::new("Standalone Mac Mode")
                .strong()
                .color(Palette::TEXT_PRIMARY),
        );
        ui.add_space(4.0);
        ui.label(
            egui::RichText::new(
                "LookCraft runs locally on your Mac with zero cloud telemetry. Companion iPhone break sync is not paired on this machine.",
            )
            .color(Palette::TEXT_SECONDARY),
        );
    });
}

fn render_automation_page(ui: &mut egui::Ui) {
    section_label(ui, "Automation & Scripting");
    card_frame().show(ui, |ui| {
        ui.label(
            egui::RichText::new("Local Configuration & CLI")
                .strong()
                .color(Palette::TEXT_PRIMARY),
        );
        ui.add_space(4.0);
        ui.label(
            egui::RichText::new(
                "Settings are stored atomically at ~/Library/Application Support/LookCraft/config.json. Launch-at-login uses ~/Library/LaunchAgents/com.lookcraft.app.plist.",
            )
            .color(Palette::TEXT_SECONDARY),
        );
    });
}

fn render_about_page(ui: &mut egui::Ui) {
    section_label(ui, "LookCraft");
    card_frame().show(ui, |ui| {
        ui.label(
            egui::RichText::new("LookCraft v0.2.0")
                .size(16.0)
                .strong()
                .color(Palette::TEXT_PRIMARY),
        );
        ui.add_space(4.0);
        ui.label(
            egui::RichText::new(
                "Native macOS eye-care and break reminder built in Rust. Protects your focus and vision with the 20-20-20 rule, Smart Pause, Office Hours, and customizable break screens.",
            )
            .color(Palette::TEXT_SECONDARY),
        );
    });
}

/// Render the full Settings window (sidebar + central panel).
pub fn render_settings_window(
    ctx: &egui::Context,
    state: &mut SettingsUiState,
    config: &mut AppConfig,
    engine: &BreakEngine,
    idle_secs: u64,
    active_meeting: Option<&str>,
) -> Vec<SettingsAction> {
    let mut actions = Vec::new();

    egui::SidePanel::left("sidebar")
        .exact_width(214.0)
        .resizable(false)
        .frame(
            egui::Frame::none()
                .fill(Palette::SIDEBAR_BG)
                .stroke(Stroke::new(1.0, Palette::SIDEBAR_BORDER))
                .inner_margin(Margin::symmetric(10.0, 12.0)),
        )
        .show(ctx, |ui| {
            nav_button(ui, state, SidebarItem::General);

            sidebar_group_label(ui, "Focus & Wellbeing");
            nav_button(ui, state, SidebarItem::ScreenBreaks);
            nav_button(ui, state, SidebarItem::SmartPause);
            nav_button(ui, state, SidebarItem::WellnessReminders);

            sidebar_group_label(ui, "Behavior & Feedback");
            nav_button(ui, state, SidebarItem::AlertsNudges);
            nav_button(ui, state, SidebarItem::Sounds);
            nav_button(ui, state, SidebarItem::KeyboardShortcuts);

            sidebar_group_label(ui, "Integrations");
            nav_button(ui, state, SidebarItem::PhoneSync);
            nav_button(ui, state, SidebarItem::Automation);

            sidebar_group_label(ui, "LookCraft");
            nav_button(ui, state, SidebarItem::About);

            ui.with_layout(egui::Layout::bottom_up(egui::Align::LEFT), |ui| {
                ui.horizontal(|ui| {
                    if ui.small_button("Break Now").clicked() {
                        actions.push(SettingsAction::BreakNow);
                    }
                    if ui.small_button("Long Break").clicked() {
                        actions.push(SettingsAction::LongBreakNow);
                    }
                });
                ui.add_space(4.0);
                ui.horizontal(|ui| {
                    ui.label(
                        egui::RichText::new(format_mm_ss(engine.remaining_secs))
                            .monospace()
                            .strong()
                            .color(Palette::TEXT_PRIMARY),
                    );
                    let pause_lbl = if engine.is_paused() { "Resume" } else { "Pause" };
                    if ui.small_button(pause_lbl).clicked() {
                        actions.push(SettingsAction::TogglePause);
                    }
                    if ui.small_button("Reset").clicked() {
                        actions.push(SettingsAction::ResetTimer);
                    }
                });
                ui.add_space(2.0);
                let status_text = match &engine.mode {
                    AppMode::Working => "Working".to_string(),
                    AppMode::Paused { .. } => "Paused".to_string(),
                    AppMode::SmartPaused { reason } => match reason {
                        SmartPauseReason::Idle => "Smart Paused (Idle)".to_string(),
                        SmartPauseReason::Meeting(app) => format!("Paused ({app})"),
                    },
                    AppMode::OutsideOfficeHours => "Outside Office Hours".to_string(),
                    AppMode::Break { .. } => "In Break".to_string(),
                };
                ui.label(
                    egui::RichText::new(status_text)
                        .size(11.0)
                        .color(Palette::TEXT_MUTED),
                );
            });
        });

    egui::CentralPanel::default()
        .frame(
            egui::Frame::none()
                .fill(Palette::PANEL_BG)
                .inner_margin(Margin::symmetric(22.0, 16.0)),
        )
        .show(ctx, |ui| {
            // Header bar (supports < Screen Breaks back button on sub-pages)
            if state.selected_nav == SidebarItem::ScreenBreaks
                && state.screen_breaks_subpage != ScreenBreaksSubPage::Main
            {
                let (sub_title, sub_icon) = match state.screen_breaks_subpage {
                    ScreenBreaksSubPage::CustomizeBreakScreen => {
                        ("Customize break screen", BadgeIcon::Brush)
                    }
                    ScreenBreaksSubPage::LongBreaks => ("Long breaks", BadgeIcon::LongBreak),
                    ScreenBreaksSubPage::OfficeHours => ("Office hours", BadgeIcon::OfficeHours),
                    ScreenBreaksSubPage::Main => ("Screen Breaks", BadgeIcon::EyeLeaf),
                };
                ui.horizontal(|ui| {
                    if ui
                        .button(
                            egui::RichText::new("< Screen Breaks")
                                .size(13.0)
                                .color(Palette::ACCENT_BLUE),
                        )
                        .clicked()
                    {
                        state.screen_breaks_subpage = ScreenBreaksSubPage::Main;
                    }
                    ui.add_space(10.0);
                    paint_badge_icon(ui, 22.0, Palette::BADGE_PURPLE, sub_icon);
                    ui.add_space(6.0);
                    ui.heading(
                        egui::RichText::new(sub_title)
                            .size(18.0)
                            .strong()
                            .color(Palette::TEXT_PRIMARY),
                    );
                });
            } else {
                let (title, badge_color, icon) = nav_meta(state.selected_nav);
                ui.horizontal(|ui| {
                    paint_badge_icon(ui, 22.0, badge_color, icon);
                    ui.add_space(8.0);
                    ui.heading(
                        egui::RichText::new(title)
                            .size(18.0)
                            .strong()
                            .color(Palette::TEXT_PRIMARY),
                    );
                });
            }

            ui.add_space(14.0);

            egui::ScrollArea::vertical().show(ui, |ui| match state.selected_nav {
                SidebarItem::ScreenBreaks => match state.screen_breaks_subpage {
                    ScreenBreaksSubPage::Main => {
                        render_screen_breaks_main(ui, state, config, engine, &mut actions);
                    }
                    ScreenBreaksSubPage::CustomizeBreakScreen => {
                        render_customize_break_screen(ui, config, &mut actions);
                    }
                    ScreenBreaksSubPage::LongBreaks => {
                        render_long_breaks_page(ui, config, &mut actions);
                    }
                    ScreenBreaksSubPage::OfficeHours => {
                        render_office_hours_page(ui, config, &mut actions);
                    }
                },
                SidebarItem::General => render_general_page(ui, config, &mut actions),
                SidebarItem::SmartPause => {
                    render_smart_pause_page(ui, config, idle_secs, active_meeting, &mut actions)
                }
                SidebarItem::WellnessReminders => render_wellness_page(ui, config, &mut actions),
                SidebarItem::AlertsNudges => render_alerts_page(ui, config, &mut actions),
                SidebarItem::Sounds => render_sounds_page(ui, config, &mut actions),
                SidebarItem::KeyboardShortcuts => render_shortcuts_page(ui, config),
                SidebarItem::PhoneSync => render_phone_sync_page(ui),
                SidebarItem::Automation => render_automation_page(ui),
                SidebarItem::About => render_about_page(ui),
            });
        });

    actions
}
