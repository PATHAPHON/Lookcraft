mod config;
mod engine;
mod macos;
mod tray;
mod ui;

use config::AppConfig;
use eframe::egui;
use engine::{AppMode, BreakEngine, EngineEvent, SmartPauseReason, WellnessKind};
use macos::SystemStatus;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tray::{TrayAction, TrayController};
use ui::break_screen::BreakAction;
use ui::settings::{SettingsAction, SettingsUiState};

struct LookCraftApp {
    config: AppConfig,
    engine: BreakEngine,
    system_status: Arc<Mutex<SystemStatus>>,
    tray: Option<TrayController>,
    ui_state: SettingsUiState,
    window_visible: bool,
    was_visible_before_break: bool,
    allow_quit: bool,
    screenshot_path: Option<PathBuf>,
    frame_count: u64,
    screenshot_requested: bool,
}

impl LookCraftApp {
    fn new(
        cc: &eframe::CreationContext<'_>,
        mut config: AppConfig,
        screenshot_path: Option<PathBuf>,
        screenshot_break: bool,
    ) -> Self {
        let is_screenshot = screenshot_path.is_some();

        ui::install_apple_fonts(&cc.egui_ctx);
        if !is_screenshot {
            macos::apply_vibrancy_to_window(cc);
        }

        // Sync launch_at_login with actual LaunchAgent state on startup
        if !is_screenshot {
            config.launch_at_login = macos::is_launch_at_login();
        }

        let mut engine = BreakEngine::new(&config);
        if screenshot_break {
            engine.mode = AppMode::Break {
                is_long: false,
                elapsed_secs: 12.0,
                total_secs: config.break_duration_secs as f64,
            };
        }
        let system_status = if is_screenshot {
            Arc::new(Mutex::new(SystemStatus {
                idle_secs: 0,
                active_meeting: None,
            }))
        } else {
            macos::start_system_monitor()
        };

        let tray = if is_screenshot {
            None
        } else {
            match TrayController::new() {
                Ok(t) => Some(t),
                Err(err) => {
                    eprintln!("Warning: failed to initialize menu bar tray: {err}");
                    None
                }
            }
        };

        // Background 500ms ticker so timers, smart pause, and break popups fire even when hidden
        if !is_screenshot {
            let ctx = cc.egui_ctx.clone();
            std::thread::Builder::new()
                .name("lookcraft-ticker".to_string())
                .spawn(move || loop {
                    std::thread::sleep(Duration::from_millis(500));
                    ctx.request_repaint();
                })
                .ok();
        }

        let window_visible = is_screenshot || !config.start_hidden;

        Self {
            config,
            engine,
            system_status,
            tray,
            ui_state: SettingsUiState::default(),
            window_visible,
            was_visible_before_break: window_visible,
            allow_quit: false,
            screenshot_path,
            frame_count: 0,
            screenshot_requested: false,
        }
    }

    fn handle_events(&mut self, ctx: &egui::Context, events: Vec<EngineEvent>) {
        for event in events {
            match event {
                EngineEvent::PreBreakNudge { secs_remaining } => {
                    macos::send_notification(
                        "LookCraft",
                        "Break coming up",
                        &format!("Eye break starting in {secs_remaining} seconds."),
                    );
                    if self.config.sounds_enabled {
                        macos::play_sound("Tink");
                    }
                }
                EngineEvent::BreakStarted { is_long: _ } => {
                    self.was_visible_before_break = self.window_visible;
                    self.window_visible = true;
                    ctx.send_viewport_cmd(egui::ViewportCommand::Visible(true));
                    ctx.send_viewport_cmd(egui::ViewportCommand::Minimized(false));
                    ctx.send_viewport_cmd(egui::ViewportCommand::Decorations(false));
                    ctx.send_viewport_cmd(egui::ViewportCommand::WindowLevel(
                        egui::WindowLevel::AlwaysOnTop,
                    ));
                    ctx.send_viewport_cmd(egui::ViewportCommand::Fullscreen(true));
                    ctx.send_viewport_cmd(egui::ViewportCommand::Focus);

                    if self.config.sounds_enabled {
                        macos::play_sound(&self.config.break_start_sound);
                    }
                    if self.config.lock_mac_on_break {
                        macos::lock_screen();
                    }
                }
                EngineEvent::BreakEnded {
                    is_long: _,
                    skipped: _,
                } => {
                    ctx.send_viewport_cmd(egui::ViewportCommand::Fullscreen(false));
                    ctx.send_viewport_cmd(egui::ViewportCommand::Decorations(true));
                    ctx.send_viewport_cmd(egui::ViewportCommand::WindowLevel(
                        egui::WindowLevel::Normal,
                    ));
                    if !self.was_visible_before_break {
                        self.window_visible = false;
                        ctx.send_viewport_cmd(egui::ViewportCommand::Visible(false));
                    }
                    if self.config.sounds_enabled {
                        macos::play_sound(&self.config.break_end_sound);
                    }
                }
                EngineEvent::WellnessReminder { kind } => {
                    let (subtitle, body) = match kind {
                        WellnessKind::Blink => (
                            "Blink Reminder",
                            "Take a moment to blink gently and rest your eyes.",
                        ),
                        WellnessKind::Posture => (
                            "Posture Check",
                            "Relax your shoulders, sit tall, and unclench your jaw.",
                        ),
                    };
                    macos::send_notification("LookCraft", subtitle, body);
                    if self.config.sounds_enabled {
                        macos::play_sound("Tink");
                    }
                }
            }
        }
    }

    fn poll_tray(&mut self, ctx: &egui::Context) {
        let actions = match self.tray.as_ref() {
            Some(tray) => tray.poll_events(),
            None => return,
        };

        for action in actions {
            match action {
                TrayAction::BreakNow => {
                    let ev = self.engine.start_break(&self.config, Some(false));
                    self.handle_events(ctx, vec![ev]);
                }
                TrayAction::LongBreakNow => {
                    let ev = self.engine.start_break(&self.config, Some(true));
                    self.handle_events(ctx, vec![ev]);
                }
                TrayAction::TogglePause => {
                    self.engine.toggle_pause();
                }
                TrayAction::PauseForMinutes(mins) => {
                    self.engine.pause_for_minutes(mins);
                }
                TrayAction::Snooze5Min => {
                    if let Some(ev) = self.engine.snooze_break(&mut self.config, 5) {
                        let _ = self.config.save();
                        self.handle_events(ctx, vec![ev]);
                    }
                }
                TrayAction::OpenSettings => {
                    self.window_visible = true;
                    ctx.send_viewport_cmd(egui::ViewportCommand::Visible(true));
                    ctx.send_viewport_cmd(egui::ViewportCommand::Minimized(false));
                    ctx.send_viewport_cmd(egui::ViewportCommand::Focus);
                }
                TrayAction::Quit => {
                    self.allow_quit = true;
                    ctx.send_viewport_cmd(egui::ViewportCommand::Close);
                }
            }
        }

        if let Some(tray) = self.tray.as_mut() {
            let formatted = self.engine.formatted_remaining();
            let title = if self.config.show_timer_in_menu_bar {
                match &self.engine.mode {
                    AppMode::Working => format!(" {formatted}"),
                    AppMode::Break { .. } => format!(" Break {formatted}"),
                    AppMode::Paused { .. } => " Paused".to_string(),
                    AppMode::SmartPaused { .. } => " Smart Paused".to_string(),
                    AppMode::OutsideOfficeHours => " Off Hours".to_string(),
                }
            } else {
                String::new()
            };

            let status_line = match &self.engine.mode {
                AppMode::Working => format!("Next break in {formatted}"),
                AppMode::Break { is_long, .. } => {
                    if *is_long {
                        format!("Long break ({formatted})")
                    } else {
                        format!("Eye break ({formatted})")
                    }
                }
                AppMode::Paused { resume_at } => match resume_at {
                    Some(dt) => format!("Paused until {}", dt.format("%H:%M")),
                    None => "Paused".to_string(),
                },
                AppMode::SmartPaused { reason } => match reason {
                    SmartPauseReason::Idle => "Smart Paused (Idle)".to_string(),
                    SmartPauseReason::Meeting(app) => format!("Smart Paused ({app})"),
                },
                AppMode::OutsideOfficeHours => "Outside Office Hours".to_string(),
            };

            tray.update_status(
                &title,
                &status_line,
                self.engine.is_paused(),
                self.engine.is_in_break(),
            );
        }
    }

    fn handle_screenshot(&mut self, ctx: &egui::Context) {
        let Some(ref path) = self.screenshot_path else {
            return;
        };
        self.frame_count += 1;
        if self.frame_count >= 120 && !self.screenshot_requested {
            self.screenshot_requested = true;
            ctx.send_viewport_cmd(egui::ViewportCommand::Screenshot(egui::UserData::default()));
        }
        let mut saved = false;
        ctx.input(|i| {
            for event in &i.raw.events {
                if let egui::Event::Screenshot { image, .. } = event {
                    let size = image.size;
                    let rgba: Vec<u8> = image.pixels.iter().flat_map(|c| c.to_array()).collect();
                    if let Some(parent) = path.parent() {
                        if !parent.as_os_str().is_empty() {
                            let _ = std::fs::create_dir_all(parent);
                        }
                    }
                    let _ = image::save_buffer(
                        path,
                        &rgba,
                        size[0] as u32,
                        size[1] as u32,
                        image::ColorType::Rgba8,
                    );
                    saved = true;
                }
            }
        });
        if saved {
            self.allow_quit = true;
            ctx.send_viewport_cmd(egui::ViewportCommand::Close);
        }
    }
}

impl eframe::App for LookCraftApp {
    fn clear_color(&self, _visuals: &egui::Visuals) -> [f32; 4] {
        if self.engine.is_in_break() {
            [0.0, 0.0, 0.0, 0.0]
        } else {
            [24.0 / 255.0, 24.0 / 255.0, 30.0 / 255.0, 1.0]
        }
    }

    fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        // Intercept window close button to hide to Menu Bar unless Quit was clicked
        if ctx.input(|i| i.viewport().close_requested())
            && !self.allow_quit
            && self.screenshot_path.is_none()
        {
            ctx.send_viewport_cmd(egui::ViewportCommand::CancelClose);
            if !self.engine.is_in_break() {
                self.window_visible = false;
                ctx.send_viewport_cmd(egui::ViewportCommand::Visible(false));
            }
        }

        // Read latest system status (idle & active meeting)
        let (idle_secs, active_meeting) = match self.system_status.lock() {
            Ok(guard) => (guard.idle_secs, guard.active_meeting.clone()),
            Err(_) => (0, None),
        };

        // Tick break engine (skip ticking in screenshot mode so timer stays clean)
        if self.screenshot_path.is_none() {
            let events = self
                .engine
                .tick(&mut self.config, idle_secs, active_meeting.as_deref());
            self.handle_events(ctx, events);
        }

        // Poll menu bar tray actions and update status
        self.poll_tray(ctx);

        // Listen for Escape double-tap during Break
        if self.engine.is_in_break() && ctx.input(|i| i.key_pressed(egui::Key::Escape)) {
            if let Some(ev) = self.engine.register_escape_press(&mut self.config) {
                let _ = self.config.save();
                self.handle_events(ctx, vec![ev]);
            }
        }

        // Render active break overlay or settings window
        if let AppMode::Break {
            is_long,
            elapsed_secs,
            total_secs,
        } = self.engine.mode
        {
            if let Some(action) = ui::break_screen::render_break_screen(
                ctx,
                &self.config,
                &self.engine,
                is_long,
                elapsed_secs,
                total_secs,
            ) {
                match action {
                    BreakAction::Snooze(mins) => {
                        if let Some(ev) = self.engine.snooze_break(&mut self.config, mins) {
                            let _ = self.config.save();
                            self.handle_events(ctx, vec![ev]);
                        }
                    }
                    BreakAction::Skip => {
                        if let Some(ev) = self.engine.skip_break(&self.config) {
                            self.handle_events(ctx, vec![ev]);
                        }
                    }
                    BreakAction::EndEarly => {
                        if let Some(ev) = self.engine.end_break_early(&self.config) {
                            self.handle_events(ctx, vec![ev]);
                        }
                    }
                }
            }
        } else if self.window_visible || self.screenshot_path.is_some() {
            let actions = ui::settings::render_settings_window(
                ctx,
                &mut self.ui_state,
                &mut self.config,
                &self.engine,
                idle_secs,
                active_meeting.as_deref(),
            );
            for action in actions {
                match action {
                    SettingsAction::ConfigChanged => {
                        let _ = self.config.save();
                    }
                    SettingsAction::LaunchAtLoginChanged(enabled) => {
                        if let Err(err) = macos::set_launch_at_login(enabled) {
                            eprintln!("Failed to update Launch at Login: {err}");
                        }
                        let _ = self.config.save();
                    }
                    SettingsAction::TestWellnessNotification => {
                        macos::send_notification(
                            "LookCraft",
                            "Wellness Reminder",
                            "Blink gently and check your posture.",
                        );
                        if self.config.sounds_enabled {
                            macos::play_sound("Tink");
                        }
                    }
                    SettingsAction::TestPreBreakNudge => {
                        macos::send_notification(
                            "LookCraft",
                            "Pre-Break Nudge",
                            &format!(
                                "Eye break starting in {} seconds.",
                                self.config.pre_break_nudge_secs
                            ),
                        );
                        if self.config.sounds_enabled {
                            macos::play_sound("Tink");
                        }
                    }
                    SettingsAction::PreviewSound(sound_name) => {
                        macos::play_sound(&sound_name);
                    }
                    SettingsAction::BreakNow => {
                        let ev = self.engine.start_break(&self.config, Some(false));
                        self.handle_events(ctx, vec![ev]);
                    }
                    SettingsAction::LongBreakNow => {
                        let ev = self.engine.start_break(&self.config, Some(true));
                        self.handle_events(ctx, vec![ev]);
                    }
                    SettingsAction::TogglePause => {
                        self.engine.toggle_pause();
                    }
                    SettingsAction::ResetTimer => {
                        self.engine.reset_timer(&self.config);
                    }
                }
            }
        }

        // 60fps during staggered break fade-in (first 1.4s), 30fps during rest of break, 2Hz idle
        if let AppMode::Break { elapsed_secs, .. } = self.engine.mode {
            if elapsed_secs < 1.4 {
                ctx.request_repaint_after(Duration::from_millis(16));
            } else {
                ctx.request_repaint_after(Duration::from_millis(33));
            }
        } else if self.screenshot_path.is_some() {
            ctx.request_repaint_after(Duration::from_millis(33));
        } else {
            ctx.request_repaint_after(Duration::from_millis(500));
        }

        self.handle_screenshot(ctx);
    }
}

fn parse_screenshot_args() -> (Option<PathBuf>, bool) {
    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        if arg == "--screenshot" {
            return (args.next().map(PathBuf::from), false);
        }
        if arg == "--screenshot-break" {
            return (args.next().map(PathBuf::from), true);
        }
    }
    (None, false)
}

fn main() -> eframe::Result<()> {
    let (screenshot_path, screenshot_break) = parse_screenshot_args();
    let config = AppConfig::load();
    let start_visible = screenshot_path.is_some() || !config.start_hidden;
    let initial_size = if screenshot_break {
        [1280.0, 800.0]
    } else {
        [900.0, 760.0]
    };

    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default()
            .with_inner_size(initial_size)
            .with_title("LookCraft")
            .with_transparent(true)
            .with_visible(start_visible),
        ..Default::default()
    };

    eframe::run_native(
        "LookCraft",
        options,
        Box::new(move |cc| {
            Ok(Box::new(LookCraftApp::new(
                cc,
                config,
                screenshot_path,
                screenshot_break,
            )))
        }),
    )
}
