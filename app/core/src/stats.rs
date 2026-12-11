use chrono::Local;
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};

pub const MIN_SCORE_SCREEN_SECS: f64 = 900.0; // 15 minutes
const MAX_RETAINED_DAYS: usize = 90;
const AUTO_SAVE_INTERVAL_SECS: f64 = 30.0;

/// Daily screen time and break adherence statistics for a single calendar date (`YYYY-MM-DD`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct DailyStats {
    pub date: String,
    pub active_screen_secs: f64,
    pub break_secs: f64,
    pub breaks_completed: u32,
    pub breaks_skipped: u32,
    pub breaks_snoozed: u32,
}

impl Default for DailyStats {
    fn default() -> Self {
        Self {
            date: Local::now().format("%Y-%m-%d").to_string(),
            active_screen_secs: 0.0,
            break_secs: 0.0,
            breaks_completed: 0,
            breaks_skipped: 0,
            breaks_snoozed: 0,
        }
    }
}

/// Computed Screen Score snapshot returned to the UI.
#[derive(Debug, Clone, Serialize)]
pub struct StatsSnapshot {
    pub selected_date: String,
    pub is_today: bool,
    pub available_dates: Vec<String>,
    pub active_screen_secs: f64,
    pub break_secs: f64,
    pub breaks_completed: u32,
    pub breaks_skipped: u32,
    pub breaks_snoozed: u32,
    pub score: Option<u32>,
    pub outer_ring_progress: f32,
    pub inner_ring_progress: f32,
    pub has_enough_data: bool,
    pub status_message: String,
}

/// Persistent store for daily statistics at
/// `~/Library/Application Support/LookCraft/stats.json`.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(default)]
pub struct StatsStore {
    pub days: BTreeMap<String, DailyStats>,
    #[serde(skip)]
    unsaved_secs: f64,
}

impl StatsStore {
    pub fn stats_path() -> PathBuf {
        #[cfg(target_os = "macos")]
        {
            let home = std::env::var_os("HOME")
                .map(PathBuf::from)
                .unwrap_or_else(|| PathBuf::from("."));
            home.join("Library")
                .join("Application Support")
                .join("LookCraft")
                .join("stats.json")
        }
        #[cfg(not(target_os = "macos"))]
        {
            let base = std::env::var_os("XDG_DATA_HOME")
                .map(PathBuf::from)
                .unwrap_or_else(|| {
                    std::env::var_os("HOME")
                        .map(PathBuf::from)
                        .unwrap_or_else(|| PathBuf::from("."))
                        .join(".local")
                        .join("share")
                });
            base.join("lookcraft").join("stats.json")
        }
    }

    pub fn load() -> Self {
        Self::load_from(&Self::stats_path())
    }

    pub fn load_from(path: &Path) -> Self {
        match fs::read_to_string(path) {
            Ok(contents) => serde_json::from_str(&contents).unwrap_or_default(),
            Err(_) => Self::default(),
        }
    }

    pub fn save(&mut self) -> Result<(), String> {
        let res = self.save_to(&Self::stats_path());
        if res.is_ok() {
            self.unsaved_secs = 0.0;
        }
        res
    }

    pub fn save_to(&mut self, path: &Path) -> Result<(), String> {
        self.prune_old_days();
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)
                .map_err(|e| format!("Failed to create stats directory: {e}"))?;
        }

        let json = serde_json::to_string_pretty(self)
            .map_err(|e| format!("Failed to serialize stats: {e}"))?;

        let tmp_name = match path.file_name().and_then(|n| n.to_str()) {
            Some(name) => format!(".{name}.tmp"),
            None => ".stats.json.tmp".to_string(),
        };
        let tmp_path = path.with_file_name(tmp_name);

        let mut file = fs::File::create(&tmp_path)
            .map_err(|e| format!("Failed to create temp stats file: {e}"))?;
        file.write_all(json.as_bytes())
            .map_err(|e| format!("Failed to write temp stats file: {e}"))?;
        file.sync_all()
            .map_err(|e| format!("Failed to sync temp stats file: {e}"))?;

        fs::rename(&tmp_path, path)
            .map_err(|e| format!("Failed to replace stats file: {e}"))?;

        self.unsaved_secs = 0.0;
        Ok(())
    }

    fn prune_old_days(&mut self) {
        while self.days.len() > MAX_RETAINED_DAYS {
            if let Some(oldest_key) = self.days.keys().next().cloned() {
                self.days.remove(&oldest_key);
            } else {
                break;
            }
        }
    }

    fn ensure_day(&mut self, date: &str) -> &mut DailyStats {
        self.days
            .entry(date.to_string())
            .or_insert_with(|| DailyStats {
                date: date.to_string(),
                ..DailyStats::default()
            })
    }

    /// Records active screen time (Working mode) and periodically flushes to disk.
    pub fn record_active_screen(&mut self, date: &str, secs: f64) {
        if secs <= 0.0 {
            return;
        }
        let day = self.ensure_day(date);
        day.active_screen_secs += secs;
        self.unsaved_secs += secs;
        if self.unsaved_secs >= AUTO_SAVE_INTERVAL_SECS {
            let _ = self.save();
        }
    }

    /// Records time spent in an active break.
    pub fn record_break_time(&mut self, date: &str, secs: f64) {
        if secs <= 0.0 {
            return;
        }
        let day = self.ensure_day(date);
        day.break_secs += secs;
        self.unsaved_secs += secs;
        if self.unsaved_secs >= AUTO_SAVE_INTERVAL_SECS {
            let _ = self.save();
        }
    }

    pub fn record_break_completed(&mut self, date: &str) {
        let day = self.ensure_day(date);
        day.breaks_completed += 1;
        let _ = self.save();
    }

    pub fn record_break_skipped(&mut self, date: &str) {
        let day = self.ensure_day(date);
        day.breaks_skipped += 1;
        let _ = self.save();
    }

    pub fn record_break_snoozed(&mut self, date: &str) {
        let day = self.ensure_day(date);
        day.breaks_snoozed += 1;
        let _ = self.save();
    }

    pub fn snapshot_for_date(
        &self,
        requested_date: Option<&str>,
        today: &str,
        break_interval_secs: u64,
    ) -> StatsSnapshot {
        let selected_date = requested_date
            .filter(|d| !d.is_empty())
            .unwrap_or(today)
            .to_string();
        let is_today = selected_date == today;

        let mut available_dates: Vec<String> = self.days.keys().cloned().collect();
        if !available_dates.iter().any(|d| d == today) {
            available_dates.push(today.to_string());
        }
        available_dates.sort();
        available_dates.reverse();

        let stats = self
            .days
            .get(&selected_date)
            .cloned()
            .unwrap_or_else(|| DailyStats {
                date: selected_date.clone(),
                ..DailyStats::default()
            });

        let (score, outer_ring_progress, inner_ring_progress, has_enough_data, status_message) =
            compute_screen_score(&stats, break_interval_secs);

        StatsSnapshot {
            selected_date,
            is_today,
            available_dates,
            active_screen_secs: stats.active_screen_secs,
            break_secs: stats.break_secs,
            breaks_completed: stats.breaks_completed,
            breaks_skipped: stats.breaks_skipped,
            breaks_snoozed: stats.breaks_snoozed,
            score,
            outer_ring_progress,
            inner_ring_progress,
            has_enough_data,
            status_message,
        }
    }
}

pub fn compute_screen_score(
    stats: &DailyStats,
    break_interval_secs: u64,
) -> (Option<u32>, f32, f32, bool, String) {
    if stats.active_screen_secs < MIN_SCORE_SCREEN_SECS {
        return (
            None,
            0.0,
            0.0,
            false,
            "Not enough screen time to calculate the score".to_string(),
        );
    }

    let total_attempts = stats.breaks_completed + stats.breaks_skipped;
    let adherence = if total_attempts == 0 {
        1.0_f64
    } else {
        (stats.breaks_completed as f64 / total_attempts as f64).clamp(0.0, 1.0)
    };
    let snooze_penalty = (stats.breaks_snoozed as f64 * 0.03).min(0.25);
    let inner_progress = (adherence - snooze_penalty).clamp(0.0, 1.0);

    let interval = (break_interval_secs.max(60)) as f64;
    let expected_breaks = (stats.active_screen_secs / interval).floor();
    let cadence = if expected_breaks <= 0.0 {
        1.0_f64
    } else {
        (stats.breaks_completed as f64 / expected_breaks).clamp(0.0, 1.0)
    };
    let outer_progress = cadence;

    let raw_score = (inner_progress * 60.0 + outer_progress * 40.0)
        .round()
        .clamp(0.0, 100.0) as u32;

    let msg = match raw_score {
        85..=100 => "Great balance of screen time and eye breaks".to_string(),
        65..=84 => "Good pace — keep taking breaks on schedule".to_string(),
        40..=64 => "Try to skip fewer breaks to protect your eyes".to_string(),
        _ => "High continuous screen load — take a break soon".to_string(),
    };

    (
        Some(raw_score),
        outer_progress as f32,
        inner_progress as f32,
        true,
        msg,
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    fn temp_stats_path(name: &str) -> PathBuf {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        std::env::temp_dir().join(format!("lookcraft_stats_{name}_{nanos}.json"))
    }

    #[test]
    fn screen_score_requires_minimum_screen_time() {
        let mut store = StatsStore::default();
        store.record_active_screen("2026-12-09", 600.0); // 10 mins < 15 mins

        let snap = store.snapshot_for_date(None, "2026-12-09", 1500);
        assert!(!snap.has_enough_data);
        assert_eq!(snap.score, None);
        assert_eq!(
            snap.status_message,
            "Not enough screen time to calculate the score"
        );
    }

    #[test]
    fn screen_score_computes_with_sufficient_data() {
        let mut store = StatsStore::default();
        store.record_active_screen("2026-12-09", 3000.0); // 50 mins (2 expected breaks at 25m)
        store.days.get_mut("2026-12-09").unwrap().breaks_completed = 2;

        let snap = store.snapshot_for_date(None, "2026-12-09", 1500);
        assert!(snap.has_enough_data);
        assert_eq!(snap.score, Some(100));
        assert!((snap.outer_ring_progress - 1.0).abs() < 1e-5);
        assert!((snap.inner_ring_progress - 1.0).abs() < 1e-5);
    }

    #[test]
    fn stats_store_roundtrip_and_date_selection() {
        let path = temp_stats_path("roundtrip");
        let mut store = StatsStore::default();
        store.days.insert(
            "2026-12-08".to_string(),
            DailyStats {
                date: "2026-12-08".to_string(),
                active_screen_secs: 1800.0,
                break_secs: 45.0,
                breaks_completed: 1,
                breaks_skipped: 0,
                breaks_snoozed: 0,
            },
        );
        store.save_to(&path).expect("save stats");

        let loaded = StatsStore::load_from(&path);
        let snap = loaded.snapshot_for_date(Some("2026-12-08"), "2026-12-09", 1500);
        assert!(!snap.is_today);
        assert_eq!(snap.selected_date, "2026-12-08");
        assert!(snap.has_enough_data);
        assert_eq!(snap.score, Some(100));
        assert_eq!(snap.available_dates, vec!["2026-12-09", "2026-12-08"]);

        let _ = fs::remove_file(&path);
    }
}
