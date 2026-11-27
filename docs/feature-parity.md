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
| Simulate mode (no equipment) | ✅ | 🟡 | Phone | Phone: Preferences ▸ Testing ▸ Simulate treadmill (`-kr-sim`, `-kr-sim-x N` speeds it up); TV demo run (`D`) |
| Bluetooth log + copy | ✅ | — | Phone | |
| Bluetooth explorer (dump all services) | ❌ | — | Phone | Low value now |

## Workouts

| Feature | iPhone | TV | Owner | Notes |
|---|---|---|---|---|
| Workout model (blocks: distance/time, pace/speed, incline) | ✅ | — | Phone (KicksCore) | `Workout.swift` is a placeholder shape, unused |
| Preset library (8×400, 6×800, 5×1 km, easy 30 min) | ✅ | — | Phone | |
| Quick builder: intervals (warm-up, reps × m @ pace, recovery s @ km/h, incline, cool-down) | ✅ | — | Phone | |
| Quick builder: steady / pace-capped | ✅ | — | Phone | |
| Save / edit / delete own workouts | ✅ | — | Phone | |
| Bar-chart preview of a workout | ✅ | — | Phone | |
| Player: auto speed + incline per block | ✅ | — | Phone | Incline Off must stay Off, workouts included |
| Player: wait for belt, then set speed | ✅ | — | Phone | |
| Player: 3-2-1 beeps + big countdown before each change | ✅ | ✅ | Phone (sound), both (visual) | |
| Player: pause / skip / end | ✅ | 🟡 | Phone | Phone Skip button; TV honours `skipBlock` but no remote button sends it yet |
| Block card: label, time or metres left, target, next block | ✅ | ✅ | Phone computes, both show | Phone formats it; TV `App/WorkoutHud.cs` draws it |
| **Interval strip** (blocks along the bottom, current highlighted, progress marker) | ✅ | ✅ | Phone sends, TV draws | Jim's must-have, TV especially |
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
| Record 1 Hz track (time, distance, speed, HR, cadence, altitude) | ✅ | — | Phone | Saved to disk every 15 s; a crashed run shows in Runs as "not saved" |
| TCX export, a lap per workout block | ✅ | — | Phone (KicksRecording) | Web app's shape; Creator "Splits"; tested as well-formed XML |
| Finish & save summary (time, distance, avg pace, avg HR, laps) | ✅ | ❌ | Phone; TV could show it | Finish sheet: Save / Keep going / Discard, per-lap table; Home ▸ Runs keeps the last 50 |
| Save / share the .tcx file | ✅ | — | Phone | Share sheet (Finish sheet and Runs) |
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

1. ✅ **Workouts on the phone** (26 Nov, kicks-ride 277f442).
2. ✅ **TV interval strip + block card + countdown** (26 Nov, kicks-ride-unity f184c83, local).
3. ~~Recording + TCX + Finish screen~~ (done 27 Nov), then **Strava** connect and upload.
4. TV HR tile, lap counter; snapshots; Claude-written workout import.
