# Handover: features (web app → iPhone + Unity TV)

For a new Claude Code session picking up the **functionality** work on Splits (was Kicks Ride /
Virtual Trainer). Written 27 Nov 2026. This file: `/Users/jimcampbell/claude/kicks-ride/docs/HANDOVER_features.md`.

Read first:
- `/Users/jimcampbell/claude/kicks-ride/CLAUDE.md`: project background, hardware facts, decisions
- `/Users/jimcampbell/claude/kicks-ride/docs/feature-parity.md`: the full feature table (status and owner per feature)
- `/Users/jimcampbell/claude/kicks-ride-unity/README.md`: Unity project layout, phone link protocol, controls, gotchas
- Shared notes folder for this group of sessions (other sessions' notes):
  `/Users/jimcampbell/Library/Application Support/Claude/side-session-notes/local_86c34408-0fec-431a-8464-d0029dc4d474/`

## The job

Rebuild everything the original three.js web app (`/Users/jimcampbell/claude/kicks-ride/index.html`) did into the current stack:

- **iPhone app** (`/Users/jimcampbell/claude/kicks-ride/apple/KicksRide`, Swift/SwiftUI; shared package `/Users/jimcampbell/claude/kicks-ride/apple/Packages/KicksCore`) = the brain. Owns the treadmill/HR BLE
  connection, workouts, recording, Strava. Must work fully without a TV.
- **Unity TV app** (`/Users/jimcampbell/claude/kicks-ride-unity`, Unity 6000.6.9f1 URP, tvOS) = the display. Joins
  the phone over Bonjour + WebSocket (KicksLink JSON) and draws what the phone sends.

Work in small, testable slices so Jim can feed back on features without waiting on the visuals
work. A separate **visuals session** works in the same Unity project at the same time (arena look,
sky/weather with Enviro 3, trainer character, splash).

## Done so far

Relative paths below starting `apple/`, `docs/`, `tools/` or `index.html` are under `/Users/jimcampbell/claude/kicks-ride`; paths
starting `Assets/`, `Tools/` or `Notes/` are under `/Users/jimcampbell/claude/kicks-ride-unity`.

| Slice | Where | Commit |
|---|---|---|
| Parity doc | `/Users/jimcampbell/claude/kicks-ride/docs/feature-parity.md` | kicks-ride d392d94, c1b0627 |
| 1. Phone workouts | KicksCore + iPhone app | kicks-ride 277f442 (pushed) |
| 2. TV workout HUD | `/Users/jimcampbell/claude/kicks-ride-unity/Assets/Scripts/App/` | kicks-ride-unity f184c83 (local only) |
| 3. Recording + TCX + Finish | KicksRecording + `apple/KicksRide/Runs.swift` | kicks-ride e9eacb3 (pushed) |

**Slice 1: phone workouts**
- `Packages/KicksCore/Sources/KicksCore/Workout.swift`: `Workout` (plan = `.intervals(IntervalPlan)`
  / `.steady(SteadyPlan)` / `.blocks([Block])`), `Block` (kind warmup/work/recovery/cooldown,
  length distance or time, target pace or speed, incline), presets with ids `p-…` (8×400, 6×800,
  5×1 km, easy 30 min), and `WorkoutPlayer` (pure logic: `advance(seconds:metres:speedKmh:)` returns
  `.started(i)` / `.countdown(n)` / `.finished`; `skip()`; `remainingText`, `progress`, `countdown`).
  Reps end on distance, recoveries on time, same as the web app. Also `Format.parsePace` etc.
- `SessionState` gained the TV-facing workout fields: `workoutName`, `blocks: [StripBlock]`,
  `blockIndex`, `blockProgress`, `blockLeft` ("1:23" / "240 m"), `blockTarget`, `nextBlock`,
  `countdown`. The phone formats all the text; the TV only draws it.
- Tests: `Tests/KicksCoreTests/WorkoutTests.swift` (26 tests in the package, all pass:
  `cd /Users/jimcampbell/claude/kicks-ride/apple/Packages/KicksCore && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`).
- App: `KicksRide/Workouts.swift` (`WorkoutLibrary` in UserDefaults `kr.workouts`, `WorkoutsView`
  picker, `WorkoutBuilderView`, `PaceField`, `WorkoutChart` used for library, builder and the run
  strip), `KicksRide/Beeper.swift` (AVAudioEngine sine beeps, mixes with music, **no ducking**: the
  session stays active all run, so ducking would last the whole run),
  `KicksRide/RunView.swift` (`RunSession` ticks at 4 Hz; state goes to the TV once a second or at
  once on a block change/countdown; block start sets speed now or once the belt runs; incline per
  block unless incline mode is Off; belt stopping mid-workout re-sends the speed on restart; Skip;
  TV `skipBlock` honoured), Home ▸ Workout row, Start button says "Start 8 × 400 m".
- Preferences ▸ Testing ▸ **Simulate treadmill** (`kr.simulate`): with no machine connected, a fake
  belt follows the workout and the ±0.5 buttons.
- Launch args: `-kr-sim`, `-kr-sim-x N` (simulated runs N× faster, testing only),
  `-kr-workout <id>` (`p-run-400`, or `""` for freestyle), `-kr-screen workouts|run|…`.

**Slice 2: TV workout HUD**
- `Assets/Scripts/App/WorkoutHud.cs`: interval strip along the bottom (1600×64 at 1080p, bars sized
  by estimated seconds and coloured by kind, done blocks dimmed, current highlighted, eased white
  marker), block card bottom-left, big countdown box mid-screen. Attaches itself to the Hud's
  canvas via `[RuntimeInitializeOnLoadMethod]`, so no Hud/Session/scene-builder edits.
- Only edit to existing code: `Link.cs` `SessionState` gained the workout fields + `[Serializable]
  StripBlock`. JsonUtility reads missing (nil) keys as null/0, so freestyle runs just hide the layer.

**How it was tested**: unit tests; iPhone app in the iOS simulator with a sped-up fake 8×400
(warm-up → countdown → Rep 1 at 14.1 km/h); the same simulator phone linked to the Unity editor in
Play mode and the TV strip/card followed it live; TV countdown checked by injecting a state message.
**Not yet tried on the real treadmill, phone or Apple TV.**

**Slice 3: recording** (27 Nov)
- `KicksRecording/Recording.swift`: `Recording` (1 Hz `TrackPoint`s on the run's own clock, `lapStarts`/`lapTitles`,
  `laps`, summary, `tcx()`), `RunStore` (Application Support/Runs, JSON per run, last 50, `exportTCX`). Tests in
  `RecordingTests.swift` (33 package tests pass).
- `RunSession` records while not paused, saves every 15 points; lap on `.started(i>0)` and "Freestyle" after
  the workout finishes. End → `FinishView` (run frozen, belt still going): Save (stops belt, Share .tcx),
  Keep going, Discard. Home ▸ Runs (`RunsView`/`RunDetailView`). `-kr-finish-after N`, `-kr-screen runs`.
- With `-kr-sim-x`, points come every tick (5 sim-s at 20×), not 1 Hz. Not yet sent to the TV.

## Next slices (in order)

3. ~~**Recording + TCX + Finish screen**~~ done (see above). Original brief: (phone; `/Users/jimcampbell/claude/kicks-ride/apple/Packages/KicksCore/Sources/KicksRecording/Recording.swift` is a stub). Port from `/Users/jimcampbell/claude/kicks-ride/index.html`
   (`recordPoint`, `buildTCX`, `openDone`, around lines 1036–1100):
   - 1 Hz track points: time, distance, speed (m/s), HR, cadence, altitude (flat track → constant
     60 m, or integrate incline: `alt += v·dt·incline/100`). Skip while paused.
   - A lap per workout block: record the point index at each `.started(i)`. Freestyle = one lap.
   - TCX: `Sport="Running"`, `ns3:TPX` Speed, `RunCadence` = spm/2, Creator "Kicks Ride" (or the new
     name). Keep the web app's shape; it uploaded fine to Strava.
   - End run → Finish sheet instead of discarding: time, distance, avg pace, avg HR, laps; Save/share
     the .tcx (share sheet), Keep going, Discard. Current End dialog says "this run won't be kept yet".
   - Optional: send a summary to the TV (new `LinkMessage` case; the Unity side would need it too).
   - Persist the last run to disk so a crash or accidental close doesn't lose it.
4. **Strava** (phone). Relay `https://kicks-ride-strava.jim-campbell.workers.dev` (`/token`,
   `/refresh`, `/upload`, `/upload/:id`), client id 295158, scope `activity:write`. The web app's
   redirect is `https://mrjimcampbell.github.io/kicks-ride/`; a native app needs
   `ASWebAuthenticationSession` and a redirect it can catch. Check what Strava allows as the
   callback domain (currently mrjimcampbell.github.io) and whether the relay needs a small change.
   Upload as TCX with `trainer=1`, `external_id` unique per run, poll `/upload/:id` up to ~40 s. Read
   64-bit ids as strings (see commit 714ca13). Tokens in the Keychain. **Never put the client
   secret in the app or in chat**; it lives only in the Cloudflare Worker.
5. Smaller gaps: TV HR tile and lap counter (HR is already sent, not drawn); a TV remote button for
   `skipBlock`; snapshots (TV renders, phone triggers; save to Photos); importing workouts Claude
   writes in plain language (JSON `Workout` with `.blocks` paste or share); the run continuing when
   the phone is locked (the 4 Hz SwiftUI timer stops in the background; BLE stays alive).
   Bike/ERG and "follow course" incline stay parked.

Update the Status columns in `/Users/jimcampbell/claude/kicks-ride/docs/feature-parity.md` as slices land.

## Rules (important)

**Repos**
- `/Users/jimcampbell/claude/kicks-ride` is public on GitHub: commit and push each slice (Jim gave standing
  permission). `git push` worked from the shell on 26 Nov.
- `/Users/jimcampbell/claude/kicks-ride-unity` is **local only** (paid assets): commit, **never push**.
- Commit only the files you changed (`git add <paths>`, never `-A`). Commit messages end with the
  Co-Authored-By line.
- Don't commit `Notes/` (Jim's brainstorming space, not instructions) or `.DS_Store`.

**Sharing the Unity project with the visuals session**
- One Unity Editor runs on the project and both sessions drive it. Before any `unity command`,
  recompile, Play mode or build, check `/Users/jimcampbell/claude/kicks-ride-unity/.editor-lock`. If it exists and is under
  30 min old, wait or do phone work. Otherwise write your session name + time into it, do the work,
  delete it straight after.
- **Don't drop .cs files into `Assets/` while the other session holds the lock**: Unity's
  auto-refresh would recompile under them. Draft in the scratchpad, copy in once you hold the lock.
- Your code goes in `Assets/Scripts/App/` and `Assets/Editor/App/`. Touch `Session.cs`, `Link.cs`,
  `Hud.cs` only for minimal hooks, and say so in the commit.
- Hands off: scene builders, shaders, materials, `Mood.cs`, `DevLibrary*`, trainer/character,
  Enviro, splash.
- After Play mode, revert drift in `Assets/Settings/High_RPAsset.asset` and `DemoPost.asset` with
  `git checkout`.
- Use `FindAnyObjectByType` (`FindFirstObjectByType` is deprecated in 6000.6 and warns).

**Devices**
- Don't install on the TVs or the iPhone without telling Jim first (free account, 7-day cycle).
  Installs: `/Users/jimcampbell/claude/kicks-ride-unity/Tools/install_tv.sh "<TV name>"` and
  `/Users/jimcampbell/claude/kicks-ride/tools/install-iphone.sh`, run via the terminal panel.

## How to test

- **Phone build** (`xcode-select` points at the Command Line Tools, so prefix it):
  `cd /Users/jimcampbell/claude/kicks-ride/apple && xcodegen && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project KicksRide.xcodeproj -scheme KicksRide -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/claude-501/kr-dd build CODE_SIGNING_ALLOWED=NO`
- **Simulator**: the Claude simulator panel won't attach until Jim runs
  `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`. Meanwhile drive it headlessly
  with `xcrun simctl` (same `DEVELOPER_DIR`): boot iPhone 18 Pro
  (F87733A4-11A8-4965-A6DF-DFBB353C28B3), `simctl install`, then
  `simctl launch <udid> com.mrjimcampbell.kicksride -kr-sim -kr-sim-x 5 -kr-workout p-run-400 -kr-screen run`,
  `simctl io <udid> screenshot <file>`. No taps via simctl, so use launch args to reach screens.
  `-kr-sim-x 20` makes block changes quick to reach but the 3-2-1 too short to screenshot; 5× works.
- **Phone + TV together**: with the editor in Play mode (`unity command editor.playmode start`),
  the simulator phone app links to it over Bonjour automatically. Capture with
  `unity command capture game_view --width 1920 --height 1080 --output-path <file>`. To feed the TV a
  hand-made state, call `Link.Handle(json)` by reflection through `unity command script eval`
  (it's private). Kill the simulator app first, or its `idle` messages reset the TV.
- Load the `unity:unity-cli` skill before driving the editor; pass `--caller plugin --skill unity-cli`.

## Things noticed (not fixed, not ours)

- Play mode on 26 Nov: some frames showed the sky/far scene blown out to flat white (sunset mood).
  Logged for the visuals session in the shared notes folder (`functionality-session.md`).
- The simulator phone app linked to "Jim's Mac Studio" on the network: a real TV may pick up a
  simulated run while you test. Harmless, but worth knowing.

## Working with Jim

Short, plain-English updates with a TLDR at the end; labelled comparison images; self-review before
presenting. Tell him what to try on the device for each slice. Big legible numbers matter (he runs
without glasses). He mostly runs 8 × 400 m with ~1 min walk recoveries, 800s, 1 km reps and
pace-capped easy runs, in front of a Samsung Frame via the Apple TV.
