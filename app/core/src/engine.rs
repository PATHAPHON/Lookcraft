use crate::config::{
    AppConfig, BreakEnforcement, DoubleEscapeAction, ReminderSize, MAX_CUSTOM_REMINDERS,
};
use chrono::{DateTime, Datelike, Duration as ChronoDuration, Local, Timelike};
use std::collections::{HashMap, HashSet};
use std::time::{Duration, Instant};

const DOUBLE_ESCAPE_WINDOW_MS: u64 = 600;
const END_EARLY_WINDOW_SECS: f64 = 10.0;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SmartPauseReason {
    Idle,
    Meeting(String),
}

#[derive(Debug, Clone, PartialEq)]
pub enum AppMode {
    Working,
    Stopped,
    Paused {
        resume_at: Option<DateTime<Local>>,
    },
    SmartPaused {
        reason: SmartPauseReason,
    },
    OutsideOfficeHours,
    Break {
        is_long: bool,
        elapsed_secs: f64,
        total_secs: f64,
    },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct WellnessReminderPayload {
    pub id: String,
    pub kind: String,
    pub title: String,
    pub icon: String,
    pub size: ReminderSize,
    pub sound: String,
    pub stay_until_dismissed: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum EngineEvent {
    PreBreakNudge { secs_remaining: u64 },
    BreakStarted { is_long: bool },
    BreakEnded { is_long: bool, skipped: bool },
    WellnessReminder(WellnessReminderPayload),
}

pub struct BreakEngine {
    pub mode: AppMode,
    /// Seconds remaining until next break (in Working/Paused modes) or
    /// remaining in current break (in Break mode).
    pub remaining_secs: f64,
    pub completed_breaks: u32,
    pub last_tick: Instant,
    pre_break_nudge_sent: bool,
    blink_elapsed_secs: f64,
    posture_elapsed_secs: f64,
    custom_elapsed_secs: HashMap<String, f64>,
    last_escape_press: Option<Instant>,
    last_working_dt: f64,
    last_break_dt: f64,
}

impl BreakEngine {
    pub fn new(config: &AppConfig) -> Self {
        Self {
            mode: AppMode::Working,
            remaining_secs: config.break_interval_secs() as f64,
            completed_breaks: 0,
            last_tick: Instant::now(),
            pre_break_nudge_sent: false,
            blink_elapsed_secs: 0.0,
            posture_elapsed_secs: 0.0,
            custom_elapsed_secs: HashMap::new(),
            last_escape_press: None,
            last_working_dt: 0.0,
            last_break_dt: 0.0,
        }
    }

    fn reset_wellness_timers(&mut self) {
        self.blink_elapsed_secs = 0.0;
        self.posture_elapsed_secs = 0.0;
        self.custom_elapsed_secs.clear();
    }

    pub fn last_working_dt(&self) -> f64 {
        self.last_working_dt
    }

    pub fn last_break_dt(&self) -> f64 {
        self.last_break_dt
    }

    pub fn is_stopped(&self) -> bool {
        matches!(self.mode, AppMode::Stopped)
    }

    pub fn is_in_break(&self) -> bool {
        matches!(self.mode, AppMode::Break { .. })
    }

    pub fn is_paused(&self) -> bool {
        matches!(
            self.mode,
            AppMode::Paused { .. } | AppMode::SmartPaused { .. } | AppMode::OutsideOfficeHours
        )
    }

    /// Formats `remaining_secs` as `MM:SS` or `HH:MM:SS` for display.
    pub fn formatted_remaining(&self) -> String {
        let secs = self.remaining_secs.ceil().max(0.0) as u64;
        let hours = secs / 3600;
        let mins = (secs % 3600) / 60;
        let rem_secs = secs % 60;
        if hours > 0 {
            format!("{hours:02}:{mins:02}:{rem_secs:02}")
        } else {
            format!("{mins:02}:{rem_secs:02}")
        }
    }

    /// Advances the engine using wall-clock elapsed time since the last tick.
    pub fn tick(
        &mut self,
        config: &mut AppConfig,
        idle_secs: u64,
        active_meeting: Option<&str>,
    ) -> Vec<EngineEvent> {
        let now = Instant::now();
        let dt = now.duration_since(self.last_tick).as_secs_f64();
        self.last_tick = now;
        self.tick_with_dt(config, dt, Local::now(), idle_secs, active_meeting)
    }

    /// Deterministic tick method for driving state transitions with explicit
    /// `dt_secs` and `now_local`.
    pub fn tick_with_dt(
        &mut self,
        config: &mut AppConfig,
        dt_secs: f64,
        now_local: DateTime<Local>,
        idle_secs: u64,
        active_meeting: Option<&str>,
    ) -> Vec<EngineEvent> {
        let mut events = Vec::new();
        let dt = dt_secs.max(0.0);
        self.last_working_dt = 0.0;
        self.last_break_dt = 0.0;

        sync_snooze_date(config, now_local);

        if matches!(self.mode, AppMode::Stopped) {
            return events;
        }

        // 1. Handle active Break mode
        if let AppMode::Break {
            is_long,
            mut elapsed_secs,
            total_secs,
        } = self.mode
        {
            self.last_break_dt = dt;
            elapsed_secs += dt;
            self.remaining_secs = (total_secs - elapsed_secs).max(0.0);
            if elapsed_secs >= total_secs {
                self.completed_breaks += 1;
                self.mode = AppMode::Working;
                self.remaining_secs = config.break_interval_secs() as f64;
                self.pre_break_nudge_sent = false;
                self.last_escape_press = None;
                if config.reset_wellness_timers_after_break {
                    self.reset_wellness_timers();
                }
                events.push(EngineEvent::BreakEnded {
                    is_long,
                    skipped: false,
                });
            } else {
                self.mode = AppMode::Break {
                    is_long,
                    elapsed_secs,
                    total_secs,
                };
            }
            return events;
        }

        // 2. Handle manual Pause (check timed auto-resume)
        if let AppMode::Paused { resume_at } = self.mode {
            if let Some(target) = resume_at {
                if now_local >= target {
                    self.mode = AppMode::Working;
                } else {
                    return events;
                }
            } else {
                return events;
            }
        }

        // 3. Evaluate Office Hours
        if config.office_hours_enabled && !is_within_office_hours(config, now_local) {
            self.mode = AppMode::OutsideOfficeHours;
            return events;
        } else if matches!(self.mode, AppMode::OutsideOfficeHours) {
            self.mode = AppMode::Working;
        }

        // 4. Evaluate Smart Pause (meetings & user idle)
        if config.smart_pause_enabled {
            if config.pause_on_meetings {
                if let Some(meeting) = active_meeting {
                    self.mode = AppMode::SmartPaused {
                        reason: SmartPauseReason::Meeting(meeting.to_string()),
                    };
                    return events;
                }
            }
            if idle_secs >= config.idle_pause_threshold_secs {
                self.mode = AppMode::SmartPaused {
                    reason: SmartPauseReason::Idle,
                };
                return events;
            }
            if matches!(self.mode, AppMode::SmartPaused { .. }) {
                self.mode = AppMode::Working;
            }
        } else if matches!(self.mode, AppMode::SmartPaused { .. }) {
            self.mode = AppMode::Working;
        }

        // 5. Working countdown, pre-break nudge, wellness reminders, and break trigger
        if matches!(self.mode, AppMode::Working) {
            self.last_working_dt = dt;
            self.remaining_secs -= dt;

            if config.pre_break_nudge_enabled
                && !self.pre_break_nudge_sent
                && self.remaining_secs > 0.0
                && self.remaining_secs <= config.pre_break_nudge_secs as f64
            {
                self.pre_break_nudge_sent = true;
                events.push(EngineEvent::PreBreakNudge {
                    secs_remaining: self.remaining_secs.ceil() as u64,
                });
            }

            if config.blink_reminder_enabled {
                self.blink_elapsed_secs += dt;
                let interval = (config.blink_interval_mins as f64 * 60.0).max(60.0);
                if self.blink_elapsed_secs >= interval {
                    self.blink_elapsed_secs = 0.0;
                    events.push(EngineEvent::WellnessReminder(WellnessReminderPayload {
                        id: "builtin-blink".to_string(),
                        kind: "blink".to_string(),
                        title: "Blink Reminder".to_string(),
                        icon: "eye".to_string(),
                        size: ReminderSize::Medium,
                        sound: "Tink".to_string(),
                        stay_until_dismissed: false,
                    }));
                }
            }

            if config.posture_reminder_enabled {
                self.posture_elapsed_secs += dt;
                let interval = (config.posture_interval_mins as f64 * 60.0).max(60.0);
                if self.posture_elapsed_secs >= interval {
                    self.posture_elapsed_secs = 0.0;
                    events.push(EngineEvent::WellnessReminder(WellnessReminderPayload {
                        id: "builtin-posture".to_string(),
                        kind: "posture".to_string(),
                        title: "Posture Check".to_string(),
                        icon: "figure.stand".to_string(),
                        size: ReminderSize::Medium,
                        sound: "Tink".to_string(),
                        stay_until_dismissed: false,
                    }));
                }
            }

            let active_custom_ids: HashSet<&str> = config
                .custom_reminders
                .iter()
                .take(MAX_CUSTOM_REMINDERS)
                .filter(|r| r.enabled)
                .map(|r| r.id.as_str())
                .collect();
            self.custom_elapsed_secs
                .retain(|id, _| active_custom_ids.contains(id.as_str()));

            for reminder in config
                .custom_reminders
                .iter()
                .take(MAX_CUSTOM_REMINDERS)
                .filter(|r| r.enabled)
            {
                let elapsed = self
                    .custom_elapsed_secs
                    .entry(reminder.id.clone())
                    .or_insert(0.0);
                *elapsed += dt;
                let interval = (reminder.interval_mins as f64 * 60.0).max(60.0);
                if *elapsed >= interval {
                    *elapsed = 0.0;
                    events.push(EngineEvent::WellnessReminder(WellnessReminderPayload {
                        id: reminder.id.clone(),
                        kind: "custom".to_string(),
                        title: reminder.title.clone(),
                        icon: reminder.icon.clone(),
                        size: reminder.size,
                        sound: reminder.sound.clone(),
                        stay_until_dismissed: reminder.stay_until_dismissed,
                    }));
                }
            }

            if self.remaining_secs <= 0.0 {
                events.push(self.start_break(config, None));
            }
        }

        events
    }

    /// Immediately starts a break. If `force_long` is `None`, determines whether
    /// it should be a long break from `completed_breaks` and `long_break_threshold`.
    pub fn start_break(&mut self, config: &AppConfig, force_long: Option<bool>) -> EngineEvent {
        let is_long = force_long.unwrap_or_else(|| {
            config.long_break_enabled
                && config.long_break_threshold > 0
                && (self.completed_breaks + 1) % config.long_break_threshold == 0
        });
        let total_secs = config.current_break_duration_secs(is_long) as f64;
        self.mode = AppMode::Break {
            is_long,
            elapsed_secs: 0.0,
            total_secs,
        };
        self.remaining_secs = total_secs;
        self.pre_break_nudge_sent = false;
        self.last_escape_press = None;
        EngineEvent::BreakStarted { is_long }
    }

    /// Returns `true` if the user is currently allowed to skip the active break
    /// under the configured `BreakEnforcement`.
    pub fn can_skip_break(&self, config: &AppConfig) -> bool {
        let AppMode::Break { elapsed_secs, .. } = self.mode else {
            return false;
        };
        match config.enforcement {
            BreakEnforcement::Casual => true,
            BreakEnforcement::Balanced => elapsed_secs >= config.balanced_skip_delay_secs as f64,
            BreakEnforcement::Hardcore => false,
        }
    }

    /// Progress in `0.0..=1.0` toward unlocking the Balanced-mode skip button.
    pub fn balanced_skip_progress(&self, config: &AppConfig) -> f32 {
        let AppMode::Break { elapsed_secs, .. } = self.mode else {
            return 0.0;
        };
        if config.balanced_skip_delay_secs == 0 {
            return 1.0;
        }
        (elapsed_secs as f32 / config.balanced_skip_delay_secs as f32).clamp(0.0, 1.0)
    }

    /// Returns `true` if `end_break_early` is enabled and the break is within
    /// the final 10 seconds.
    pub fn can_end_early(&self, config: &AppConfig) -> bool {
        if !config.end_break_early {
            return false;
        }
        let AppMode::Break {
            elapsed_secs,
            total_secs,
            ..
        } = self.mode
        else {
            return false;
        };
        (total_secs - elapsed_secs) <= END_EARLY_WINDOW_SECS
    }

    /// Skips the current break if allowed by `can_skip_break`.
    pub fn skip_break(&mut self, config: &AppConfig) -> Option<EngineEvent> {
        if !self.can_skip_break(config) {
            return None;
        }
        let AppMode::Break { is_long, .. } = self.mode else {
            return None;
        };
        self.mode = AppMode::Working;
        self.remaining_secs = config.break_interval_secs() as f64;
        self.pre_break_nudge_sent = false;
        self.last_escape_press = None;
        if config.reset_wellness_timers_after_break {
            self.reset_wellness_timers();
        }
        Some(EngineEvent::BreakEnded {
            is_long,
            skipped: true,
        })
    }

    /// Ends the current break early (counting it as completed) if `can_end_early` is true.
    pub fn end_break_early(&mut self, config: &AppConfig) -> Option<EngineEvent> {
        if !self.can_end_early(config) {
            return None;
        }
        let AppMode::Break { is_long, .. } = self.mode else {
            return None;
        };
        self.completed_breaks += 1;
        self.mode = AppMode::Working;
        self.remaining_secs = config.break_interval_secs() as f64;
        self.pre_break_nudge_sent = false;
        self.last_escape_press = None;
        if config.reset_wellness_timers_after_break {
            self.reset_wellness_timers();
        }
        Some(EngineEvent::BreakEnded {
            is_long,
            skipped: false,
        })
    }

    /// Remaining snoozes available for today.
    pub fn snoozes_remaining(&self, config: &AppConfig) -> u32 {
        let today = Local::now().format("%Y-%m-%d").to_string();
        if config.snooze_date != today {
            return config.snoozes_per_day;
        }
        config.snoozes_per_day.saturating_sub(config.snoozes_used_today)
    }

    /// Snoozes the current break (or extends the working timer) by `mins` minutes
    /// if daily snooze quota remains.
    pub fn snooze_break(&mut self, config: &mut AppConfig, mins: u64) -> Option<EngineEvent> {
        let now_local = Local::now();
        sync_snooze_date(config, now_local);
        if config.snoozes_used_today >= config.snoozes_per_day {
            return None;
        }

        config.snoozes_used_today += 1;
        let snooze_secs = (mins.max(1) * 60) as f64;
        self.remaining_secs = snooze_secs;
        self.pre_break_nudge_sent = false;
        self.last_escape_press = None;

        if let AppMode::Break { is_long, .. } = self.mode {
            self.mode = AppMode::Working;
            if config.reset_wellness_timers_after_break {
                self.reset_wellness_timers();
            }
            Some(EngineEvent::BreakEnded {
                is_long,
                skipped: true,
            })
        } else {
            self.mode = AppMode::Working;
            None
        }
    }

    /// Registers an Escape key press during a break. If pressed twice within
    /// 600ms, executes `config.double_escape_action`.
    pub fn register_escape_press(&mut self, config: &mut AppConfig) -> Option<EngineEvent> {
        self.register_escape_press_at(config, Instant::now())
    }

    /// Deterministic version of `register_escape_press` for testing.
    pub fn register_escape_press_at(
        &mut self,
        config: &mut AppConfig,
        now: Instant,
    ) -> Option<EngineEvent> {
        if !self.is_in_break() {
            self.last_escape_press = None;
            return None;
        }

        if let Some(prev) = self.last_escape_press {
            if now.duration_since(prev) <= Duration::from_millis(DOUBLE_ESCAPE_WINDOW_MS) {
                self.last_escape_press = None;
                return match config.double_escape_action {
                    DoubleEscapeAction::Snooze5Min => self.snooze_break(config, 5),
                    DoubleEscapeAction::SkipBreak => self.skip_break(config),
                };
            }
        }

        self.last_escape_press = Some(now);
        None
    }

    /// Toggles between `Working` and indefinite `Paused`. Ignored during an active break or when stopped.
    pub fn toggle_pause(&mut self) {
        if self.is_in_break() || self.is_stopped() {
            return;
        }
        match self.mode {
            AppMode::Paused { .. } => self.mode = AppMode::Working,
            _ => self.mode = AppMode::Paused { resume_at: None },
        }
    }

    /// Pauses breaks for `mins` minutes, after which the engine automatically resumes.
    pub fn pause_for_minutes(&mut self, mins: u64) {
        if self.is_in_break() || self.is_stopped() {
            return;
        }
        let resume_at = Local::now() + ChronoDuration::minutes(mins as i64);
        self.mode = AppMode::Paused {
            resume_at: Some(resume_at),
        };
    }

    /// Stops LookCraft tracking and break timers completely until `start()` is called.
    pub fn stop(&mut self) {
        self.mode = AppMode::Stopped;
        self.pre_break_nudge_sent = false;
        self.last_escape_press = None;
        self.last_working_dt = 0.0;
        self.last_break_dt = 0.0;
    }

    /// Starts or resumes LookCraft from `Stopped` mode.
    pub fn start(&mut self, config: &AppConfig) {
        if !self.is_stopped() {
            return;
        }
        self.mode = AppMode::Working;
        if self.remaining_secs <= 0.0 {
            self.remaining_secs = config.break_interval_secs() as f64;
        }
        self.last_tick = Instant::now();
        self.pre_break_nudge_sent = false;
        self.last_escape_press = None;
    }

    /// Adds `secs` to the current working countdown (e.g. +1m / +5m / +15m from the Pre-Break Nudge HUD)
    /// without consuming daily snooze quota.
    pub fn postpone_work(&mut self, secs: u64) {
        if matches!(self.mode, AppMode::Working) {
            self.remaining_secs += secs as f64;
            self.pre_break_nudge_sent = false;
        }
    }

    /// Returns `true` when the Pre-Break Nudge HUD should be visible.
    pub fn is_nudge_active(&self, config: &AppConfig) -> bool {
        matches!(self.mode, AppMode::Working)
            && config.pre_break_nudge_enabled
            && self.pre_break_nudge_sent
            && self.remaining_secs > 0.0
            && self.remaining_secs <= config.pre_break_nudge_secs as f64
    }

    /// Resets the working countdown to `config.break_interval_secs()`.
    pub fn reset_timer(&mut self, config: &AppConfig) {
        self.mode = AppMode::Working;
        self.remaining_secs = config.break_interval_secs() as f64;
        self.pre_break_nudge_sent = false;
        self.last_escape_press = None;
    }
}

fn sync_snooze_date(config: &mut AppConfig, now_local: DateTime<Local>) {
    let today = now_local.format("%Y-%m-%d").to_string();
    if config.snooze_date != today {
        config.snooze_date = today;
        config.snoozes_used_today = 0;
    }
}

/// Evaluates whether `now` falls inside the configured Office Hours window,
/// including overnight ranges such as `08:00` to `02:00`.
pub fn is_within_office_hours(config: &AppConfig, now: DateTime<Local>) -> bool {
    let start_mins = (config.office_start_hour as u32) * 60 + (config.office_start_min as u32);
    let end_mins = (config.office_end_hour as u32) * 60 + (config.office_end_min as u32);
    let now_mins = now.hour() * 60 + now.minute();
    let today_idx = now.weekday().num_days_from_monday() as usize;

    if start_mins == end_mins {
        return config.office_days[today_idx];
    }

    if start_mins < end_mins {
        config.office_days[today_idx] && now_mins >= start_mins && now_mins < end_mins
    } else {
        // Overnight range (e.g., 08:00 to 02:00):
        // - >= start_mins belongs to today's shift
        // - < end_mins belongs to yesterday's shift
        if now_mins >= start_mins {
            config.office_days[today_idx]
        } else if now_mins < end_mins {
            let yesterday_idx = (today_idx + 6) % 7;
            config.office_days[yesterday_idx]
        } else {
            false
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use chrono::TimeZone;

    fn local_dt(year: i32, month: u32, day: u32, hour: u32, min: u32, sec: u32) -> DateTime<Local> {
        Local
            .with_ymd_and_hms(year, month, day, hour, min, sec)
            .single()
            .expect("valid local datetime")
    }

    #[test]
    fn break_cycle_triggers_nudge_start_and_end() {
        let mut cfg = AppConfig::default();
        cfg.interval_hours = 0;
        cfg.interval_minutes = 1; // 60s
        cfg.break_duration_secs = 20;
        cfg.pre_break_nudge_enabled = true;
        cfg.pre_break_nudge_secs = 10;
        cfg.blink_reminder_enabled = false;
        cfg.posture_reminder_enabled = false;
        cfg.smart_pause_enabled = false;

        let mut engine = BreakEngine::new(&cfg);
        let now = local_dt(2026, 12, 9, 10, 0, 0);

        // Advance 52s -> 8s remaining -> PreBreakNudge
        let ev1 = engine.tick_with_dt(&mut cfg, 52.0, now, 0, None);
        assert_eq!(ev1, vec![EngineEvent::PreBreakNudge { secs_remaining: 8 }]);
        assert_eq!(engine.mode, AppMode::Working);

        // Advance 5s -> 3s remaining -> no duplicate nudge
        let ev2 = engine.tick_with_dt(&mut cfg, 5.0, now, 0, None);
        assert!(ev2.is_empty());

        // Advance 3s -> BreakStarted
        let ev3 = engine.tick_with_dt(&mut cfg, 3.0, now, 0, None);
        assert_eq!(ev3, vec![EngineEvent::BreakStarted { is_long: false }]);
        assert!(engine.is_in_break());

        // Advance 20s -> BreakEnded
        let ev4 = engine.tick_with_dt(&mut cfg, 20.0, now, 0, None);
        assert_eq!(
            ev4,
            vec![EngineEvent::BreakEnded {
                is_long: false,
                skipped: false
            }]
        );
        assert_eq!(engine.mode, AppMode::Working);
        assert_eq!(engine.completed_breaks, 1);
    }

    #[test]
    fn long_break_triggers_on_threshold() {
        let mut cfg = AppConfig::default();
        cfg.interval_minutes = 1;
        cfg.break_duration_secs = 10;
        cfg.long_break_enabled = true;
        cfg.long_break_threshold = 3;
        cfg.long_break_minutes = 2;
        cfg.pre_break_nudge_enabled = false;
        cfg.blink_reminder_enabled = false;
        cfg.posture_reminder_enabled = false;
        cfg.smart_pause_enabled = false;

        let mut engine = BreakEngine::new(&cfg);
        engine.completed_breaks = 2; // next break (#3) should be long
        let now = local_dt(2026, 12, 9, 10, 0, 0);

        let ev = engine.tick_with_dt(&mut cfg, 60.0, now, 0, None);
        assert_eq!(ev, vec![EngineEvent::BreakStarted { is_long: true }]);
        assert_eq!(
            engine.mode,
            AppMode::Break {
                is_long: true,
                elapsed_secs: 0.0,
                total_secs: 120.0
            }
        );
    }

    #[test]
    fn enforcement_modes_and_end_early() {
        let mut cfg = AppConfig::default();
        cfg.break_duration_secs = 45;
        cfg.balanced_skip_delay_secs = 5;
        cfg.end_break_early = true;

        let mut engine = BreakEngine::new(&cfg);
        let now = local_dt(2026, 12, 9, 10, 0, 0);

        // Casual: immediate skip
        cfg.enforcement = BreakEnforcement::Casual;
        engine.start_break(&cfg, Some(false));
        assert!(engine.can_skip_break(&cfg));
        assert!(!engine.can_end_early(&cfg));

        // Balanced: locked until 5s elapsed
        cfg.enforcement = BreakEnforcement::Balanced;
        engine.start_break(&cfg, Some(false));
        assert!(!engine.can_skip_break(&cfg));
        assert_eq!(engine.balanced_skip_progress(&cfg), 0.0);

        engine.tick_with_dt(&mut cfg, 2.5, now, 0, None);
        assert!(!engine.can_skip_break(&cfg));
        assert!((engine.balanced_skip_progress(&cfg) - 0.5).abs() < 1e-5);

        engine.tick_with_dt(&mut cfg, 2.5, now, 0, None);
        assert!(engine.can_skip_break(&cfg));
        assert_eq!(engine.balanced_skip_progress(&cfg), 1.0);

        // End break early in last 10s
        engine.tick_with_dt(&mut cfg, 31.0, now, 0, None); // 36s elapsed, 9s left
        assert!(engine.can_end_early(&cfg));
        let ended = engine.end_break_early(&cfg);
        assert_eq!(
            ended,
            Some(EngineEvent::BreakEnded {
                is_long: false,
                skipped: false
            })
        );
        assert_eq!(engine.completed_breaks, 1);

        // Hardcore: never skippable
        cfg.enforcement = BreakEnforcement::Hardcore;
        engine.start_break(&cfg, Some(false));
        engine.tick_with_dt(&mut cfg, 20.0, now, 0, None);
        assert!(!engine.can_skip_break(&cfg));
        assert!(engine.skip_break(&cfg).is_none());
    }

    #[test]
    fn snooze_quota_and_double_escape() {
        let mut cfg = AppConfig::default();
        cfg.snoozes_per_day = 2;
        cfg.snoozes_used_today = 0;
        cfg.snooze_date = Local::now().format("%Y-%m-%d").to_string();
        cfg.double_escape_action = DoubleEscapeAction::Snooze5Min;

        let mut engine = BreakEngine::new(&cfg);
        engine.start_break(&cfg, Some(false));

        let t0 = Instant::now();
        // First press does not trigger
        assert!(engine.register_escape_press_at(&mut cfg, t0).is_none());
        // Second press > 600ms later does not trigger
        let t1 = t0 + Duration::from_millis(700);
        assert!(engine.register_escape_press_at(&mut cfg, t1).is_none());
        // Third press within 600ms of t1 triggers Snooze5Min
        let t2 = t1 + Duration::from_millis(300);
        let ev = engine.register_escape_press_at(&mut cfg, t2);
        assert_eq!(
            ev,
            Some(EngineEvent::BreakEnded {
                is_long: false,
                skipped: true
            })
        );
        assert_eq!(cfg.snoozes_used_today, 1);
        assert_eq!(engine.remaining_secs, 300.0);

        // Exhaust quota
        engine.start_break(&cfg, Some(false));
        assert!(engine.snooze_break(&mut cfg, 5).is_some());
        assert_eq!(cfg.snoozes_used_today, 2);

        engine.start_break(&cfg, Some(false));
        assert!(engine.snooze_break(&mut cfg, 5).is_none());
        assert!(engine.is_in_break());
    }

    #[test]
    fn smart_pause_idle_and_meetings() {
        let mut cfg = AppConfig::default();
        cfg.smart_pause_enabled = true;
        cfg.idle_pause_threshold_secs = 120;
        cfg.pause_on_meetings = true;
        cfg.blink_reminder_enabled = false;
        cfg.posture_reminder_enabled = false;

        let mut engine = BreakEngine::new(&cfg);
        let now = local_dt(2026, 12, 9, 10, 0, 0);

        // Meeting pauses immediately
        engine.tick_with_dt(&mut cfg, 1.0, now, 0, Some("zoom.us"));
        assert_eq!(
            engine.mode,
            AppMode::SmartPaused {
                reason: SmartPauseReason::Meeting("zoom.us".to_string())
            }
        );

        // Meeting ends -> resumes Working
        engine.tick_with_dt(&mut cfg, 1.0, now, 0, None);
        assert_eq!(engine.mode, AppMode::Working);

        // Idle >= threshold -> SmartPaused(Idle)
        engine.tick_with_dt(&mut cfg, 1.0, now, 125, None);
        assert_eq!(
            engine.mode,
            AppMode::SmartPaused {
                reason: SmartPauseReason::Idle
            }
        );

        // Active again -> Working
        engine.tick_with_dt(&mut cfg, 1.0, now, 0, None);
        assert_eq!(engine.mode, AppMode::Working);
    }

    #[test]
    fn office_hours_same_day_and_overnight() {
        let mut cfg = AppConfig::default();
        cfg.office_hours_enabled = true;

        // Same-day 09:00 - 17:00, Mon-Fri only
        cfg.office_start_hour = 9;
        cfg.office_start_min = 0;
        cfg.office_end_hour = 17;
        cfg.office_end_min = 0;
        cfg.office_days = [true, true, true, true, true, false, false];

        // 2026-12-09 is Wednesday (idx 2)
        assert!(is_within_office_hours(&cfg, local_dt(2026, 12, 9, 9, 0, 0)));
        assert!(is_within_office_hours(&cfg, local_dt(2026, 12, 9, 16, 59, 0)));
        assert!(!is_within_office_hours(&cfg, local_dt(2026, 12, 9, 17, 0, 0)));
        // Saturday 2026-12-12 (idx 5)
        assert!(!is_within_office_hours(&cfg, local_dt(2026, 12, 12, 12, 0, 0)));

        // Overnight 08:00 - 02:00, Mon-Fri only
        cfg.office_start_hour = 8;
        cfg.office_start_min = 0;
        cfg.office_end_hour = 2;
        cfg.office_end_min = 0;

        // Wednesday 23:30 -> inside Wednesday's shift
        assert!(is_within_office_hours(&cfg, local_dt(2026, 12, 9, 23, 30, 0)));
        // Thursday 01:30 -> inside Wednesday's overnight shift
        assert!(is_within_office_hours(&cfg, local_dt(2026, 12, 10, 1, 30, 0)));
        // Thursday 03:00 -> outside (between 02:00 and 08:00)
        assert!(!is_within_office_hours(&cfg, local_dt(2026, 12, 10, 3, 0, 0)));
        // Saturday 01:30 -> inside Friday's overnight shift
        assert!(is_within_office_hours(&cfg, local_dt(2026, 12, 12, 1, 30, 0)));
        // Sunday 01:30 -> Saturday's shift (Saturday is disabled!) -> false
        assert!(!is_within_office_hours(&cfg, local_dt(2026, 12, 13, 1, 30, 0)));
    }

    #[test]
    fn postpone_work_resets_nudge_and_adds_time() {
        let mut cfg = AppConfig::default();
        cfg.pre_break_nudge_enabled = true;
        cfg.pre_break_nudge_secs = 180;
        let mut eng = BreakEngine::new(&cfg);
        eng.remaining_secs = 190.0;

        let ev = eng.tick_with_dt(&mut cfg, 15.0, Local::now(), 0, None);
        assert_eq!(ev, vec![EngineEvent::PreBreakNudge { secs_remaining: 175 }]);
        assert!(eng.is_nudge_active(&cfg));

        eng.postpone_work(300);
        assert!(!eng.is_nudge_active(&cfg));
        assert!((eng.remaining_secs - 475.0).abs() < 0.01);
    }

    #[test]
    fn stopped_mode_freezes_timers_until_started() {
        let mut cfg = AppConfig::default();
        cfg.interval_hours = 0;
        cfg.interval_minutes = 1;
        cfg.smart_pause_enabled = false;
        cfg.pre_break_nudge_enabled = false;
        cfg.blink_reminder_enabled = false;
        cfg.posture_reminder_enabled = false;

        let mut eng = BreakEngine::new(&cfg);
        let before = eng.remaining_secs;
        eng.stop();
        assert!(eng.is_stopped());

        let ev = eng.tick_with_dt(&mut cfg, 30.0, Local::now(), 0, None);
        assert!(ev.is_empty());
        assert_eq!(eng.remaining_secs, before);
        assert_eq!(eng.last_working_dt(), 0.0);

        eng.start(&cfg);
        assert!(!eng.is_stopped());
        assert_eq!(eng.mode, AppMode::Working);

        eng.tick_with_dt(&mut cfg, 10.0, Local::now(), 0, None);
        assert!((eng.remaining_secs - (before - 10.0)).abs() < 1e-5);
        assert!((eng.last_working_dt() - 10.0).abs() < 1e-5);
    }

    #[test]
    fn custom_reminders_fire_and_respect_reset_after_break_toggle() {
        use crate::config::CustomReminder;

        let mut cfg = AppConfig::default();
        cfg.interval_hours = 0;
        cfg.interval_minutes = 1; // 60s break interval
        cfg.break_duration_secs = 10;
        cfg.smart_pause_enabled = false;
        cfg.pre_break_nudge_enabled = false;
        cfg.blink_reminder_enabled = false;
        cfg.posture_reminder_enabled = false;
        cfg.reset_wellness_timers_after_break = false;
        cfg.custom_reminders.push(CustomReminder {
            id: "water".to_string(),
            title: "Drink water".to_string(),
            icon: "drop.fill".to_string(),
            size: ReminderSize::Large,
            interval_mins: 2, // 120s
            sound: "Glass".to_string(),
            stay_until_dismissed: true,
            enabled: true,
        });

        let mut eng = BreakEngine::new(&cfg);
        // Work 50s -> not yet due (50 < 120), break not yet started (50 < 60)
        let ev1 = eng.tick_with_dt(&mut cfg, 50.0, Local::now(), 0, None);
        assert!(ev1.is_empty());

        // Work 15s -> break starts at 60s, custom reminder elapsed is 65s
        let ev2 = eng.tick_with_dt(&mut cfg, 15.0, Local::now(), 0, None);
        assert!(matches!(ev2.as_slice(), [EngineEvent::BreakStarted { .. }]));

        // Finish break (10s)
        let ev3 = eng.tick_with_dt(&mut cfg, 10.0, Local::now(), 0, None);
        assert!(matches!(ev3.as_slice(), [EngineEvent::BreakEnded { .. }]));

        // Work another 55s -> total working time for reminder = 65 + 55 = 120s -> fires!
        let ev4 = eng.tick_with_dt(&mut cfg, 55.0, Local::now(), 0, None);
        assert!(ev4.iter().any(|e| matches!(
            e,
            EngineEvent::WellnessReminder(p) if p.id == "water" && p.stay_until_dismissed
        )));

        // Now enable reset_wellness_timers_after_break and verify timer resets on break end
        cfg.reset_wellness_timers_after_break = true;
        eng.tick_with_dt(&mut cfg, 40.0, Local::now(), 0, None);
        eng.start_break(&cfg, None);
        eng.tick_with_dt(&mut cfg, 10.0, Local::now(), 0, None); // BreakEnded resets timers
        let ev5 = eng.tick_with_dt(&mut cfg, 85.0, Local::now(), 0, None);
        assert!(!ev5
            .iter()
            .any(|e| matches!(e, EngineEvent::WellnessReminder(_))));
    }

    #[test]
    fn simultaneous_due_reminders_emit_in_same_tick() {
        use crate::config::CustomReminder;

        let mut cfg = AppConfig::default();
        cfg.interval_hours = 1;
        cfg.smart_pause_enabled = false;
        cfg.blink_reminder_enabled = true;
        cfg.blink_interval_mins = 1; // 60s
        cfg.posture_reminder_enabled = false;
        cfg.custom_reminders.push(CustomReminder {
            id: "stretch".to_string(),
            title: "Stretch".to_string(),
            icon: "figure.walk".to_string(),
            size: ReminderSize::Small,
            interval_mins: 1, // 60s
            sound: "Tink".to_string(),
            stay_until_dismissed: false,
            enabled: true,
        });

        let mut eng = BreakEngine::new(&cfg);
        let ev = eng.tick_with_dt(&mut cfg, 60.0, Local::now(), 0, None);
        let reminder_ids: Vec<&str> = ev
            .iter()
            .filter_map(|e| match e {
                EngineEvent::WellnessReminder(p) => Some(p.id.as_str()),
                _ => None,
            })
            .collect();
        assert_eq!(reminder_ids, vec!["builtin-blink", "stretch"]);
    }
}
