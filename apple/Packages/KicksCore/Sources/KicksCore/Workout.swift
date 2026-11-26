import Foundation

/// A treadmill workout, ported from the web prototype (index.html). Reps end on distance,
/// recoveries on time; targets are pace (converted to belt speed) or a walking speed; each block
/// has its own incline. Built from a quick-builder plan, or a list of blocks (for workouts
/// written elsewhere, e.g. by Claude).
public struct Workout: Codable, Sendable, Identifiable, Equatable, Hashable {
    public var id: String
    public var name: String
    public var plan: Plan

    public init(id: String = "u-" + UUID().uuidString, name: String, plan: Plan) {
        self.id = id; self.name = name; self.plan = plan
    }

    public enum Plan: Codable, Sendable, Equatable, Hashable {
        case intervals(IntervalPlan)
        case steady(SteadyPlan)
        case blocks([Block])
    }

    /// Built-in presets carry ids starting "p-" and can't be deleted.
    public var isPreset: Bool { id.hasPrefix("p-") }

    public var blocks: [Block] {
        switch plan {
        case .intervals(let p): p.blocks
        case .steady(let p): p.blocks
        case .blocks(let b): b
        }
    }

    public var estimatedSeconds: TimeInterval { blocks.reduce(0) { $0 + $1.estimatedSeconds } }

    /// One line for the library, e.g. "8 × 400 m at 4:15/km · 60 s at 5.0 km/h · about 35 min".
    public var summary: String {
        let mins = Int((estimatedSeconds / 60).rounded())
        switch plan {
        case .intervals(let p):
            let rec = p.recoverySeconds > 0 ? " · \(Int(p.recoverySeconds)) s at \(Format.speed(p.recoveryKmh)) km/h" : ""
            return "\(p.reps) × \(Int(p.repMetres)) m at \(Format.pace(p.repPace))/km\(rec) · about \(mins) min"
        case .steady(let p):
            return "\(Int(p.minutes)) min at \(Format.pace(p.pace))/km · about \(mins) min"
        case .blocks(let b):
            return "\(b.count) blocks · about \(mins) min"
        }
    }

    public static let presets: [Workout] = [
        Workout(id: "p-run-400", name: "8 × 400 m", plan: .intervals(IntervalPlan())),
        Workout(id: "p-run-800", name: "6 × 800 m", plan: .intervals(IntervalPlan(
            reps: 6, repMetres: 800, repPace: 270, recoverySeconds: 90))),
        Workout(id: "p-run-1k", name: "5 × 1 km", plan: .intervals(IntervalPlan(
            reps: 5, repMetres: 1000, repPace: 280, recoverySeconds: 90))),
        Workout(id: "p-run-easy", name: "Easy 30 min (pace-capped)", plan: .steady(SteadyPlan())),
    ]
}

/// One block of a workout.
public struct Block: Codable, Sendable, Equatable, Hashable {
    public enum Kind: String, Codable, Sendable { case warmup, work, recovery, cooldown }
    public enum Length: Codable, Sendable, Equatable, Hashable {
        case distance(metres: Double)
        case time(seconds: TimeInterval)
    }
    public enum Target: Codable, Sendable, Equatable, Hashable {
        case pace(secondsPerKm: Double)
        case speed(kmh: Double)
    }

    public var kind: Kind
    public var title: String
    public var length: Length
    public var target: Target
    public var inclinePercent: Double

    public init(kind: Kind, title: String, length: Length, target: Target, inclinePercent: Double = 1) {
        self.kind = kind; self.title = title; self.length = length; self.target = target
        self.inclinePercent = inclinePercent
    }

    public var targetKmh: Double {
        switch target {
        case .pace(let s): s > 0 ? 3600 / s : 0
        case .speed(let v): v
        }
    }

    /// Time blocks: their length. Distance blocks: at the target speed.
    public var estimatedSeconds: TimeInterval {
        switch length {
        case .time(let s): s
        case .distance(let m): m / max(0.5, targetKmh / 3.6)
        }
    }

    /// "4:15/km · 1 %" for runs, "5.0 km/h walk · 1 %" for recoveries.
    public var targetText: String {
        let inc = "\(Format.incline(inclinePercent)) %"
        switch target {
        case .pace(let s): return "\(Format.pace(s))/km · \(inc)"
        case .speed(let v): return "\(Format.speed(v)) km/h\(kind == .recovery ? " walk" : "") · \(inc)"
        }
    }

    /// "1:00" or "400 m".
    public var lengthText: String {
        switch length {
        case .time(let s): Format.duration(s)
        case .distance(let m): "\(Int(m)) m"
        }
    }

    /// The title without "of N": "Rep 3 of 8" → "Rep 3".
    public var shortTitle: String {
        title.replacingOccurrences(of: #" of \d+$"#, with: "", options: .regularExpression)
    }
}

/// The quick builder's interval form (≈4 taps for 8 × 400). Paces in seconds per km.
public struct IntervalPlan: Codable, Sendable, Equatable, Hashable {
    public var warmupMinutes: Double = 10
    public var warmupPace: Double = 390
    public var reps: Int = 8
    public var repMetres: Double = 400
    public var repPace: Double = 255
    public var recoverySeconds: Double = 60
    public var recoveryKmh: Double = 5
    public var repIncline: Double = 1
    public var recoveryIncline: Double = 1
    public var cooldownMinutes: Double = 5
    public var cooldownPace: Double = 390

    public init(warmupMinutes: Double = 10, warmupPace: Double = 390, reps: Int = 8, repMetres: Double = 400,
                repPace: Double = 255, recoverySeconds: Double = 60, recoveryKmh: Double = 5,
                repIncline: Double = 1, recoveryIncline: Double = 1, cooldownMinutes: Double = 5,
                cooldownPace: Double = 390) {
        self.warmupMinutes = warmupMinutes; self.warmupPace = warmupPace; self.reps = reps
        self.repMetres = repMetres; self.repPace = repPace; self.recoverySeconds = recoverySeconds
        self.recoveryKmh = recoveryKmh; self.repIncline = repIncline; self.recoveryIncline = recoveryIncline
        self.cooldownMinutes = cooldownMinutes; self.cooldownPace = cooldownPace
    }

    public var blocks: [Block] {
        var b: [Block] = []
        if warmupMinutes > 0 {
            b.append(Block(kind: .warmup, title: "Warm-up", length: .time(seconds: warmupMinutes * 60),
                           target: .pace(secondsPerKm: warmupPace), inclinePercent: recoveryIncline))
        }
        let n = max(1, reps)
        for i in 1...n {
            b.append(Block(kind: .work, title: "Rep \(i) of \(n)", length: .distance(metres: repMetres),
                           target: .pace(secondsPerKm: repPace), inclinePercent: repIncline))
            if i < n, recoverySeconds > 0 {
                b.append(Block(kind: .recovery, title: "Recovery \(i) of \(n - 1)",
                               length: .time(seconds: recoverySeconds), target: .speed(kmh: recoveryKmh),
                               inclinePercent: recoveryIncline))
            }
        }
        if cooldownMinutes > 0 {
            b.append(Block(kind: .cooldown, title: "Cool-down", length: .time(seconds: cooldownMinutes * 60),
                           target: .pace(secondsPerKm: cooldownPace), inclinePercent: recoveryIncline))
        }
        return b
    }
}

/// Steady / easy run: the app holds the belt at this pace.
public struct SteadyPlan: Codable, Sendable, Equatable, Hashable {
    public var minutes: Double = 30
    public var pace: Double = 390
    public var incline: Double = 1
    public init(minutes: Double = 30, pace: Double = 390, incline: Double = 1) {
        self.minutes = minutes; self.pace = pace; self.incline = incline
    }
    public var blocks: [Block] {
        [Block(kind: .work, title: "Steady", length: .time(seconds: minutes * 60),
               target: .pace(secondsPerKm: pace), inclinePercent: incline)]
    }
}

/// Plays a workout: tracks the current block from elapsed time and belt distance, and reports
/// block changes and the 3-2-1 countdown before each change. Pure logic; the app turns the
/// events into speed/incline commands and beeps. Call `advance` only while the run isn't paused.
public struct WorkoutPlayer: Sendable {
    public let workout: Workout
    public let blocks: [Block]
    public private(set) var index = 0
    public private(set) var blockElapsed: TimeInterval = 0
    public private(set) var blockMetres: Double = 0
    public private(set) var isFinished = false
    private var lastCount: Int?
    private var speedKmh: Double = 0

    public enum Event: Equatable, Sendable {
        case started(Int)       // block index now playing
        case countdown(Int)     // 3, 2, 1 before the next block
        case finished
    }

    public init(_ workout: Workout) {
        self.workout = workout
        self.blocks = workout.blocks
        self.isFinished = blocks.isEmpty
    }

    public var current: Block? { isFinished ? nil : blocks[index] }
    public var next: Block? { !isFinished && index + 1 < blocks.count ? blocks[index + 1] : nil }

    public enum Remaining: Equatable, Sendable {
        case seconds(TimeInterval)
        case metres(Double)
    }

    public var remaining: Remaining? {
        guard let b = current else { return nil }
        switch b.length {
        case .time(let s): return .seconds(max(0, s - blockElapsed))
        case .distance(let m): return .metres(max(0, m - blockMetres))
        }
    }

    /// "1:23" or "240 m".
    public var remainingText: String {
        switch remaining {
        case .seconds(let s): Format.countdown(s)
        case .metres(let m): "\(Int(m.rounded(.up))) m"
        case nil: ""
        }
    }

    /// Seconds until the block changes (distance blocks: at the current belt speed).
    public var secondsToChange: TimeInterval? {
        switch remaining {
        case .seconds(let s): s
        case .metres(let m): speedKmh > 0.3 ? m / (speedKmh / 3.6) : nil
        case nil: nil
        }
    }

    /// 0…1 through the current block.
    public var progress: Double {
        guard let b = current else { return 1 }
        switch b.length {
        case .time(let s): return s > 0 ? min(1, blockElapsed / s) : 1
        case .distance(let m): return m > 0 ? min(1, blockMetres / m) : 1
        }
    }

    /// The countdown number to show (3, 2, 1) or nil.
    public var countdown: Int? {
        guard next != nil, let s = secondsToChange, s > 0, s <= 3.05 else { return nil }
        return Int(s.rounded(.up))
    }

    /// Advance by a time step and the metres the belt moved in it.
    public mutating func advance(seconds dt: TimeInterval, metres: Double, speedKmh: Double) -> [Event] {
        guard let b = current else { return [] }
        self.speedKmh = speedKmh
        blockElapsed += dt
        blockMetres += metres
        let done: Bool
        switch b.length {
        case .time(let s): done = blockElapsed >= s
        case .distance(let m): done = blockMetres >= m
        }
        if done { return enter(index + 1) }
        if let n = countdown, n != lastCount {
            lastCount = n
            return [.countdown(n)]
        }
        return []
    }

    public mutating func skip() -> [Event] {
        isFinished ? [] : enter(index + 1)
    }

    private mutating func enter(_ i: Int) -> [Event] {
        blockElapsed = 0; blockMetres = 0; lastCount = nil
        if i >= blocks.count {
            isFinished = true
            return [.finished]
        }
        index = i
        return [.started(i)]
    }
}

extension Format {
    /// Seconds per km from text like "4:15" or "4.15"; nil if it doesn't look like a pace.
    public static func parsePace(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(whereSeparator: { $0 == ":" || $0 == "." })
        guard parts.count == 2, let m = Int(parts[0]), let s = Int(parts[1]), parts[1].count == 2, s < 60, m < 60,
              m * 60 + s > 0 else { return nil }
        return Double(m * 60 + s)
    }

    public static func speed(_ kmh: Double) -> String { String(format: "%.1f", kmh) }

    /// Whole numbers without ".0": "1", "1.5".
    public static func incline(_ p: Double) -> String {
        p.rounded() == p ? String(Int(p)) : String(format: "%.1f", p)
    }

    /// Like `duration` but rounds up, so a countdown shows 0:01 until it's done.
    public static func countdown(_ t: TimeInterval) -> String { duration(max(0, t.rounded(.up))) }
}
