import Foundation
import Testing
@testable import StudyLog

struct SessionTests {
    let created = Date(timeIntervalSince1970: 1_796_119_924.12) // 2026-12-01T10:12:04.120Z
    let tmp = FileManager.default.temporaryDirectory.appending(path: "sessions-\(UUID().uuidString)")

    func session() throws -> SessionRecord {
        SessionRecord(participant: "P03", sequence: .s3, site: "oslo-dev", packSHA256: "abc", appBuild: "0.1.0 (1)",
                      iosVersion: "iOS 27.2", device: "iPhone17,1", settings: try JSONAny.from(["snap_m": 20]), created: created)
    }

    @Test func folderNameMatchesTheSpec() {
        #expect(SessionRecord.folderName(participant: "P03", sequence: .s3, date: created) == "P03-S3-20261201-1012")
    }

    @Test func legsFollowTheRunSheet() throws {
        let s = try session()
        #expect(s.legs.map(\.file) == ["practice-wayfarer.jsonl", "practice-gmaps.jsonl", "B1-out.jsonl", "B1-back.jsonl",
                                       "B2-out.jsonl", "B2-back.jsonl"])
        #expect(s.nextLeg?.name == "practice-wayfarer")
        #expect(!s.isComplete)
    }

    @Test func savesAndLoadsAndFindsTheInterruptedSession() throws {
        defer { try? FileManager.default.removeItem(at: tmp) }
        let store = SessionStore(root: tmp)
        var s = try session()
        s.update("practice-wayfarer") { $0.start = created; $0.end = created.addingTimeInterval(300); $0.endReason = "arrived" }
        s.activeLeg = "practice-gmaps"
        try store.save(s)
        // Dates are stored to the millisecond, like the logs.
        let loaded = try store.load(s.id)
        #expect(loaded.id == s.id && loaded.legs.map(\.name) == s.legs.map(\.name) && loaded.activeLeg == "practice-gmaps")
        #expect(abs(loaded.legs[0].start!.timeIntervalSince(created)) < 0.001)
        #expect(loaded.legs[0].endReason == "arrived" && loaded.settings == s.settings)
        #expect(store.interrupted()?.id == s.id)
        #expect(store.all().count == 1)
        #expect(store.logURL(session: s, leg: "B1-out")?.lastPathComponent == "B1-out.jsonl")

        // session.json is readable JSON with the spec's fields.
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: store.folder(for: s.id).appending(path: "session.json"))) as! [String: Any]
        for key in ["participant", "sequence", "site", "packSHA256", "appBuild", "iosVersion", "device", "settings", "legs"] {
            #expect(json[key] != nil, "\(key)")
        }
        let leg = (json["legs"] as! [[String: Any]])[0]
        #expect(leg["start"] as? String == "2026-12-01T10:12:04.120Z")
        #expect(leg["fallbackCount"] as? Int == 0)
    }

    @Test func testRunsStayOutOfSessions() {
        let store = SessionStore(root: tmp)
        let url = store.testRunURL(routeLeg: "A-out", date: created)
        #expect(url.lastPathComponent == "20261201-101204-A-out.jsonl")
        #expect(url.path.contains("/TestRuns/"))
        #expect(!url.path.contains("/Sessions/"))
    }

    @Test func resumedClockContinuesFromTheLegStart() {
        let clock = LegClock(resuming: created, now: created.addingTimeInterval(90))
        let ms = clock.stamp().ms
        #expect(ms >= 90_000 && ms < 91_000)
    }
}

struct LegRecorderTests {
    let tmp = FileManager.default.temporaryDirectory.appending(path: "recorder-\(UUID().uuidString).jsonl")

    /// A fake clock that the test moves by hand.
    final class FakeTime {
        var ms: Int64 = 0
        let start = Date(timeIntervalSince1970: 1_796_119_924)
        func stamp(_: LegClock) -> (t: Date, ms: Int64) { (start.addingTimeInterval(Double(ms) / 1000), ms) }
    }

    func fix(_ ms: Int64, acc: Double = 5) -> Fix {
        Fix(t: Date(timeIntervalSince1970: 1_796_119_924 + Double(ms) / 1000), ms: ms, lat: 59.9, lon: 10.7, acc: acc, spd: 1.3, crs: 90)
    }

    func lines() throws -> [[String: Any]] {
        try String(contentsOf: tmp, encoding: .utf8).split(separator: "\n").map {
            try JSONSerialization.jsonObject(with: Data($0.utf8)) as! [String: Any]
        }
    }

    @Test func recordsFixesGPSLossAndTheEnd() throws {
        defer { try? FileManager.default.removeItem(at: tmp) }
        let time = FakeTime()
        let recorder = try LegRecorder(leg: "B1-out", url: tmp, gpsLoss_s: 15, accuracyMax_m: 25,
                                       enrich: { _ in .init(line: "main", along_m: 3, off_m: 1.2) }, now: time.stamp)
        recorder.log(.legStart(participant: "P03", sequence: "S3", app: "wayfarer", route: "B", dir: "out", sim: false))
        time.ms = 880
        recorder.record(fix(880))
        // An inaccurate fix doesn't count; 15 s after the last good one, GPS is lost.
        recorder.record(fix(5_000, acc: 60))
        time.ms = 15_879
        recorder.tick()
        time.ms = 15_880
        recorder.tick()
        recorder.tick()
        recorder.record(fix(20_000))
        recorder.log(.woz(action: "advance", dp: "DP1"))
        recorder.end(reason: "arrived", assisted: true)
        recorder.log(.lock) // after the end: ignored

        let events = try lines().map { $0["ev"] as! String }
        #expect(events == ["leg_start", "loc", "loc", "gps_lost", "loc", "gps_back", "woz", "leg_end"])
        let loc = try lines()[1]
        #expect(loc["line"] as? String == "main")
        #expect(loc["ms"] as? Int == 880)
        #expect(try lines()[3]["ms"] as? Int == 15_880)
        #expect(recorder.wozCount == 1)
        #expect(recorder.isClosed)
    }

    @Test func aControlLegLogsPlainFixes() throws {
        defer { try? FileManager.default.removeItem(at: tmp) }
        let time = FakeTime()
        let recorder = try LegRecorder(leg: "B2-out", url: tmp, gpsLoss_s: 15, accuracyMax_m: 25, now: time.stamp)
        recorder.record(fix(1000))
        recorder.close()
        let loc = try lines()[0]
        #expect(loc["line"] == nil && loc["along_m"] == nil)
    }

    @Test func resumingAppendsToTheSameFile() throws {
        defer { try? FileManager.default.removeItem(at: tmp) }
        let time = FakeTime()
        let first = try LegRecorder(leg: "B1-out", url: tmp, gpsLoss_s: 15, accuracyMax_m: 25, now: time.stamp)
        first.log(.syncFlash)
        first.close()
        time.ms = 60_000
        let second = try LegRecorder(leg: "B1-out", url: tmp, gpsLoss_s: 15, accuracyMax_m: 25, now: time.stamp)
        second.log(.appRestart)
        second.close()
        #expect(try lines().map { $0["ev"] as! String } == ["sync_flash", "app_restart"])
    }
}
