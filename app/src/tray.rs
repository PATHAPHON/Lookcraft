use tray_icon::menu::{Menu, MenuEvent, MenuItem, PredefinedMenuItem};
use tray_icon::{Icon, TrayIcon, TrayIconBuilder};

const ID_STATUS: &str = "status";
const ID_BREAK_NOW: &str = "break_now";
const ID_LONG_BREAK_NOW: &str = "long_break_now";
const ID_TOGGLE_PAUSE: &str = "toggle_pause";
const ID_PAUSE_15: &str = "pause_15";
const ID_PAUSE_30: &str = "pause_30";
const ID_PAUSE_60: &str = "pause_60";
const ID_SNOOZE_5: &str = "snooze_5";
const ID_OPEN_SETTINGS: &str = "open_settings";
const ID_QUIT: &str = "quit";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TrayAction {
    BreakNow,
    LongBreakNow,
    TogglePause,
    PauseForMinutes(u64),
    Snooze5Min,
    OpenSettings,
    Quit,
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct CachedTrayState {
    title: String,
    status_line: String,
    is_paused: bool,
    in_break: bool,
}

pub struct TrayController {
    tray_icon: TrayIcon,
    status_item: MenuItem,
    break_now_item: MenuItem,
    long_break_item: MenuItem,
    toggle_pause_item: MenuItem,
    pause_15_item: MenuItem,
    pause_30_item: MenuItem,
    pause_60_item: MenuItem,
    snooze_5_item: MenuItem,
    open_settings_item: MenuItem,
    quit_item: MenuItem,
    last_state: Option<CachedTrayState>,
}

impl TrayController {
    /// Create the macOS menu bar tray icon and its context menu.
    pub fn new() -> Result<Self, String> {
        let icon = build_eye_icon()?;

        let status_item = MenuItem::with_id(ID_STATUS, "LookCraft — Working", false, None);
        let break_now_item = MenuItem::with_id(ID_BREAK_NOW, "Break Now", true, None);
        let long_break_item =
            MenuItem::with_id(ID_LONG_BREAK_NOW, "Start Long Break", true, None);
        let toggle_pause_item = MenuItem::with_id(ID_TOGGLE_PAUSE, "Pause", true, None);
        let pause_15_item = MenuItem::with_id(ID_PAUSE_15, "Pause for 15 min", true, None);
        let pause_30_item = MenuItem::with_id(ID_PAUSE_30, "Pause for 30 min", true, None);
        let pause_60_item = MenuItem::with_id(ID_PAUSE_60, "Pause for 1 hour", true, None);
        let snooze_5_item = MenuItem::with_id(ID_SNOOZE_5, "Snooze +5 min", true, None);
        let open_settings_item =
            MenuItem::with_id(ID_OPEN_SETTINGS, "Open Settings...", true, None);
        let quit_item = MenuItem::with_id(ID_QUIT, "Quit LookCraft", true, None);

        let sep1 = PredefinedMenuItem::separator();
        let sep2 = PredefinedMenuItem::separator();
        let sep3 = PredefinedMenuItem::separator();
        let sep4 = PredefinedMenuItem::separator();

        let menu = Menu::new();
        menu.append_items(&[
            &status_item,
            &sep1,
            &break_now_item,
            &long_break_item,
            &sep2,
            &toggle_pause_item,
            &pause_15_item,
            &pause_30_item,
            &pause_60_item,
            &snooze_5_item,
            &sep3,
            &open_settings_item,
            &sep4,
            &quit_item,
        ])
        .map_err(|e| format!("Failed to populate tray menu: {e}"))?;

        let tray_icon = TrayIconBuilder::new()
            .with_menu(Box::new(menu))
            .with_tooltip("LookCraft")
            .with_icon(icon)
            .with_icon_as_template(true)
            .build()
            .map_err(|e| format!("Failed to create tray icon: {e}"))?;

        Ok(Self {
            tray_icon,
            status_item,
            break_now_item,
            long_break_item,
            toggle_pause_item,
            pause_15_item,
            pause_30_item,
            pause_60_item,
            snooze_5_item,
            open_settings_item,
            quit_item,
            last_state: None,
        })
    }

    /// Update menu bar title and menu item labels/enabled states only when changed.
    pub fn update_status(
        &mut self,
        title: &str,
        status_line: &str,
        is_paused: bool,
        in_break: bool,
    ) {
        let next = CachedTrayState {
            title: title.to_string(),
            status_line: status_line.to_string(),
            is_paused,
            in_break,
        };
        if self.last_state.as_ref() == Some(&next) {
            return;
        }

        if title.is_empty() {
            self.tray_icon.set_title::<&str>(None);
        } else {
            self.tray_icon.set_title(Some(title));
        }

        self.status_item.set_text(status_line);
        self.toggle_pause_item
            .set_text(if is_paused { "Resume" } else { "Pause" });
        self.break_now_item.set_enabled(!in_break);
        self.long_break_item.set_enabled(!in_break);
        self.toggle_pause_item.set_enabled(!in_break);
        self.pause_15_item.set_enabled(!in_break);
        self.pause_30_item.set_enabled(!in_break);
        self.pause_60_item.set_enabled(!in_break);

        self.last_state = Some(next);
    }

    /// Drain all pending tray menu events and map them to `TrayAction` values.
    pub fn poll_events(&self) -> Vec<TrayAction> {
        let mut actions = Vec::new();
        while let Ok(event) = MenuEvent::receiver().try_recv() {
            let id = event.id();
            if id == self.break_now_item.id() {
                actions.push(TrayAction::BreakNow);
            } else if id == self.long_break_item.id() {
                actions.push(TrayAction::LongBreakNow);
            } else if id == self.toggle_pause_item.id() {
                actions.push(TrayAction::TogglePause);
            } else if id == self.pause_15_item.id() {
                actions.push(TrayAction::PauseForMinutes(15));
            } else if id == self.pause_30_item.id() {
                actions.push(TrayAction::PauseForMinutes(30));
            } else if id == self.pause_60_item.id() {
                actions.push(TrayAction::PauseForMinutes(60));
            } else if id == self.snooze_5_item.id() {
                actions.push(TrayAction::Snooze5Min);
            } else if id == self.open_settings_item.id() {
                actions.push(TrayAction::OpenSettings);
            } else if id == self.quit_item.id() {
                actions.push(TrayAction::Quit);
            }
        }
        actions
    }
}

/// Generate a 32x32 RGBA template eye icon for the macOS menu bar.
fn build_eye_icon() -> Result<Icon, String> {
    let rgba = generate_eye_rgba(32);
    Icon::from_rgba(rgba, 32, 32).map_err(|e| format!("Failed to build tray icon bitmap: {e}"))
}

fn generate_eye_rgba(size: u32) -> Vec<u8> {
    let mut rgba = vec![0u8; (size * size * 4) as usize];
    let center = (size as f32 - 1.0) * 0.5;
    let half_w = size as f32 * 0.42;
    let max_eye_h = size as f32 * 0.25;

    for y in 0..size {
        for x in 0..size {
            let dx = x as f32 - center;
            let dy = y as f32 - center;
            let nx = dx / half_w;

            let mut alpha = 0.0f32;

            // Almond eye outline: y = +/- max_eye_h * (1 - nx^2)
            if nx.abs() <= 1.08 {
                let clamped_nx = nx.clamp(-1.0, 1.0);
                let curve_y = max_eye_h * (1.0 - clamped_nx * clamped_nx);
                let dist_to_outline = (dy.abs() - curve_y).abs();
                let stroke = 1.35f32;
                if dist_to_outline <= stroke + 0.8 {
                    let a = ((stroke + 0.8 - dist_to_outline) / 1.1).clamp(0.0, 1.0);
                    alpha = alpha.max(a);
                }
            }

            // Center iris/pupil
            let r = (dx * dx + dy * dy).sqrt();
            let pupil_r = size as f32 * 0.14;
            if r <= pupil_r + 0.8 {
                let a = ((pupil_r + 0.8 - r) / 1.0).clamp(0.0, 1.0);
                alpha = alpha.max(a);
            }

            let idx = ((y * size + x) * 4) as usize;
            // Black template pixel; macOS tints template icons automatically.
            rgba[idx] = 0;
            rgba[idx + 1] = 0;
            rgba[idx + 2] = 0;
            rgba[idx + 3] = (alpha * 255.0).round() as u8;
        }
    }
    rgba
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn eye_icon_rgba_has_expected_dimensions_and_non_empty_pixels() {
        let rgba = generate_eye_rgba(32);
        assert_eq!(rgba.len(), 32 * 32 * 4);
        let non_zero_alpha = rgba.iter().skip(3).step_by(4).filter(|&&a| a > 0).count();
        assert!(non_zero_alpha > 40, "expected visible eye icon pixels");
    }
}
