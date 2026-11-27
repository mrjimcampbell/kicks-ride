import Foundation
import KicksCore

/// Strava upload goes through the existing Cloudflare Worker relay, which holds the client
/// secret. The app never sees or stores the secret.
public enum StravaRelay {
    public static let baseURL = URL(string: "https://kicks-ride-strava.jim-campbell.workers.dev")!
}

/// One second of a run (the web app's `recordPoint`).
public struct TrackPoint: Codable, Sendable, Equatable {
    public var time: Date
    /// Metres since the run started.
    public var distance: Double
    /// Metres per second.
    public var speed: Double
    public var heartRate: Int?
    /// Steps per minute (TCX stores half of this as RunCadence).
    public var cadence: Int?
    public var power: Int?
    /// Flat track → 60 m, rising with incline (alt += metres × incline / 100).
    public var altitude: Double
}

/// A recorded run: 1 Hz points and a lap per workout block. Saved as JSON while running so a crash
/// or an accidental close doesn't lose it; written out as TCX for Strava.
public struct Recording: Codable, Sendable, Identifiable, Equatable {
    public static let creator = "Splits"
    public static let baseAltitude = 60.0

    public var id: String
    public var name: String
    public var activity: SessionState.Activity
    public var start: Date
    public var points: [TrackPoint] = []
    /// Index into `points` where each lap begins (first is always 0).
    public var lapStarts: [Int] = [0]
    public var lapTitles: [String]
    /// Time actually running (pauses excluded), from the run's own clock.
    public var movingSeconds: Double = 0
    /// False until the runner saves it on the Finish sheet (a crash leaves it unfinished).
    public var finished = false

    public init(name: String, activity: SessionState.Activity = .run, start: Date = Date(),
                firstLap: String = "Run", id: String = UUID().uuidString) {
        self.id = id; self.name = name; self.activity = activity; self.start = start
        self.lapTitles = [firstLap]
    }

    /// Add a point. Call once a second while running; skip while paused.
    public mutating func record(time: Date, distance: Double, speedKmh: Double, heartRate: Int?,
                                cadence: Int?, power: Int? = nil, inclinePercent: Double) {
        let prev = points.last
        let climb = max(0, distance - (prev?.distance ?? 0)) * inclinePercent / 100
        points.append(TrackPoint(time: time, distance: distance, speed: speedKmh / 3.6,
                                 heartRate: heartRate.flatMap { $0 > 0 ? $0 : nil },
                                 cadence: cadence.flatMap { $0 > 0 ? $0 : nil },
                                 power: power, altitude: (prev?.altitude ?? Self.baseAltitude) + climb))
    }

    /// A new lap starts with the next point (a workout block started). Two in a row with no
    /// points between (a quick double skip) just rename the empty lap.
    public mutating func startLap(_ title: String) {
        if lapStarts.last == points.count {
            lapTitles[lapTitles.count - 1] = title
        } else {
            lapStarts.append(points.count)
            lapTitles.append(title)
        }
    }

    // MARK: Summary

    public var distance: Double { points.last?.distance ?? 0 }

    public var averageHeartRate: Int? { Self.average(points.compactMap(\.heartRate)) }

    /// Seconds per km over moving time.
    public var averagePace: Double? {
        distance > 10 && movingSeconds > 0 ? movingSeconds / (distance / 1000) : nil
    }

    public struct Lap: Sendable, Equatable {
        public var title: String
        public var range: Range<Int>
        public var seconds: Double
        public var metres: Double
        public var averageHeartRate: Int?
        public var maxHeartRate: Int?
        public var pace: Double? { metres >= 10 ? seconds / (metres / 1000) : nil }
    }

    /// Laps with at least one point. Lap time runs from its first point to the next lap's first
    /// point (the last lap to its last point + 1 s), so laps add up to the run.
    public var laps: [Lap] {
        var out: [Lap] = []
        for (k, s) in lapStarts.enumerated() {
            let e = k + 1 < lapStarts.count ? lapStarts[k + 1] : points.count
            guard s < e, e <= points.count else { continue }
            let first = points[s], last = points[e - 1]
            let end = e < points.count ? points[e].time : last.time.addingTimeInterval(1)
            let before = s > 0 ? points[s - 1].distance : 0
            let hrs = points[s..<e].compactMap(\.heartRate)
            out.append(Lap(title: k < lapTitles.count ? lapTitles[k] : "Lap \(k + 1)", range: s..<e,
                           seconds: max(1, end.timeIntervalSince(first.time)),
                           metres: last.distance - before,
                           averageHeartRate: Self.average(hrs), maxHeartRate: hrs.max()))
        }
        return out
    }

    private static func average(_ v: [Int]) -> Int? {
        v.isEmpty ? nil : Int((Double(v.reduce(0, +)) / Double(v.count)).rounded())
    }

    // MARK: TCX

    /// "run-2026-11-27-18-05.tcx"
    public var fileName: String {
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: start)
        let stamp = String(format: "%04d-%02d-%02d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0,
                           c.hour ?? 0, c.minute ?? 0)
        return "\(activity == .run ? "run" : "ride")-\(stamp).tcx"
    }

    /// Garmin TCX, the same shape as the web app's (which Strava accepted): a lap per block,
    /// speed and run cadence in the TPX extension. Nil with fewer than 2 points.
    public func tcx() -> String? {
        guard points.count >= 2 else { return nil }
        let run = activity == .run
        var x = """
        <?xml version="1.0" encoding="UTF-8"?>
        <TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2" xmlns:ns3="http://www.garmin.com/xmlschemas/ActivityExtension/v2">
        <Activities><Activity Sport="\(run ? "Running" : "Biking")"><Id>\(Self.iso(points[0].time))</Id>

        """
        for lap in laps {
            x += "<Lap StartTime=\"\(Self.iso(points[lap.range.lowerBound].time))\">"
            x += "<TotalTimeSeconds>\(Int(lap.seconds.rounded()))</TotalTimeSeconds>"
            x += "<DistanceMeters>\(Self.f1(lap.metres))</DistanceMeters><Calories>0</Calories>"
            if let h = lap.averageHeartRate { x += "<AverageHeartRateBpm><Value>\(h)</Value></AverageHeartRateBpm>" }
            if let h = lap.maxHeartRate { x += "<MaximumHeartRateBpm><Value>\(h)</Value></MaximumHeartRateBpm>" }
            x += "<Intensity>Active</Intensity><TriggerMethod>Manual</TriggerMethod><Track>\n"
            for q in points[lap.range] {
                x += "<Trackpoint><Time>\(Self.iso(q.time))</Time><AltitudeMeters>\(Self.f1(q.altitude))</AltitudeMeters>"
                x += "<DistanceMeters>\(Self.f1(q.distance))</DistanceMeters>"
                if let h = q.heartRate { x += "<HeartRateBpm><Value>\(h)</Value></HeartRateBpm>" }
                if !run, let c = q.cadence { x += "<Cadence>\(min(254, c))</Cadence>" }
                x += "<Extensions><ns3:TPX><ns3:Speed>\(String(format: "%.2f", q.speed))</ns3:Speed>"
                if run, let c = q.cadence { x += "<ns3:RunCadence>\(Int((Double(c) / 2).rounded()))</ns3:RunCadence>" }
                if !run, let w = q.power { x += "<ns3:Watts>\(w)</ns3:Watts>" }
                x += "</ns3:TPX></Extensions></Trackpoint>\n"
            }
            x += "</Track></Lap>\n"
        }
        x += "<Creator xsi:type=\"Device_t\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\"><Name>\(Self.creator)</Name></Creator></Activity></Activities></TrainingCenterDatabase>\n"
        return x
    }

    private static func iso(_ d: Date) -> String { d.formatted(.iso8601) }
    private static func f1(_ v: Double) -> String { String(format: "%.1f", v) }
}

/// Recordings on disk, one JSON file each, newest first. Keeps the latest `keep` runs.
public struct RunStore: Sendable {
    public let directory: URL
    public var keep = 50

    public init(directory: URL) { self.directory = directory }

    /// Application Support/Runs
    public static var standard: RunStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return RunStore(directory: base.appendingPathComponent("Runs", isDirectory: true))
    }

    private func url(_ id: String) -> URL { directory.appendingPathComponent("\(id).json") }

    public func save(_ r: Recording) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(r).write(to: url(r.id), options: .atomic)
    }

    public func delete(id: String) { try? FileManager.default.removeItem(at: url(id)) }

    /// Every readable run, newest first; trims beyond `keep`.
    public func all() -> [Recording] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        let runs = files.filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(Recording.self, from: Data(contentsOf: $0)) }
            .sorted { $0.start > $1.start }
        for old in runs.dropFirst(keep) { delete(id: old.id) }
        return Array(runs.prefix(keep))
    }

    /// Write the TCX to a temporary file for the share sheet.
    public func exportTCX(_ r: Recording) throws -> URL? {
        guard let x = r.tcx() else { return nil }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(r.fileName)
        try Data(x.utf8).write(to: u, options: .atomic)
        return u
    }
}
