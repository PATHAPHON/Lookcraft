# LookAway Mechanics

Extracted from `/Applications/LookAway.app` (`LookAway.sdef` and binary setting keys).

## Core Timer & Cycles
- **Work / Break Cycle**: Alternates between Work Mode and Break Mode (`start lookaway`, `stop lookaway`, `restart lookaway` in `LookAway.sdef`).
- **Break Interval**: 20 minutes (1200s) — *estimated* (standard 20-20-20 rule).
- **Break Duration**: 20 seconds — *estimated* (standard 20-20-20 rule).
- **Long Break Threshold**: Every 3 regular breaks (`longBreakThreshold` key) — *estimated*.
- **Long Break Duration**: 5 minutes (300s) (`longBreakTimeOptions` key) — *estimated*.

## Controls & Actions
- **Pause / Resume**: `pause`, `pause temporarily` (e.g. 15 min / 30 min / 1 hr), `resume` (`LookAway.sdef`).
- **Postpone Break**: `postpone break` by duration (default 1 min / 60s or 5 min / 300s) (`postponeDuration` key) — *estimated*.
- **Start Next / Long Break**: `start next break`, `start long break` (`LookAway.sdef`).

## Wellness Reminders
- **Blink Reminder**: Periodic reminder (`blinkReminderEnabled`, `blinkReminderFrequency` keys). Default 10 min — *estimated*.
- **Posture Reminder**: Periodic reminder (`postureReminderEnabled`, `postureReminderFrequency` keys). Default 30 min — *estimated*.
