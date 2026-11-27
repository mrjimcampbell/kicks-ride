import Foundation
import Testing
@testable import KicksCore
@testable import KicksRecording

@Suite struct RecordingTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)   // 2027-01-15T08:00:00Z

    /// 10 s warm-up at 3.6 km/h (1 m/s), then a rep at 7.2 km/h (2 m/s) for 5 s, 2 % incline.
    func sample() -> Recording {
        var r = Recording(name: "Test", start: t0, firstLap: "Warm-up")
        var d = 0.0
        for i in 0..<10 {
            d += 1
            r.record(time: t0.addingTimeInterval(Double(i)), distance: d, speedKmh: 3.6,
                     heartRate: 120 + i, cadence: 150, inclinePercent: 0)
        }
        r.startLap("Rep 1")
        for i in 10..<15 {
            d += 2
            r.record(time: t0.addingTimeInterval(Double(i)), distance: d, speedKmh: 7.2,
                     heartRate: 150, cadence: 171, inclinePercent: 2)
        }
        r.movingSeconds = 15
        return r
    }

    @Test func lapsAddUpToTheRun() {
        let r = sample()
        let laps = r.laps
        #expect(laps.map(\.title) == ["Warm-up", "Rep 1"])
        #expect(laps[0].metres == 10)
        #expect(laps[1].metres == 10)
        #expect(laps[0].seconds == 10)
        #expect(laps[1].seconds == 5)
        #expect(laps.reduce(0) { $0 + $1.metres } == r.distance)
        #expect(laps[0].averageHeartRate == 125)   // 120…129 → 124.5 rounds to 125
        #expect(laps[1].maxHeartRate == 150)
        #expect(laps[1].pace == 500)                // 5 s per 10 m = 500 s/km
    }

    @Test func altitudeClimbsWithIncline() {
        let r = sample()
        #expect(r.points[9].altitude == 60)
        #expect(abs(r.points.last!.altitude - 60.2) < 1e-9)   // 10 m at 2 %
    }

    @Test func emptyLapIsRenamedNotDoubled() {
        var r = sample()
        r.startLap("Recovery 1")
        r.startLap("Rep 2")   // skipped straight past the recovery
        #expect(r.lapStarts == [0, 10, 15])
        #expect(r.lapTitles == ["Warm-up", "Rep 1", "Rep 2"])
        #expect(r.laps.count == 2)   // the empty lap has no points yet
    }

    @Test func summary() {
        let r = sample()
        #expect(r.distance == 20)
        #expect(r.averagePace == 750)   // 15 s over 20 m
        #expect(Recording(name: "x").averagePace == nil)
    }

    @Test func zeroHeartRateAndCadenceAreDropped() {
        var r = Recording(name: "x", start: t0)
        r.record(time: t0, distance: 0, speedKmh: 0, heartRate: 0, cadence: 0, inclinePercent: 0)
        #expect(r.points[0].heartRate == nil)
        #expect(r.points[0].cadence == nil)
    }

    @Test func tcxHasTheWebAppsShape() throws {
        let x = try #require(sample().tcx())
        #expect(x.hasPrefix("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<TrainingCenterDatabase"))
        #expect(x.contains("<Activity Sport=\"Running\"><Id>2027-01-15T08:00:00Z</Id>"))
        #expect(x.components(separatedBy: "<Lap StartTime=").count == 3)
        #expect(x.contains("<Lap StartTime=\"2027-01-15T08:00:10Z\"><TotalTimeSeconds>5</TotalTimeSeconds><DistanceMeters>10.0</DistanceMeters>"))
        #expect(x.components(separatedBy: "<Trackpoint>").count == 16)
        #expect(x.contains("<ns3:Speed>2.00</ns3:Speed><ns3:RunCadence>86</ns3:RunCadence>"))   // 171 spm / 2
        #expect(x.contains("<HeartRateBpm><Value>150</Value></HeartRateBpm>"))
        #expect(x.contains("<AltitudeMeters>60.2</AltitudeMeters>"))
        #expect(x.contains("<Name>Splits</Name>"))
        #expect(!x.contains("<Cadence>"))   // runs put cadence in the extension only
        // Well-formed XML.
        let doc = try XMLDocument(xmlString: x)
        #expect(try doc.nodes(forXPath: "//*[local-name()='Trackpoint']").count == 15)
        #expect(Recording(name: "x").tcx() == nil)
    }

    @Test func storeRoundTripsNewestFirstAndTrims() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        var store = RunStore(directory: dir)
        store.keep = 2
        for k in 0..<3 {
            var r = sample()
            r.id = "run\(k)"
            r.start = t0.addingTimeInterval(Double(k) * 3600)
            try store.save(r)
        }
        let all = store.all()
        #expect(all.map(\.id) == ["run2", "run1"])
        #expect(all[0].laps == sample().laps)
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("run0.json").path))
        store.delete(id: "run2")
        #expect(store.all().map(\.id) == ["run1"])
        let url = try #require(try store.exportTCX(all[1]))
        #expect(url.lastPathComponent.hasPrefix("run-") && url.pathExtension == "tcx")
    }
}
