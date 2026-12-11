use std::fs;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;
use window_vibrancy::{apply_vibrancy, NSVisualEffectMaterial, NSVisualEffectState};

/// Apply macOS `NSVisualEffectView` frosted glass vibrancy behind transparent window pixels.
pub fn apply_vibrancy_to_window(cc: &eframe::CreationContext<'_>) {
    if let Err(err) = apply_vibrancy(
        cc,
        NSVisualEffectMaterial::FullScreenUI,
        Some(NSVisualEffectState::Active),
        None,
    ) {
        eprintln!("Warning: failed to apply macOS vibrancy: {err}");
    }
}

const LAUNCH_AGENT_LABEL: &str = "com.lookcraft.app";
const APP_EXECUTABLE_PATH: &str = "/Applications/LookCraft.app/Contents/MacOS/lookcraft";
const MONITOR_POLL_INTERVAL: Duration = Duration::from_secs(5);

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct SystemStatus {
    pub idle_secs: u64,
    pub active_meeting: Option<String>,
}

/// Play a macOS system sound by name (e.g. "Glass", "Ping", "Pop") without blocking.
pub fn play_sound(name: &str) {
    let trimmed = name.trim();
    if trimmed.is_empty() {
        return;
    }
    let clean = trimmed.strip_suffix(".aiff").unwrap_or(trimmed);
    // Reject path separators to keep lookups inside /System/Library/Sounds.
    if clean.contains('/') || clean.contains('\\') || clean.contains("..") {
        return;
    }
    let path = format!("/System/Library/Sounds/{clean}.aiff");
    let _ = Command::new("afplay")
        .arg(path)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
}

/// Escape a string for inclusion inside an AppleScript double-quoted string literal.
fn escape_applescript_string(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        match ch {
            '\\' => out.push_str("\\\\"),
            '"' => out.push_str("\\\""),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c => out.push(c),
        }
    }
    out
}

/// Send a macOS user notification via osascript without blocking.
pub fn send_notification(title: &str, subtitle: &str, body: &str) {
    let title_esc = escape_applescript_string(title);
    let body_esc = escape_applescript_string(body);
    let script = if subtitle.trim().is_empty() {
        format!("display notification \"{body_esc}\" with title \"{title_esc}\"")
    } else {
        let subtitle_esc = escape_applescript_string(subtitle);
        format!(
            "display notification \"{body_esc}\" with title \"{title_esc}\" subtitle \"{subtitle_esc}\""
        )
    };

    let _ = Command::new("osascript")
        .arg("-e")
        .arg(script)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
}

/// Put the display to sleep / lock the Mac screen without blocking.
pub fn lock_screen() {
    let _ = Command::new("pmset")
        .arg("displaysleepnow")
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn();
}

/// Start a background thread polling macOS idle time and active meeting apps every 5 seconds.
pub fn start_system_monitor() -> Arc<Mutex<SystemStatus>> {
    let status = Arc::new(Mutex::new(SystemStatus::default()));
    let status_clone = Arc::clone(&status);

    let _ = thread::Builder::new()
        .name("macos-system-monitor".to_string())
        .spawn(move || loop {
            let idle_secs = query_idle_secs().unwrap_or(0);
            let active_meeting = query_active_meeting();
            if let Ok(mut guard) = status_clone.lock() {
                guard.idle_secs = idle_secs;
                guard.active_meeting = active_meeting;
            }
            thread::sleep(MONITOR_POLL_INTERVAL);
        });

    status
}

fn query_idle_secs() -> Option<u64> {
    let output = Command::new("ioreg")
        .args(["-c", "IOHIDSystem"])
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let stdout = String::from_utf8_lossy(&output.stdout);
    parse_hid_idle_time(&stdout)
}

/// Parse `HIDIdleTime` (nanoseconds) from `ioreg -c IOHIDSystem` output into whole seconds.
pub fn parse_hid_idle_time(ioreg_output: &str) -> Option<u64> {
    for line in ioreg_output.lines() {
        if let Some(idx) = line.find("\"HIDIdleTime\"") {
            let rest = &line[idx..];
            if let Some(eq_idx) = rest.find('=') {
                let num_str = rest[eq_idx + 1..].trim();
                if let Ok(nanos) = num_str.parse::<u64>() {
                    return Some(nanos / 1_000_000_000);
                }
            }
        }
    }
    None
}

fn query_active_meeting() -> Option<String> {
    let output = Command::new("ps")
        .args(["-axo", "comm"])
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let stdout = String::from_utf8_lossy(&output.stdout);
    detect_meeting_in_process_list(&stdout)
}

/// Detect known video call / streaming applications from `ps -axo comm` output.
pub fn detect_meeting_in_process_list(ps_output: &str) -> Option<String> {
    for line in ps_output.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed == "COMM" {
            continue;
        }
        let basename = trimmed.rsplit('/').next().unwrap_or(trimmed);

        if basename == "CptHost" || basename == "zoom.us" {
            return Some("Zoom".to_string());
        }
        if basename == "FaceTime" {
            return Some("FaceTime".to_string());
        }
        if basename == "MSTeams"
            || basename == "Microsoft Teams"
            || basename.starts_with("Microsoft Teams")
        {
            return Some("Microsoft Teams".to_string());
        }
        if basename == "Webex" || basename.starts_with("Cisco Webex") || basename == "Meeting Center"
        {
            return Some("Webex".to_string());
        }
        if basename == "OBS" {
            return Some("OBS".to_string());
        }
    }
    None
}

fn launch_agent_plist_path() -> Result<PathBuf, String> {
    let home = std::env::var("HOME")
        .map_err(|e| format!("Could not resolve HOME directory: {e}"))?;
    Ok(PathBuf::from(home)
        .join("Library")
        .join("LaunchAgents")
        .join(format!("{LAUNCH_AGENT_LABEL}.plist")))
}

/// Check whether the LookCraft LaunchAgent plist is installed.
pub fn is_launch_at_login() -> bool {
    launch_agent_plist_path()
        .map(|path| path.exists())
        .unwrap_or(false)
}

/// Enable or disable Launch at Login by writing or removing `~/Library/LaunchAgents/com.lookcraft.app.plist`.
pub fn set_launch_at_login(enabled: bool) -> Result<(), String> {
    let path = launch_agent_plist_path()?;
    if enabled {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)
                .map_err(|e| format!("Failed to create LaunchAgents directory: {e}"))?;
        }
        let plist = format!(
            r#"<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>{LAUNCH_AGENT_LABEL}</string>
    <key>ProgramArguments</key>
    <array>
        <string>{APP_EXECUTABLE_PATH}</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <false/>
</dict>
</plist>
"#
        );
        fs::write(&path, plist)
            .map_err(|e| format!("Failed to write LaunchAgent plist: {e}"))?;
    } else if path.exists() {
        fs::remove_file(&path)
            .map_err(|e| format!("Failed to remove LaunchAgent plist: {e}"))?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_hid_idle_time_nanos_to_secs() {
        let sample = r#"
        +-o IOHIDSystem  <class IOHIDSystem, id 0x100000462, registered, matched, active, busy 0 (1 ms), retain 15>
            | | |   "HIDIdleTime" = 12850011750
        "#;
        assert_eq!(parse_hid_idle_time(sample), Some(12));
    }

    #[test]
    fn detects_active_meetings_from_ps_output() {
        let zoom = "COMM\n/sbin/launchd\n/Applications/zoom.us.app/Contents/MacOS/zoom.us\n";
        assert_eq!(detect_meeting_in_process_list(zoom), Some("Zoom".to_string()));

        let obs = "COMM\n/Applications/OBS.app/Contents/MacOS/OBS\n";
        assert_eq!(detect_meeting_in_process_list(obs), Some("OBS".to_string()));

        let teams = "COMM\n/Applications/Microsoft Teams.app/Contents/MacOS/MSTeams\n";
        assert_eq!(
            detect_meeting_in_process_list(teams),
            Some("Microsoft Teams".to_string())
        );

        let none = "COMM\n/sbin/launchd\n/usr/libexec/logd\n";
        assert_eq!(detect_meeting_in_process_list(none), None);
    }

    #[test]
    fn escapes_applescript_special_chars() {
        assert_eq!(
            escape_applescript_string("Look \"up\"\nNow\\here"),
            "Look \\\"up\\\"\\nNow\\\\here"
        );
    }
}
