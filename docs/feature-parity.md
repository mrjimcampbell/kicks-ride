# Feature parity: web app → iPhone + Unity TV

What the original three.js web app (`index.html`) does, and where each feature stands in the
current stack: the **iPhone app** (`apple/KicksRide`, the brain) and the **Unity TV app**
(`~/claude/kicks-ride-unity`, the display). Written 26 Nov 2026; update the Status column as
slices land.

Key: ✅ done · 🟡 partly · ❌ missing · — not applicable.
Owner = which side should hold the logic. The TV only ever *shows* what the phone sends,
unless noted.

## Hardware and control

| Feature (web app) | iPhone | TV | Owner | Notes |
|---|---|---|---|---|
| FTMS connect, auto-detect treadmill vs bike | ✅ | — | Phone | `BluetoothHub` + `MachineConnection` |
| Remembered devices + auto-reconnect | ✅ | — | Phone | Better than the web app (which had none) |
| HR strap (0x180D), footpod cadence (RSC 0x1814) | ✅ | — | Phone | Three slots: machine / HR / footpod |
| Treadmill: Set Speed, resend if ignored (5 s, 3 tries) | ✅ | — | Phone | |
| Treadmill: incline Off / Fixed | ✅ | — | Phone | |
| Treadmill: incline "Follow course" | ❌ | — | Phone | Track is flat, so parked until there's a hilly route |
| Never starts the belt; End = stop (FR30z: slow to min) | ✅ | — | Phone | |
| Speed ±0.5 / incline ± step buttons in a run | ✅ | ✅ | Phone | TV Siri Remote ↑↓ sends speedUp/Down |
| Pause / resume | ✅ | ✅ | Phone | TV play/pause sends pause/resume |
| Auto-pause when the belt stops | ✅ | — | Phone | |
| Bike: Course sim gradient, ERG, fixed grade, physics speed | ❌ | — | Phone | Bike parked (11 Nov decision) |
| Simulate mode (no equipment) | ❌ | 🟡 | Phone | TV has a demo run (`D` / `-kr-demo`); phone has no simulator, which also blocks testing workouts in the iOS simulator → add a small sim |
| Bluetooth log + copy | ✅ | — | Phone | |
| Bluetooth explorer (dump all services) | ❌ | — | Phone | Low value now |

## Workouts

| Feature | iPhone | TV | Owner | Notes |
|---|---|---|---|---|
| Workout model (blocks: distance/time, pace/speed, incline) | 🟡 | — | Phone (KicksCore) | `Workout.swift` is a placeholder shape, unused |
| Preset library (8×400, 6×800, easy 30 min; 3 bike) | ❌ | — | Phone | |
| Quick builder: intervals (warm-up, reps × m @ pace, recovery s @ km/h, incline, cool-down) | ❌ | — | Phone | |
| Quick builder: steady / pace-capped | ❌ | — | Phone | |
| Save / edit / delete own workouts | ❌ | — | Phone | |
| Bar-chart preview of a workout | ❌ | — | Phone | |
| Player: auto speed + incline per block | ❌ | — | Phone | Incline Off must stay Off, workouts included |
| Player: wait for belt, then set speed | ❌ | — | Phone | |
| Player: 3-2-1 beeps + big countdown before each change | ❌ | ❌ | Phone (sound), both (visual) | |
| Player: pause / skip / end | ❌ | ❌ | Phone | `skipBlock` command already exists in the link, unused |
| Block card: label, time or metres left, target, next block | ❌ | ❌ | Phone computes, both show | `blockTitle`/`blockRemaining` exist in `SessionState`, never filled |
| **Interval strip** (blocks along the bottom, current highlighted, progress marker) | ❌ | ❌ | Phone sends, TV draws | Jim's must-have, TV especially |
| Workout-complete chime → summary | ❌ | ❌ | Phone | |
| Bike FTP-% ERG workouts | ❌ | — | Phone | Parked with the bike |
| Workouts written by Claude in plain language | ❌ | — | Phone | Needs an import format (JSON paste / share) |

## HUD

| Feature | iPhone | TV | Owner | Notes |
|---|---|---|---|---|
| Pace (hero), distance, time | ✅ | ✅ | Both | |
| Heart rate | ✅ | ❌ | Both | Sent to the TV, not drawn |
| Speed, incline, cadence | ✅ | ❌ | Both | TV shows pace/km/time only |
| Lap counter | ❌ | ❌ | TV | 400 m laps are natural on the track |
| HUD text size Normal / Large / XL | ✅ | ❌ | Each | TV is big by default |
| Paused / waiting-for-belt state | ✅ | 🟡 | Both | TV shows PAUSED only |
| First-person / chase views | — | ✅ | TV | Many more cameras on the TV now |

## Recording and sharing

| Feature | iPhone | TV | Owner | Notes |
|---|---|---|---|---|
| Record 1 Hz track (time, distance, speed, HR, cadence, altitude) | ❌ | — | Phone | |
| TCX export, a lap per workout block | ❌ | — | Phone (KicksRecording) | Stub only |
| Finish & save summary (time, distance, avg pace, avg HR, laps) | ❌ | ❌ | Phone; TV could show it | End currently discards the run |
| Save / share the .tcx file | ❌ | — | Phone | Share sheet |
| Strava connect (OAuth via relay) | ❌ | — | Phone | `ASWebAuthenticationSession`; needs a redirect the relay or app can catch |
| Strava direct upload + status polling | ❌ | — | Phone | Relay `/upload`, `/upload/:id`; 64-bit ids as strings |
| CSV calibration log | ❌ | — | Phone | Low value now |
| Snapshots (manual + ≤3 random auto) with stats overlay | ❌ | ❌ | TV renders, phone triggers | `snapshot` command exists; save to Photos |

## Other

| Feature | iPhone | TV | Owner | Notes |
|---|---|---|---|---|
| Keep screen awake | ✅ | ✅ | Each | |
| Keyboard shortcuts | — | ✅ | TV | Siri Remote / Mac keys |
| Weight, FTP settings | ✅ | — | Phone | Stored, unused |

## Build order

1. **Workouts on the phone** (model, presets, quick builder, library, player with countdown and
   skip) + the block info and strip data in `SessionState`. Phone-only runs work fully.
2. **TV interval strip + block card + countdown** (Unity, `Assets/Scripts/App/`).
3. **Recording + TCX + Finish screen** (phone), then **Strava** connect and upload.
4. Small phone simulator (fake belt) so workouts can be tested without the treadmill.
5. TV HR tile, lap counter; snapshots; Claude-written workout import.
