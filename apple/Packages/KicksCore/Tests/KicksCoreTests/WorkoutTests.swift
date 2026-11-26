import Foundation
import Testing
@testable import KicksCore
@testable import KicksLink

@Suite struct WorkoutTests {
    @Test func eightByFourHundredHasTheWebAppsShape() {
        let b = Workout.presets[0].blocks
        // warm-up, 8 reps, 7 recoveries, cool-down
        #expect(b.count == 17)
        #expect(b.first?.kind == .warmup)
        #expect(b[1].title == "Rep 1 of 8")
        #expect(b[1].length == .distance(metres: 400))
        #expect(abs(b[1].targetKmh - 3600.0 / 255) < 0.001)
        #expect(b[2].title == "Recovery 1 of 7")
        #expect(b[2].length == .time(seconds: 60))
        #expect(b.last?.kind == .cooldown)
        #expect(b[1].targetText == "4:15/km · 1 %")
        #expect(b[2].targetText == "5.0 km/h walk · 1 %")
        #expect(b[1].shortTitle == "Rep 1")
    }

    @Test func paceParsing() {
        #expect(Format.parsePace("4:15") == 255)
        #expect(Format.parsePace(" 6.30 ") == 390)
        #expect(Format.parsePace("4:5") == nil)
        #expect(Format.parsePace("abc") == nil)
        #expect(Format.parsePace("0:00") == nil)
    }

    @Test func playerWalksBlocksCountsDownAndFinishes() {
        let w = Workout(name: "t", plan: .intervals(IntervalPlan(warmupMinutes: 0, reps: 2, repMetres: 100,
                                                                 recoverySeconds: 10, cooldownMinutes: 0)))
        var p = WorkoutPlayer(w)
        #expect(p.current?.title == "Rep 1 of 2")
        // 4 m/s: 100 m rep in 25 s. Countdown 3, 2, 1 in the last 3 s.
        var events: [WorkoutPlayer.Event] = []
        for _ in 0..<100 { events += p.advance(seconds: 0.25, metres: 1, speedKmh: 14.4) }
        #expect(events == [.countdown(3), .countdown(2), .countdown(1), .started(1)])
        #expect(p.current?.kind == .recovery)
        #expect(p.remainingText == "0:10")
        events = []
        for _ in 0..<40 { events += p.advance(seconds: 0.25, metres: 0.3, speedKmh: 5) }
        #expect(events == [.countdown(3), .countdown(2), .countdown(1), .started(2)])
        // Last block: no countdown, then finished.
        #expect(p.next == nil)
        events = []
        for _ in 0..<100 { events += p.advance(seconds: 0.25, metres: 1, speedKmh: 14.4) }
        #expect(events == [.finished])
        #expect(p.isFinished && p.current == nil)
    }

    @Test func skipMovesOnAndResetsTheBlock() {
        var p = WorkoutPlayer(Workout.presets[0])
        _ = p.advance(seconds: 30, metres: 80, speedKmh: 9)
        #expect(p.progress > 0)
        #expect(p.skip() == [.started(1)])
        #expect(p.progress == 0)
        #expect(p.remainingText == "400 m")
    }

    @Test func workoutsRoundTripAsJSON() throws {
        let all = Workout.presets + [Workout(name: "Custom", plan: .blocks([
            Block(kind: .work, title: "Hill", length: .time(seconds: 120), target: .speed(kmh: 10), inclinePercent: 6)
        ]))]
        let data = try JSONEncoder().encode(all)
        #expect(try JSONDecoder().decode([Workout].self, from: data) == all)
    }

    /// The TV reads the strip from the state message with JsonUtility: flat keys, arrays inline.
    @Test func stateCarriesTheStrip() throws {
        var s = SessionState()
        s.workoutName = "8 × 400 m"
        s.blocks = Workout.presets[0].blocks.map(StripBlock.init)
        s.blockIndex = 1; s.blockLeft = "240 m"; s.countdown = 3
        let json = String(decoding: try LinkMessage.state(s).encoded(), as: UTF8.self)
        #expect(json.contains("\"blocks\":[{"))
        #expect(json.contains("\"blockLeft\":\"240 m\""))
        #expect(try LinkMessage.decode(Data(json.utf8)) == .state(s))
    }
}
