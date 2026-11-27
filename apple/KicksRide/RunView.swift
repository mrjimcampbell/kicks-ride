import SwiftUI
import KicksCore
import KicksFTMS
import KicksLink
import KicksRecording

/// A run: live HUD from the treadmill, strap and footpod; incline per Preferences; speed nudges
/// for fartlek; and, if one is picked, a workout that sets speed and incline per block.
/// Records 1 Hz points with a lap per block, saved to disk as it goes (Strava comes next).
@MainActor @Observable
final class RunSession {
    private(set) var state = SessionState()
    /// Auto-pauses while the belt is stopped (like the web app), unless the user paused.
    private(set) var userPaused = false
    private(set) var player: WorkoutPlayer?
    private(set) var workoutDone = false
    private var lastMachineDistance: Double?
    private var lastTick: Date?
    /// A speed to send once the belt is running (a block started while it was stopped).
    private var pendingSpeed: Double?
    /// Simulated treadmill (Preferences ▸ Testing, or `-kr-sim`) when no machine is connected.
    private(set) var simulated = false
    private var simTarget = 10.0
    private var simSpeed = 0.0
    private let beeper = Beeper()
    /// Something worth sending to the TV straight away (block change, countdown).
    private(set) var urgent = false

    // Recording: 1 Hz points while running, on the run's own clock (wall time, or sped up with
    // -kr-sim-x so a fast test still looks like a real run). Saved every 15 s and on finish.
    private(set) var recording: Recording
    private let store = RunStore.standard
    private var clock = 0.0
    private var lastPointClock = -1.0
    private var pointsSinceSave = 0
    /// The Finish sheet is open: time and distance stop, nothing is recorded.
    private(set) var frozen = false
    private(set) var saved = false

    /// Testing only: `-kr-sim-x 20` runs a simulated belt 20× faster (to check block changes).
    private static let simTimeScale: Double = {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-kr-sim-x"), i + 1 < a.count else { return 1 }
        return Double(a[i + 1]) ?? 1
    }()

    init(workout: Workout?, simulate: Bool) {
        simulated = simulate
        recording = Recording(name: workout?.name ?? "Treadmill run",
                              firstLap: workout?.blocks.first?.shortTitle ?? "Run")
        if let workout {
            player = WorkoutPlayer(workout)
            state.workoutName = workout.name
            state.blocks = workout.blocks.map(StripBlock.init)
        }
    }

    /// End tapped: hold the run while the Finish sheet decides.
    func freeze() { frozen = true; persist() }
    func unfreeze() { frozen = false }

    /// Save on the Finish sheet: stop the belt, mark the run finished, write it to disk.
    func finish(hub: BluetoothHub) {
        stopMachine(hub: hub)
        recording.finished = true
        persist()
        saved = true
    }

    func discard(hub: BluetoothHub) {
        stopMachine(hub: hub)
        store.delete(id: recording.id)
    }

    private func stopMachine(hub: BluetoothHub) {
        guard !ended else { return }
        ended = true
        stopSimulation()
        hub.machine?.stop()
    }

    private func persist() {
        pointsSinceSave = 0
        guard !recording.points.isEmpty else { return }
        do { try store.save(recording) } catch { print("Run save failed: \(error)") }
    }

    func togglePause() { userPaused.toggle() }

    /// This run's incline target. Fixed mode starts it at the Preferences value; in Off mode it
    /// stays nil (incline untouched) until the runner taps an incline button, which takes over
    /// incline for this run only. Never changes the saved preference. Workouts set it per block,
    /// except in Off mode.
    var inclineTarget: Double?
    /// Set once End is confirmed: no more speed/incline writes.
    var ended = false
    private var started = false

    /// Called a few times a second.
    func tick(hub: BluetoothHub, inclineMode: InclineMode, inclineFixed: Double) {
        let now = Date()
        var dt = lastTick.map { now.timeIntervalSince($0) } ?? 0
        lastTick = now
        urgent = false
        let live = hub.live
        let sim = simulated && hub.machine == nil
        if sim { dt *= Self.simTimeScale }

        if sim {
            simSpeed += (simTarget - simSpeed) * min(1, dt * 1.5)
            state.speedKmh = (simSpeed * 10).rounded() / 10
        } else {
            state.speedKmh = live.speedKmh ?? 0
        }
        state.inclinePercent = sim ? (inclineTarget ?? 0) : (live.inclinePercent ?? 0)
        state.heartRate = live.heartRate
        state.cadence = live.footpodCadence
        state.powerWatts = live.power
        state.activity = live.machineKind == .bike ? .ride : .run

        let beltMoving = sim ? simSpeed > FTMS.movingThresholdKmh : live.isBeltMoving
        let moving = (live.machineKind == nil && !sim) ? true : (beltMoving || (live.power ?? 0) > 0)
        let wasPaused = state.isPaused
        state.isPaused = userPaused || frozen || !moving

        if !started {
            started = true
            if let b = player?.current { apply(b, hub: hub, inclineMode: inclineMode, beltMoving: beltMoving) }
        }

        // Belt stopped mid-workout: set the block's speed again when it restarts.
        if !wasPaused, !beltMoving, let b = player?.current, !userPaused { pendingSpeed = b.targetKmh }

        if !state.isPaused {
            state.elapsed += dt
            // Integrate belt speed (what the web app did; the FR30z's own distance field didn't
            // advance in the first hardware test). The machine count is only logged for now.
            let metres = state.speedKmh / 3.6 * dt
            state.distance += metres
            if var p = player {
                let events = p.advance(seconds: dt, metres: metres, speedKmh: state.speedKmh)
                player = p
                handle(events, hub: hub, inclineMode: inclineMode, beltMoving: beltMoving)
            }
        }
        clock += dt
        if !state.isPaused, !ended, clock - lastPointClock >= 1 {
            lastPointClock = clock
            recording.record(time: recording.start.addingTimeInterval(clock), distance: state.distance,
                             speedKmh: state.speedKmh, heartRate: state.heartRate, cadence: state.cadence,
                             power: state.activity == .ride ? state.powerWatts : nil,
                             inclinePercent: state.inclinePercent)
            recording.movingSeconds = state.elapsed
            recording.activity = state.activity
            pointsSinceSave += 1
            if pointsSinceSave >= 15 { persist() }
        }
        if let d = live.machineDistance, d != lastMachineDistance {
            if lastMachineDistance == nil || Int(d) / 100 != Int(lastMachineDistance!) / 100 {
                hub.record("machine distance field: \(Int(d)) m (app: \(Int(state.distance)) m)")
            }
            lastMachineDistance = d
        }

        // Treadmill control: incline per Preferences (Off never sends anything), speed resends.
        if let m = hub.machine, live.machineKind == .treadmill, !ended {
            if inclineMode == .fixed, inclineTarget == nil { inclineTarget = inclineFixed }
            if let v = pendingSpeed, beltMoving, !m.isBusy {
                m.setSpeed(v)
                pendingSpeed = nil
            }
            m.requestIncline(inclineTarget)
            m.tick()
        } else if sim, let v = pendingSpeed {
            simTarget = v; pendingSpeed = nil
        }
        fillWorkoutState()
    }

    /// Speed nudge (phone buttons or the TV remote).
    func nudge(_ delta: Double, hub: BluetoothHub) {
        if simulated && hub.machine == nil {
            simTarget = max(0, ((simTarget + delta) * 2).rounded() / 2)
        } else if let m = hub.machine, hub.live.machineKind == .treadmill {
            m.setSpeed(((state.speedKmh + delta) * 2).rounded() / 2)
        }
    }

    func skip(hub: BluetoothHub, inclineMode: InclineMode) {
        guard var p = player else { return }
        let events = p.skip()
        player = p
        handle(events, hub: hub, inclineMode: inclineMode, beltMoving: state.speedKmh > FTMS.movingThresholdKmh)
        fillWorkoutState()
    }

    func stopSimulation() { simTarget = 0 }

    private func handle(_ events: [WorkoutPlayer.Event], hub: BluetoothHub, inclineMode: InclineMode, beltMoving: Bool) {
        for e in events {
            urgent = true
            switch e {
            case .countdown: beeper.countdown()
            case .started(let i):
                beeper.blockChange()
                if let b = player?.blocks[i] {
                    if i > 0 { recording.startLap(b.shortTitle) }
                    apply(b, hub: hub, inclineMode: inclineMode, beltMoving: beltMoving)
                }
                hub.record("Workout: \(player?.blocks[i].title ?? "")")
            case .finished:
                beeper.finished()
                workoutDone = true
                recording.startLap("Freestyle")
                hub.record("Workout complete")
            }
        }
    }

    /// Block start: its speed (now, or once the belt runs) and, unless incline is Off, its incline.
    private func apply(_ b: Block, hub: BluetoothHub, inclineMode: InclineMode, beltMoving: Bool) {
        if inclineMode != .off { inclineTarget = b.inclinePercent }
        if let m = hub.machine, hub.live.machineKind == .treadmill, !ended {
            if beltMoving { m.setSpeed(b.targetKmh) } else {
                pendingSpeed = b.targetKmh
                hub.record("Start the belt and the workout will set the speed")
            }
        } else if simulated, hub.machine == nil {
            simTarget = b.targetKmh
        }
    }

    private func fillWorkoutState() {
        guard let p = player else { return }
        if let b = p.current {
            let paused = userPaused ? " · paused" : state.isPaused ? " · waiting for belt" : ""
            state.blockTitle = b.title + paused
            state.blockIndex = p.index
            state.blockProgress = p.progress
            state.blockLeft = p.remainingText
            if case .seconds(let s) = p.remaining { state.blockRemaining = s } else { state.blockRemaining = nil }
            state.blockTarget = b.targetText
            state.nextBlock = p.next.map { "Next: \($0.shortTitle) · \($0.lengthText) · \($0.targetText)" } ?? "Last block"
            state.countdown = state.isPaused ? nil : p.countdown
        } else {
            state.blockTitle = "Workout complete"
            state.blockIndex = p.blocks.count
            state.blockProgress = 1
            state.blockLeft = "Done"
            state.blockTarget = "Freestyle from here"
            state.nextBlock = nil
            state.blockRemaining = nil
            state.countdown = nil
        }
    }
}

struct RunView: View {
    @Environment(BluetoothHub.self) private var hub
    @Environment(LinkHost.self) private var link
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Prefs.inclineMode) private var inclineMode = InclineMode.off.rawValue
    @AppStorage(Prefs.inclineFixed) private var inclineFixed = 1.0
    @AppStorage(Prefs.hudSize) private var hudSize = HUDSize.large.rawValue
    @State private var session: RunSession
    @State private var showFinish = false
    /// Testing: `-kr-finish-after N` opens the Finish sheet after N seconds of run time.
    @State private var finishAfter: Double? = {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-kr-finish-after"), i + 1 < a.count else { return nil }
        return Double(a[i + 1])
    }()
    @State private var showTV = false
    @State private var sendAcc = 0.0
    private let timer = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    init(workout: Workout?, simulate: Bool) {
        _session = State(initialValue: RunSession(workout: workout, simulate: simulate))
    }

    private var scale: CGFloat { (HUDSize(rawValue: hudSize) ?? .large).scale }
    private var mode: InclineMode { InclineMode(rawValue: inclineMode) ?? .off }

    var body: some View {
        let s = session.state
        VStack(spacing: 20 * scale) {
            HStack {
                Text(statusText).font(.caption.weight(.semibold))
                    .foregroundStyle(s.isPaused ? .orange : .green)
                if link.tvStatus != nil {
                    Button("TV", systemImage: "appletv") { showTV = true }
                        .labelStyle(.iconOnly).buttonStyle(.bordered)
                }
                Spacer()
                Text(Format.duration(s.elapsed)).font(.system(size: 28 * scale, weight: .bold, design: .rounded))
            }
            if session.player != nil { blockCard(s) }
            Spacer(minLength: 0)
            metric(Format.pace(s.paceSecondsPerKm), "min/km", size: session.player == nil ? 96 : 80)
            HStack(spacing: 32) {
                metric(Format.distanceKm(s.distance), "km", size: 52)
                metric(s.heartRate.map(String.init) ?? "–", "bpm", size: 52)
            }
            HStack(spacing: 32) {
                metric(String(format: "%.1f", s.speedKmh), "km/h", size: 28)
                metric(String(format: "%.1f", s.inclinePercent), "% incline", size: 28)
                metric(s.cadence.map(String.init) ?? "–", "spm", size: 28)
            }
            Spacer(minLength: 0)
            if let strip = s.blocks {
                WorkoutChart(strip: strip, current: s.blockIndex, progress: s.blockProgress)
                    .frame(height: 36)
            }
            controls(s)
        }
        .padding()
        .monospacedDigit()
        .overlay { countdownOverlay(s) }
        .onReceive(timer) { _ in
            session.tick(hub: hub, inclineMode: mode, inclineFixed: inclineFixed)
            sendAcc += 0.25
            if let n = finishAfter, session.state.elapsed >= n {
                finishAfter = nil
                end()
            }
            if !session.ended, sendAcc >= 1 || session.urgent {
                sendAcc = 0
                link.send(.state(session.state))
            }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            link.send(.state(session.state))
            link.onCommand = handle
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            link.onCommand = nil
            link.send(.idle)
        }
        .sheet(isPresented: $showTV) {
            NavigationStack { TVControllerView() }.presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showFinish) {
            FinishView(session: session) {
                showFinish = false
                link.send(.idle)
                dismiss()
            }
            .interactiveDismissDisabled()
        }
    }

    private func end() {
        session.freeze()
        showFinish = true
    }

    private var statusText: String {
        let s = session.state
        let base = s.isPaused ? (session.userPaused ? "PAUSED" : "WAITING FOR BELT") : "RUNNING"
        return session.simulated && hub.machine == nil ? base + " · SIMULATED" : base
    }

    /// Current block: what it is, what's left (time or metres), its target and what's next.
    private func blockCard(_ s: SessionState) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(s.blockTitle ?? "").font(.headline)
                Spacer()
                Text(s.workoutName ?? "").font(.subheadline).foregroundStyle(.secondary)
            }
            Text(s.blockLeft ?? "").font(.system(size: 56 * scale, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5).lineLimit(1)
            Text(s.blockTarget ?? "").font(.title3.weight(.semibold))
            if let n = s.nextBlock { Text(n).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private func countdownOverlay(_ s: SessionState) -> some View {
        if let n = s.countdown {
            VStack(spacing: 4) {
                Text("\(n)").font(.system(size: 160, weight: .heavy, design: .rounded))
                if let next = session.player?.next {
                    Text("\(next.shortTitle) · \(next.targetText)").font(.title3.weight(.semibold))
                }
            }
            .padding(30)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28))
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder private func controls(_ s: SessionState) -> some View {
        let sim = session.simulated && hub.machine == nil
        let treadmill = hub.live.machineKind == .treadmill && (hub.machine?.hasControl ?? false)
        if sim || treadmill {
            HStack(spacing: 16) {
                nudge("−0.5 km/h") { session.nudge(-0.5, hub: hub) }
                nudge("+0.5 km/h") { session.nudge(0.5, hub: hub) }
            }
            .disabled(!sim && !hub.live.isBeltMoving)
        }
        if treadmill, let m = hub.machine {
            // One press = one treadmill step (the FR30z reports 1 % steps).
            let step = max(m.inclineRange?.step ?? 1, 0.5)
            let label = step.rounded() == step ? String(Int(step)) : String(format: "%.1f", step)
            HStack(spacing: 16) {
                nudge("−\(label) %") { stepIncline(-step, m) }
                nudge("+\(label) %") { stepIncline(step, m) }
            }
        }
        HStack(spacing: 16) {
            Button(session.userPaused ? "Resume" : "Pause") { session.togglePause() }
                .buttonStyle(.bordered).controlSize(.large)
            if let p = session.player, !p.isFinished {
                Button("Skip") { session.skip(hub: hub, inclineMode: mode) }
                    .buttonStyle(.bordered).controlSize(.large)
            }
            Button("End", role: .destructive) { end() }
                .buttonStyle(.borderedProminent).controlSize(.large)
        }
    }

    private func metric(_ value: String, _ unit: String, size: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text(value).font(.system(size: size * scale, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5).lineLimit(1)
            Text(unit).font(.headline).foregroundStyle(.secondary)
        }
    }

    /// Siri Remote presses on a TV. End is deliberately not accepted from the TV.
    private func handle(_ command: LinkMessage.Command) {
        switch command {
        case .pause: if !session.userPaused { session.togglePause() }
        case .resume: if session.userPaused { session.togglePause() }
        case .speedUp: session.nudge(0.5, hub: hub)
        case .speedDown: session.nudge(-0.5, hub: hub)
        case .skipBlock: session.skip(hub: hub, inclineMode: mode)
        default: break
        }
    }

    private func stepIncline(_ delta: Double, _ m: MachineConnection) {
        let r = m.inclineRange
        // Off mode: start from wherever the treadmill is now.
        let next = (session.inclineTarget ?? hub.live.inclinePercent ?? 0) + delta
        session.inclineTarget = min(max(next, r?.min ?? 0), r?.max ?? 15)
    }

    private func nudge(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(.bordered).controlSize(.large)
    }
}
