use chrono::Local;
use serde::{Deserialize, Serialize};
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};

/// Maximum number of user-defined custom wellness reminders.
pub const MAX_CUSTOM_REMINDERS: usize = 5;

/// Visual size preset for wellness reminder HUDs.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
pub enum ReminderSize {
    Small,
    #[default]
    Medium,
    Large,
}

impl ReminderSize {
    pub fn as_str(self) -> &'static str {
        match self {
            ReminderSize::Small => "Small",
            ReminderSize::Medium => "Medium",
            ReminderSize::Large => "Large",
        }
    }
}

/// User-defined custom wellness reminder.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct CustomReminder {
    pub id: String,
    pub title: String,
    pub icon: String,
    pub size: ReminderSize,
    pub interval_mins: u32,
    pub sound: String,
    pub stay_until_dismissed: bool,
    pub enabled: bool,
}

impl Default for CustomReminder {
    fn default() -> Self {
        Self {
            id: String::new(),
            title: "Drink water".to_string(),
            icon: "drop.fill".to_string(),
            size: ReminderSize::Medium,
            interval_mins: 30,
            sound: "Tink".to_string(),
            stay_until_dismissed: false,
            enabled: true,
        }
    }
}

/// Visual mode for the break overlay.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Default)]
pub enum BreakMode {
    #[default]
    Frosted,
    Screen,
}

impl<'de> Deserialize<'de> for BreakMode {
    fn deserialize<D>(deserializer: D) -> Result<Self, D::Error>
    where
        D: serde::Deserializer<'de>,
    {
        let s = String::deserialize(deserializer)?;
        Ok(match s.as_str() {
            "Screen" | "Split" => BreakMode::Screen,
            _ => BreakMode::Frosted,
        })
    }
}

impl BreakMode {
    pub const ALL: [BreakMode; 2] = [BreakMode::Frosted, BreakMode::Screen];

    pub fn label(self) -> &'static str {
        match self {
            BreakMode::Frosted => "Frosted",
            BreakMode::Screen => "Screen",
        }
    }
}

/// Media type for user-added custom break backdrops.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum CustomMediaKind {
    Image,
    Video,
}

/// A user-added custom image or video stored in Application Support.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CustomMediaItem {
    pub id: String,
    pub name: String,
    pub filename: String,
    pub kind: CustomMediaKind,
}

/// Layout style for the break overlay.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
pub enum BreakStyle {
    #[default]
    Fullscreen,
    SplitScreen,
}

/// How strictly break skipping is enforced.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
pub enum BreakEnforcement {
    Casual,
    #[default]
    Balanced,
    Hardcore,
}

impl BreakEnforcement {
    pub const ALL: [BreakEnforcement; 3] = [
        BreakEnforcement::Casual,
        BreakEnforcement::Balanced,
        BreakEnforcement::Hardcore,
    ];

    pub fn label(self) -> &'static str {
        match self {
            BreakEnforcement::Casual => "Casual",
            BreakEnforcement::Balanced => "Balanced",
            BreakEnforcement::Hardcore => "Hardcore",
        }
    }

    pub fn description(self) -> &'static str {
        match self {
            BreakEnforcement::Casual => "Skip breaks immediately whenever you need.",
            BreakEnforcement::Balanced => "Wait a few seconds before skipping a break.",
            BreakEnforcement::Hardcore => "Breaks cannot be skipped until finished.",
        }
    }
}

/// Action triggered by pressing Escape twice quickly during a break.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
pub enum DoubleEscapeAction {
    #[default]
    Snooze5Min,
    SkipBreak,
}

impl DoubleEscapeAction {
    pub const ALL: [DoubleEscapeAction; 2] = [
        DoubleEscapeAction::Snooze5Min,
        DoubleEscapeAction::SkipBreak,
    ];

    pub fn label(self) -> &'static str {
        match self {
            DoubleEscapeAction::Snooze5Min => "Snooze for 5 minutes",
            DoubleEscapeAction::SkipBreak => "Skip break",
        }
    }
}

/// Persistent application configuration stored at
/// `~/Library/Application Support/LookCraft/config.json`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct AppConfig {
    // General
    pub launch_at_login: bool,
    pub show_timer_in_menu_bar: bool,
    pub start_hidden: bool,

    // Screen Breaks
    pub interval_preset: String,
    pub interval_hours: u32,
    pub interval_minutes: u32,
    pub break_duration_secs: u64,
    pub long_break_enabled: bool,
    pub long_break_threshold: u32,
    pub long_break_minutes: u32,

    // Customize Break Screen
    pub break_style: BreakStyle,
    #[serde(alias = "break_texture")]
    pub break_mode: BreakMode,
    pub custom_media_items: Vec<CustomMediaItem>,
    pub frosted_media_id: Option<String>,
    pub screen_media_id: Option<String>,
    pub break_headline: String,
    pub break_subtext: String,
    pub show_progress_bar: bool,

    // Office Hours (office_days: Mon=0 .. Sun=6)
    pub office_hours_enabled: bool,
    pub office_start_hour: u8,
    pub office_start_min: u8,
    pub office_end_hour: u8,
    pub office_end_min: u8,
    pub office_days: [bool; 7],

    // Enforcement
    pub enforcement: BreakEnforcement,
    pub balanced_skip_delay_secs: u64,
    pub snoozes_per_day: u32,
    pub snoozes_used_today: u32,
    pub snooze_date: String,
    pub double_escape_action: DoubleEscapeAction,
    pub end_break_early: bool,
    pub lock_mac_on_break: bool,

    // Smart Pause
    pub smart_pause_enabled: bool,
    pub idle_pause_threshold_secs: u64,
    pub pause_on_meetings: bool,

    // Wellness
    pub blink_reminder_enabled: bool,
    pub blink_interval_mins: u32,
    pub posture_reminder_enabled: bool,
    pub posture_interval_mins: u32,
    pub custom_reminders: Vec<CustomReminder>,
    pub reset_wellness_timers_after_break: bool,
    pub combine_due_reminders: bool,
    pub ripple_on_reminder: bool,

    // Alerts / Sounds
    pub pre_break_nudge_enabled: bool,
    pub pre_break_nudge_secs: u64,
    pub sounds_enabled: bool,
    pub break_start_sound: String,
    pub break_end_sound: String,
}

impl Default for AppConfig {
    fn default() -> Self {
        Self {
            // General
            launch_at_login: false,
            show_timer_in_menu_bar: true,
            start_hidden: false,

            // Screen Breaks
            interval_preset: "Custom".to_string(),
            interval_hours: 0,
            interval_minutes: 25,
            break_duration_secs: 45,
            long_break_enabled: true,
            long_break_threshold: 3,
            long_break_minutes: 5,

            // Customize Break Screen
            break_style: BreakStyle::Fullscreen,
            break_mode: BreakMode::Frosted,
            custom_media_items: Vec::new(),
            frosted_media_id: None,
            screen_media_id: None,
            break_headline: "Rest your eyes".to_string(),
            break_subtext: "Look at something 20 feet away and blink slowly.".to_string(),
            show_progress_bar: true,

            // Office Hours
            office_hours_enabled: false,
            office_start_hour: 8,
            office_start_min: 0,
            office_end_hour: 2,
            office_end_min: 0,
            office_days: [true; 7],

            // Enforcement
            enforcement: BreakEnforcement::Balanced,
            balanced_skip_delay_secs: 5,
            snoozes_per_day: 3,
            snoozes_used_today: 0,
            snooze_date: Local::now().format("%Y-%m-%d").to_string(),
            double_escape_action: DoubleEscapeAction::Snooze5Min,
            end_break_early: true,
            lock_mac_on_break: false,

            // Smart Pause
            smart_pause_enabled: true,
            idle_pause_threshold_secs: 120,
            pause_on_meetings: true,

            // Wellness
            blink_reminder_enabled: false,
            blink_interval_mins: 10,
            posture_reminder_enabled: false,
            posture_interval_mins: 30,
            custom_reminders: Vec::new(),
            reset_wellness_timers_after_break: false,
            combine_due_reminders: true,
            ripple_on_reminder: true,

            // Alerts / Sounds
            pre_break_nudge_enabled: true,
            pre_break_nudge_secs: 180,
            sounds_enabled: true,
            break_start_sound: "Glass".to_string(),
            break_end_sound: "Purr".to_string(),
        }
    }
}

impl AppConfig {
    /// Returns the default config file path:
    /// - macOS: `~/Library/Application Support/LookCraft/config.json`
    /// - Linux/other: `$XDG_CONFIG_HOME/lookcraft/config.json` or `~/.config/lookcraft/config.json`
    pub fn config_path() -> PathBuf {
        #[cfg(target_os = "macos")]
        {
            let home = std::env::var_os("HOME")
                .map(PathBuf::from)
                .unwrap_or_else(|| PathBuf::from("."));
            home.join("Library")
                .join("Application Support")
                .join("LookCraft")
                .join("config.json")
        }
        #[cfg(not(target_os = "macos"))]
        {
            let base = std::env::var_os("XDG_CONFIG_HOME")
                .map(PathBuf::from)
                .unwrap_or_else(|| {
                    std::env::var_os("HOME")
                        .map(PathBuf::from)
                        .unwrap_or_else(|| PathBuf::from("."))
                        .join(".config")
                });
            base.join("lookcraft").join("config.json")
        }
    }

    /// Loads configuration from the default path, falling back to `Default` if
    /// the file does not exist or cannot be parsed.
    pub fn load() -> Self {
        Self::load_from(&Self::config_path())
    }

    /// Loads configuration from a specific path, falling back to `Default` if
    /// the file does not exist or cannot be parsed.
    pub fn load_from(path: &Path) -> Self {
        let mut cfg: Self = match fs::read_to_string(path) {
            Ok(contents) => serde_json::from_str(&contents).unwrap_or_default(),
            Err(_) => Self::default(),
        };
        cfg.custom_reminders.truncate(MAX_CUSTOM_REMINDERS);
        cfg
    }

    /// Atomically saves configuration to the default path.
    pub fn save(&self) -> Result<(), String> {
        self.save_to(&Self::config_path())
    }

    /// Atomically saves configuration to a specific path by writing to a
    /// sibling temporary file, syncing it, and renaming it into place.
    pub fn save_to(&self, path: &Path) -> Result<(), String> {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)
                .map_err(|e| format!("Failed to create config directory: {e}"))?;
        }

        let json = serde_json::to_string_pretty(self)
            .map_err(|e| format!("Failed to serialize config: {e}"))?;

        let tmp_name = match path.file_name().and_then(|n| n.to_str()) {
            Some(name) => format!(".{name}.tmp"),
            None => ".config.json.tmp".to_string(),
        };
        let tmp_path = path.with_file_name(tmp_name);

        let mut file = fs::File::create(&tmp_path)
            .map_err(|e| format!("Failed to create temp config file: {e}"))?;
        file.write_all(json.as_bytes())
            .map_err(|e| format!("Failed to write temp config file: {e}"))?;
        file.sync_all()
            .map_err(|e| format!("Failed to sync temp config file: {e}"))?;

        fs::rename(&tmp_path, path)
            .map_err(|e| format!("Failed to replace config file: {e}"))?;

        Ok(())
    }

    /// Total work interval between breaks in seconds (minimum 1s).
    pub fn break_interval_secs(&self) -> u64 {
        ((self.interval_hours as u64) * 3600 + (self.interval_minutes as u64) * 60).max(1)
    }

    /// Duration in seconds for the given break type (minimum 1s).
    pub fn current_break_duration_secs(&self, is_long: bool) -> u64 {
        if is_long && self.long_break_enabled {
            ((self.long_break_minutes as u64) * 60).max(1)
        } else {
            self.break_duration_secs.max(1)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_config_path(name: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        std::env::temp_dir()
            .join(format!("lookcraft_test_{name}_{nanos}"))
            .join("config.json")
    }

    #[test]
    fn default_values_match_spec() {
        let cfg = AppConfig::default();
        assert!(!cfg.launch_at_login);
        assert!(cfg.show_timer_in_menu_bar);
        assert!(!cfg.start_hidden);
        assert_eq!(cfg.interval_hours, 0);
        assert_eq!(cfg.interval_minutes, 25);
        assert_eq!(cfg.break_duration_secs, 45);
        assert!(cfg.long_break_enabled);
        assert_eq!(cfg.long_break_threshold, 3);
        assert_eq!(cfg.long_break_minutes, 5);
        assert_eq!(cfg.break_mode, BreakMode::Frosted);
        assert_eq!(cfg.enforcement, BreakEnforcement::Balanced);
        assert_eq!(cfg.balanced_skip_delay_secs, 5);
        assert_eq!(cfg.snoozes_per_day, 3);
        assert_eq!(cfg.double_escape_action, DoubleEscapeAction::Snooze5Min);
        assert_eq!(cfg.idle_pause_threshold_secs, 120);
        assert_eq!(cfg.blink_interval_mins, 10);
        assert_eq!(cfg.posture_interval_mins, 30);
        assert_eq!(cfg.pre_break_nudge_secs, 180);
        assert_eq!(cfg.office_days, [true; 7]);
    }

    #[test]
    fn atomic_save_and_load_roundtrip() {
        let path = temp_config_path("roundtrip");
        let mut cfg = AppConfig::default();
        cfg.break_mode = BreakMode::Screen;
        cfg.enforcement = BreakEnforcement::Hardcore;
        cfg.double_escape_action = DoubleEscapeAction::SkipBreak;
        cfg.interval_hours = 1;
        cfg.interval_minutes = 15;
        cfg.office_hours_enabled = true;
        cfg.office_days = [true, true, true, true, true, false, false];
        cfg.break_headline = "Step away".to_string();

        cfg.save_to(&path).expect("save_to should succeed");
        assert!(path.exists());

        let loaded = AppConfig::load_from(&path);
        assert_eq!(loaded, cfg);

        if let Some(parent) = path.parent() {
            let _ = fs::remove_dir_all(parent);
        }
    }

    #[test]
    fn load_missing_or_partial_json_uses_defaults() {
        let missing = temp_config_path("missing");
        let loaded_missing = AppConfig::load_from(&missing);
        assert_eq!(loaded_missing.interval_minutes, 25);

        let partial = temp_config_path("partial");
        fs::create_dir_all(partial.parent().unwrap()).unwrap();
        fs::write(&partial, r#"{"interval_minutes": 40, "break_texture": "CuttingMat"}"#).unwrap();
        let loaded_partial = AppConfig::load_from(&partial);
        assert_eq!(loaded_partial.interval_minutes, 40);
        assert_eq!(loaded_partial.break_mode, BreakMode::Frosted);
        assert_eq!(loaded_partial.break_duration_secs, 45);
        assert_eq!(loaded_partial.balanced_skip_delay_secs, 5);

        if let Some(parent) = partial.parent() {
            let _ = fs::remove_dir_all(parent);
        }
    }

    #[test]
    fn legacy_break_mode_names_deserialize_and_custom_media_roundtrips() {
        let path = temp_config_path("legacy_and_custom");
        fs::create_dir_all(path.parent().unwrap()).unwrap();

        fs::write(&path, r#"{"break_mode": "Glass"}"#).unwrap();
        assert_eq!(AppConfig::load_from(&path).break_mode, BreakMode::Frosted);

        fs::write(&path, r#"{"break_mode": "Split"}"#).unwrap();
        assert_eq!(AppConfig::load_from(&path).break_mode, BreakMode::Screen);

        let mut cfg = AppConfig::default();
        cfg.break_mode = BreakMode::Screen;
        cfg.frosted_media_id = Some("media-1".to_string());
        cfg.screen_media_id = None;
        cfg.custom_media_items.push(CustomMediaItem {
            id: "media-1".to_string(),
            name: "Forest".to_string(),
            filename: "media-1.mp4".to_string(),
            kind: CustomMediaKind::Video,
        });
        cfg.save_to(&path).unwrap();

        let loaded = AppConfig::load_from(&path);
        assert_eq!(loaded.break_mode, BreakMode::Screen);
        assert_eq!(loaded.frosted_media_id.as_deref(), Some("media-1"));
        assert_eq!(loaded.screen_media_id, None);
        assert_eq!(loaded.custom_media_items.len(), 1);
        assert_eq!(loaded.custom_media_items[0].kind, CustomMediaKind::Video);

        if let Some(parent) = path.parent() {
            let _ = fs::remove_dir_all(parent);
        }
    }

    #[test]
    fn interval_and_duration_helpers() {
        let mut cfg = AppConfig::default();
        assert_eq!(cfg.break_interval_secs(), 1500);
        assert_eq!(cfg.current_break_duration_secs(false), 45);
        assert_eq!(cfg.current_break_duration_secs(true), 300);

        cfg.long_break_enabled = false;
        assert_eq!(cfg.current_break_duration_secs(true), 45);

        cfg.interval_hours = 0;
        cfg.interval_minutes = 0;
        assert_eq!(cfg.break_interval_secs(), 1);
    }

    #[test]
    fn custom_reminders_roundtrip_and_cap_to_five() {
        let path = temp_config_path("custom_reminders");
        let mut cfg = AppConfig::default();
        assert!(!cfg.reset_wellness_timers_after_break);
        assert!(cfg.combine_due_reminders);
        assert!(cfg.ripple_on_reminder);

        for i in 0..7 {
            cfg.custom_reminders.push(CustomReminder {
                id: format!("rem-{i}"),
                title: format!("Reminder {i}"),
                icon: "drop.fill".to_string(),
                size: if i % 2 == 0 {
                    ReminderSize::Small
                } else {
                    ReminderSize::Large
                },
                interval_mins: 15 + i as u32,
                sound: "Glass".to_string(),
                stay_until_dismissed: i % 2 == 1,
                enabled: true,
            });
        }
        cfg.reset_wellness_timers_after_break = true;
        cfg.combine_due_reminders = false;
        cfg.ripple_on_reminder = false;
        cfg.save_to(&path).unwrap();

        let loaded = AppConfig::load_from(&path);
        assert_eq!(loaded.custom_reminders.len(), MAX_CUSTOM_REMINDERS);
        assert_eq!(loaded.custom_reminders[0].id, "rem-0");
        assert_eq!(loaded.custom_reminders[4].id, "rem-4");
        assert!(loaded.reset_wellness_timers_after_break);
        assert!(!loaded.combine_due_reminders);
        assert!(!loaded.ripple_on_reminder);

        if let Some(parent) = path.parent() {
            let _ = fs::remove_dir_all(parent);
        }
    }
}
