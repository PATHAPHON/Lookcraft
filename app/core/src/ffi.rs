use std::ffi::{CStr, CString};
use std::os::raw::c_char;

use chrono::Local;
use serde::Serialize;

use crate::config::AppConfig;
use crate::engine::{AppMode, BreakEngine, EngineEvent, SmartPauseReason};
use crate::stats::StatsStore;

pub struct CoreHandle {
    config: AppConfig,
    engine: BreakEngine,
    stats: StatsStore,
}

#[derive(Serialize)]
struct StateSnapshot {
    mode: &'static str,
    smart_pause_reason: Option<String>,
    paused_until: Option<String>,
    is_long_break: bool,
    elapsed_secs: f64,
    total_secs: f64,
    remaining_secs: f64,
    formatted_remaining: String,
    completed_breaks: u32,
    can_skip_break: bool,
    balanced_skip_progress: f32,
    can_end_early: bool,
    snoozes_remaining: u32,
    nudge_active: bool,
}

#[derive(Serialize)]
#[serde(tag = "type")]
enum FfiEvent {
    PreBreakNudge { secs_remaining: u64 },
    BreakStarted { is_long: bool },
    BreakEnded { is_long: bool, skipped: bool },
    WellnessReminder {
        id: String,
        kind: String,
        title: String,
        icon: String,
        size: &'static str,
        sound: String,
        stay_until_dismissed: bool,
    },
}

impl From<EngineEvent> for FfiEvent {
    fn from(ev: EngineEvent) -> Self {
        match ev {
            EngineEvent::PreBreakNudge { secs_remaining } => {
                FfiEvent::PreBreakNudge { secs_remaining }
            }
            EngineEvent::BreakStarted { is_long } => FfiEvent::BreakStarted { is_long },
            EngineEvent::BreakEnded { is_long, skipped } => {
                FfiEvent::BreakEnded { is_long, skipped }
            }
            EngineEvent::WellnessReminder(payload) => FfiEvent::WellnessReminder {
                id: payload.id,
                kind: payload.kind,
                title: payload.title,
                icon: payload.icon,
                size: payload.size.as_str(),
                sound: payload.sound,
                stay_until_dismissed: payload.stay_until_dismissed,
            },
        }
    }
}

fn to_c_string(s: String) -> *mut c_char {
    CString::new(s)
        .unwrap_or_else(|_| CString::new("{}").unwrap())
        .into_raw()
}

fn snapshot(handle: &CoreHandle) -> StateSnapshot {
    let (mode, smart_pause_reason, paused_until, is_long_break, elapsed_secs, total_secs) =
        match &handle.engine.mode {
            AppMode::Working => ("working", None, None, false, 0.0, 0.0),
            AppMode::Stopped => ("stopped", None, None, false, 0.0, 0.0),
            AppMode::Paused { resume_at } => (
                "paused",
                None,
                resume_at.map(|dt| dt.format("%H:%M").to_string()),
                false,
                0.0,
                0.0,
            ),
            AppMode::SmartPaused { reason } => {
                let r = match reason {
                    SmartPauseReason::Idle => "Idle".to_string(),
                    SmartPauseReason::Meeting(app) => app.clone(),
                };
                ("smart_paused", Some(r), None, false, 0.0, 0.0)
            }
            AppMode::OutsideOfficeHours => ("outside_office_hours", None, None, false, 0.0, 0.0),
            AppMode::Break {
                is_long,
                elapsed_secs,
                total_secs,
            } => (
                "break",
                None,
                None,
                *is_long,
                *elapsed_secs,
                *total_secs,
            ),
        };

    StateSnapshot {
        mode,
        smart_pause_reason,
        paused_until,
        is_long_break,
        elapsed_secs,
        total_secs,
        remaining_secs: handle.engine.remaining_secs,
        formatted_remaining: handle.engine.formatted_remaining(),
        completed_breaks: handle.engine.completed_breaks,
        can_skip_break: handle.engine.can_skip_break(&handle.config),
        balanced_skip_progress: handle.engine.balanced_skip_progress(&handle.config),
        can_end_early: handle.engine.can_end_early(&handle.config),
        snoozes_remaining: handle.engine.snoozes_remaining(&handle.config),
        nudge_active: handle.engine.is_nudge_active(&handle.config),
    }
}

#[no_mangle]
pub extern "C" fn lookcraft_core_new() -> *mut CoreHandle {
    let config = AppConfig::load();
    let engine = BreakEngine::new(&config);
    let stats = StatsStore::load();
    Box::into_raw(Box::new(CoreHandle {
        config,
        engine,
        stats,
    }))
}

#[no_mangle]
pub unsafe extern "C" fn lookcraft_core_free(handle: *mut CoreHandle) {
    if !handle.is_null() {
        let mut h = Box::from_raw(handle);
        let _ = h.stats.save();
        drop(h);
    }
}

#[no_mangle]
pub unsafe extern "C" fn lookcraft_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        drop(CString::from_raw(ptr));
    }
}

#[no_mangle]
pub unsafe extern "C" fn lookcraft_core_tick(
    handle: *mut CoreHandle,
    idle_secs: u64,
    active_meeting: *const c_char,
) -> *mut c_char {
    if handle.is_null() {
        return to_c_string("[]".to_string());
    }
    let h = &mut *handle;
    let meeting = if active_meeting.is_null() {
        None
    } else {
        CStr::from_ptr(active_meeting).to_str().ok().filter(|s| !s.is_empty())
    };
    let engine_events = h.engine.tick(&mut h.config, idle_secs, meeting);
    let today = Local::now().format("%Y-%m-%d").to_string();
    h.stats
        .record_active_screen(&today, h.engine.last_working_dt());
    h.stats.record_break_time(&today, h.engine.last_break_dt());
    for ev in &engine_events {
        if let EngineEvent::BreakEnded { skipped, .. } = ev {
            if *skipped {
                h.stats.record_break_skipped(&today);
            } else {
                h.stats.record_break_completed(&today);
            }
        }
    }
    let events: Vec<FfiEvent> = engine_events.into_iter().map(FfiEvent::from).collect();
    to_c_string(serde_json::to_string(&events).unwrap_or_else(|_| "[]".to_string()))
}

#[no_mangle]
pub unsafe extern "C" fn lookcraft_core_get_state_json(handle: *mut CoreHandle) -> *mut c_char {
    if handle.is_null() {
        return to_c_string("{}".to_string());
    }
    let h = &*handle;
    let snap = snapshot(h);
    to_c_string(serde_json::to_string(&snap).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub unsafe extern "C" fn lookcraft_core_get_config_json(handle: *mut CoreHandle) -> *mut c_char {
    if handle.is_null() {
        return to_c_string("{}".to_string());
    }
    let h = &*handle;
    to_c_string(serde_json::to_string(&h.config).unwrap_or_else(|_| "{}".to_string()))
}

#[no_mangle]
pub unsafe extern "C" fn lookcraft_core_update_config_json(
    handle: *mut CoreHandle,
    json_ptr: *const c_char,
) -> bool {
    if handle.is_null() || json_ptr.is_null() {
        return false;
    }
    let h = &mut *handle;
    let Ok(json_str) = CStr::from_ptr(json_ptr).to_str() else {
        return false;
    };
    let Ok(new_cfg) = serde_json::from_str::<AppConfig>(json_str) else {
        return false;
    };
    h.config = new_cfg;
    let _ = h.config.save();
    true
}

#[no_mangle]
pub unsafe extern "C" fn lookcraft_core_start_break(
    handle: *mut CoreHandle,
    is_long: bool,
) -> *mut c_char {
    if handle.is_null() {
        return to_c_string("[]".to_string());
    }
    let h = &mut *handle;
    let ev = FfiEvent::from(h.engine.start_break(&h.config, Some(is_long)));
    to_c_string(serde_json::to_string(&vec![ev]).unwrap_or_else(|_| "[]".to_string()))
}

#[no_mangle]
pub unsafe extern "C" fn lookcraft_core_skip_break(handle: *mut CoreHandle) -> *mut c_char {
    if handle.is_null() {
        return to_c_string("[]".to_string());
    }
    let h = &mut *handle;
    let today = Local::now().format("%Y-%m-%d").to_string();
    let events: Vec<FfiEvent> = h
        .engine
        .skip_break(&h.config)
        .into_iter()
        .map(|ev| {
            h.stats.record_break_skipped(&today);
            FfiEvent::from(ev)
        })
        .collect();
    to_c_string(serde_json::to_string(&events).unwrap_or_else(|_| "[]".to_string()))
}

#[no_mangle]
pub unsafe extern "C" fn lookcraft_core_end_break_early(handle: *mut CoreHandle) -> *mut c_char {
    if handle.is_null() {
        return to_c_string("[]".to_string());
    }
    let h = &mut *handle;
    let today = Local::now().format("%Y-%m-%d").to_string();
    let events: Vec<FfiEvent> = h
        .engine
        .end_break_early(&h.config)
        .into_iter()
        .map(|ev| {
            h.stats.record_break_completed(&today);
            FfiEvent::from(ev)
        })
        .collect();
    to_c_string(serde_json::to_string(&events).unwrap_or_else(|_| "[]".to_string()))
}

#[no_mangle]
pub unsafe extern "C" fn lookcraft_core_snooze_break(
    handle: *mut CoreHandle,
    mins: u64,
) -> *mut c_char {
    if handle.is_null() {
        return to_c_string("[]".to_string());
    }
    let h = &mut *handle;
    let today = Local::now().format("%Y-%m-%d").to_string();
    let events: Vec<FfiEvent> = h
        .engine
        .snooze_break(&mut h.config, mins)
        .into_iter()
        .map(|ev| {
            let _ = h.config.save();
            h.stats.record_break_snoozed(&today);
            FfiEvent::from(ev)
        })
        .collect();
    to_c_string(serde_json::to_string(&events).unwrap_or_else(|_| "[]".to_string()))
}

#[no_mangle]
pub unsafe extern "C" fn lookcraft_core_register_escape(handle: *mut CoreHandle) -> *mut c_char {
    if handle.is_null() {
        return to_c_string("[]".to_string());
    }
    let h = &mut *handle;
    let today = Local::now().format("%Y-%m-%d").to_string();
    let events: Vec<FfiEvent> = h
        .engine
        .register_escape_press(&mut h.config)
        .into_iter()
        .map(|ev| {
            let _ = h.config.save();
            if matches!(ev, EngineEvent::BreakEnded { skipped: true, .. }) {
                h.stats.record_break_skipped(&today);
            }
            FfiEvent::from(ev)
        })
        .collect();
    to_c_string(serde_json::to_string(&events).unwrap_or_else(|_| "[]".to_string()))
}

#[no_mangle]
pub unsafe extern "C" fn lookcraft_core_postpone_work(handle: *mut CoreHandle, secs: u64) {
    if !handle.is_null() {
        (&mut *handle).engine.postpone_work(secs);
    }
}

#[no_mangle]
pub unsafe extern "C" fn lookcraft_core_toggle_pause(handle: *mut CoreHandle) {
    if !handle.is_null() {
        (&mut *handle).engine.toggle_pause();
    }
}

#[no_mangle]
pub unsafe extern "C" fn lookcraft_core_pause_for_minutes(handle: *mut CoreHandle, mins: u64) {
    if !handle.is_null() {
        (&mut *handle).engine.pause_for_minutes(mins);
    }
}

#[no_mangle]
pub unsafe extern "C" fn lookcraft_core_reset_timer(handle: *mut CoreHandle) {
    if !handle.is_null() {
        let h = &mut *handle;
        h.engine.reset_timer(&h.config);
    }
}

#[no_mangle]
pub unsafe extern "C" fn lookcraft_core_stop(handle: *mut CoreHandle) {
    if !handle.is_null() {
        let h = &mut *handle;
        h.engine.stop();
        let _ = h.stats.save();
    }
}

#[no_mangle]
pub unsafe extern "C" fn lookcraft_core_start(handle: *mut CoreHandle) {
    if !handle.is_null() {
        let h = &mut *handle;
        h.engine.start(&h.config);
    }
}

#[no_mangle]
pub unsafe extern "C" fn lookcraft_core_get_stats_json(
    handle: *mut CoreHandle,
    date_ptr: *const c_char,
) -> *mut c_char {
    if handle.is_null() {
        return to_c_string("{}".to_string());
    }
    let h = &*handle;
    let requested = if date_ptr.is_null() {
        None
    } else {
        CStr::from_ptr(date_ptr).to_str().ok().filter(|s| !s.is_empty())
    };
    let today = Local::now().format("%Y-%m-%d").to_string();
    let snap = h
        .stats
        .snapshot_for_date(requested, &today, h.config.break_interval_secs());
    to_c_string(serde_json::to_string(&snap).unwrap_or_else(|_| "{}".to_string()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ffi_lifecycle_and_break_flow() {
        unsafe {
            let cfg = AppConfig::default();
            let engine = BreakEngine::new(&cfg);
            let stats = StatsStore::default();
            let handle = Box::into_raw(Box::new(CoreHandle {
                config: cfg,
                engine,
                stats,
            }));

            let state_ptr = lookcraft_core_get_state_json(handle);
            let state_str = CStr::from_ptr(state_ptr).to_str().unwrap().to_string();
            assert!(state_str.contains("\"mode\":\"working\""));
            lookcraft_free_string(state_ptr);

            lookcraft_core_stop(handle);
            let stopped_ptr = lookcraft_core_get_state_json(handle);
            let stopped_str = CStr::from_ptr(stopped_ptr).to_str().unwrap().to_string();
            assert!(stopped_str.contains("\"mode\":\"stopped\""));
            lookcraft_free_string(stopped_ptr);

            lookcraft_core_start(handle);
            let started_ptr = lookcraft_core_get_state_json(handle);
            let started_str = CStr::from_ptr(started_ptr).to_str().unwrap().to_string();
            assert!(started_str.contains("\"mode\":\"working\""));
            lookcraft_free_string(started_ptr);

            let stats_ptr = lookcraft_core_get_stats_json(handle, std::ptr::null());
            let stats_str = CStr::from_ptr(stats_ptr).to_str().unwrap().to_string();
            assert!(stats_str.contains("\"has_enough_data\":false"));
            lookcraft_free_string(stats_ptr);

            lookcraft_core_postpone_work(handle, 60);

            let ev_ptr = lookcraft_core_start_break(handle, false);
            let ev_str = CStr::from_ptr(ev_ptr).to_str().unwrap().to_string();
            assert!(ev_str.contains("BreakStarted"));
            lookcraft_free_string(ev_ptr);

            let skip_ptr = lookcraft_core_skip_break(handle);
            lookcraft_free_string(skip_ptr);

            lookcraft_core_free(handle);
        }
    }
}
