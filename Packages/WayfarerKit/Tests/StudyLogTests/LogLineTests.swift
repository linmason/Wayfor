import Foundation
import Testing
@testable import StudyLog

struct LogLineTests {
    /// 2026-12-01T10:12:04.120Z, the first line of the spec §7 example.
    let start = Date(timeIntervalSince1970: 1_796_119_924.120)

    @Test func reproducesTheSpecExampleLegStart() {
        let line = LogLine(t: start, ms: 0, ev: "leg_start", leg: "B1-out").appending([
            ("participant", "P03"), ("sequence", "S3"), ("app", "wayfarer"),
            ("route", "B"), ("dir", "out"), ("sim", false),
        ])
        #expect(line.encoded == #"{"t":"2026-12-01T10:12:04.120Z","ms":0,"ev":"leg_start","leg":"B1-out","participant":"P03","sequence":"S3","app":"wayfarer","route":"B","dir":"out","sim":false}"#)
    }

    @Test func reproducesTheSpecExampleLoc() {
        let line = LogLine(t: start.addingTimeInterval(0.880), ms: 880, ev: "loc", leg: "B1-out").appending([
            ("lat", 0.00012), ("lon", 0.00031), ("acc", .double(6)), ("spd", 1.3), ("crs", .double(82)),
            ("line", "main"), ("along_m", .double(3)), ("off_m", 1.2),
        ])
        #expect(line.encoded == #"{"t":"2026-12-01T10:12:05.000Z","ms":880,"ev":"loc","leg":"B1-out","lat":0.00012,"lon":0.00031,"acc":6,"spd":1.3,"crs":82,"line":"main","along_m":3,"off_m":1.2}"#)
    }

    @Test func timestampsRoundToTheNearestMillisecond() {
        #expect(LogLine.timestamp(start) == "2026-12-01T10:12:04.120Z")
        #expect(LogLine.timestamp(Date(timeIntervalSince1970: 1_796_119_924.0004)) == "2026-12-01T10:12:04.000Z")
        #expect(LogLine.timestamp(Date(timeIntervalSince1970: 1_796_119_924.0006)) == "2026-12-01T10:12:04.001Z")
        #expect(LogLine.timestamp(Date(timeIntervalSince1970: 1_796_119_924.9996)) == "2026-12-01T10:12:05.000Z")
        #expect(LogLine.timestamp(Date(timeIntervalSince1970: 1_796_119_924.05)) == "2026-12-01T10:12:04.050Z")
    }

    @Test func repeatedKeysGetASuffixInsteadOfClashing() {
        let line = LogLine(t: start, ms: 5, ev: "map_load").appending([("ms", 349), ("ms", 12), ("ev", "x")])
        #expect(line.fields.map(\.0) == ["t", "ms", "ev", "ms_2", "ms_3", "ev_2"])
        #expect(line.encoded.hasPrefix(#"{"t":"2026-12-01T10:12:04.120Z","ms":5,"ev":"map_load","ms_2":349"#))
    }

    @Test func headFieldsComeFirstInOrder() {
        let line = LogLine(t: start, ms: 5, ev: "zone", leg: "B1-out").appending("dp", "DP1").appending("edge", "enter")
        #expect(line.fields.map(\.0) == ["t", "ms", "ev", "leg", "dp", "edge"])
    }

    @Test func linesWithoutALegStartWithTMsEv() {
        let line = LogLine(t: start, ms: 1, ev: "result").appending("check", "5-flyover")
        #expect(line.fields.map(\.0) == ["t", "ms", "ev", "check"])
    }

    @Test func escapesStrings() {
        let v = JSONValue.string("a\"b\\c\nd\u{01}é")
        #expect(v.encoded == #""a\"b\\c\nd\u0001é""#)
        let parsed = try? JSONSerialization.jsonObject(with: Data("[\(v.encoded)]".utf8)) as? [String]
        #expect(parsed == ["a\"b\\c\nd\u{01}é"])
    }

    @Test func numbers() {
        #expect(JSONValue.double(6).encoded == "6")
        #expect(JSONValue.double(-2).encoded == "-2")
        #expect(JSONValue.double(1.35).encoded == "1.35")
        #expect(JSONValue.double(.nan).encoded == "null")
        #expect(JSONValue.double(.infinity).encoded == "null")
        #expect(JSONValue.rounded(59.912345678, places: 6).encoded == "59.912346")
        #expect(JSONValue.int(-7).encoded == "-7")
    }

    @Test func nestedValues() {
        let v = JSONValue.object([("a", .array([1, 2.5, "x", .null])), ("b", .object([("c", true)]))])
        #expect(v.encoded == #"{"a":[1,2.5,"x",null],"b":{"c":true}}"#)
    }
}

struct LegClockTests {
    @Test func millisecondsAreMonotonic() async throws {
        let clock = LegClock()
        let a = clock.stamp().ms
        try await Task.sleep(for: .milliseconds(20))
        let b = clock.stamp().ms
        #expect(a >= 0)
        #expect(b >= a + 15)
    }

    @Test func durationConversion() {
        #expect(LegClock.milliseconds(.seconds(2)) == 2000)
        #expect(LegClock.milliseconds(.milliseconds(1500)) == 1500)
        #expect(LegClock.milliseconds(.microseconds(999)) == 0)
    }
}

struct JSONLWriterTests {
    @Test func appendsParseableLinesInOrder() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "wf-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "nested/test.jsonl")
        let writer = try JSONLWriter(url: url)
        let clock = LegClock()
        for i in 0..<50 {
            let (t, ms) = clock.stamp()
            writer.append(LogLine(t: t, ms: ms, ev: "loc", leg: "A-out").appending("i", .int(Int64(i))))
        }
        writer.flush()
        #expect(writer.stats.lines == 50)
        #expect(writer.stats.failures == 0)

        let text = try String(contentsOf: url, encoding: .utf8)
        let lines = text.split(separator: "\n")
        #expect(lines.count == 50)
        var lastMs = -1
        for (i, line) in lines.enumerated() {
            let obj = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
            #expect(obj["i"] as? Int == i)
            let ms = try #require(obj["ms"] as? Int)
            #expect(ms >= lastMs)
            lastMs = ms
            #expect(line.hasPrefix(#"{"t":""#))
        }
    }

    @Test func reopeningAppendsToTheSameFile() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "wf-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        let clock = LegClock()
        do {
            let w = try JSONLWriter(url: url)
            w.append(LogLine(t: Date(), ms: clock.stamp().ms, ev: "leg_start", leg: "A-out"))
            w.close()
        }
        let w2 = try JSONLWriter(url: url)
        w2.append(LogLine(t: Date(), ms: clock.stamp().ms, ev: "app_restart", leg: "A-out"))
        w2.flush()
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 2)
        #expect(lines[1].contains(#""ev":"app_restart""#))
    }
}
