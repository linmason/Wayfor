import Foundation
import GeoKit
import NavEngine
import Replay
import SitePack
import StudyLog
import Testing
import TestSupport

/// The engine's rules on the synthetic grid pack, where every distance is known.
struct EngineRuleTests {
    let pack = Grid.pack
    var settings: SiteSettings { pack.settings }
    var legA: RouteLeg { pack.legs["A-out"]! }
    var speed: Double { settings.walkingSpeed_mps }

    func fix(_ ms: Int64, _ p: LatLon, acc: Double = 5, spd: Double = 1.35) -> Fix {
        Fix(t: Date(timeIntervalSince1970: Double(ms) / 1000), ms: ms, lat: p.lat, lon: p.lon, acc: acc, spd: spd, crs: 0)
    }

    @Test func startsWaitingThenFollowsTheRoute() {
        var engine = NavEngine(leg: legA, settings: settings)
        #expect(engine.state.phase == .waitingForFix)
        #expect(engine.state.minutes == Int((legA.main.length / speed / 60).rounded(.up)))
        #expect(engine.state.nextDecisionPoint?.name == "DP1")
        #expect(engine.state.alternativeMinutes["alt-park"] != nil)
        _ = engine.handle(fix(1000, Fixtures.p(0, 10)))
        #expect(engine.state.phase == .onRoute)
        #expect(abs(engine.state.along_m - 10) < 0.5)
        // The arrow aims exitLookahead_m past the next decision point.
        let target = legA.main.point(at: 100 + settings.exitLookahead_m)
        #expect(Geo.distance(engine.state.arrowTarget!, target) < 0.5)
        #expect(engine.state.locNav == LegEvent.LocNav(line: "main", along_m: engine.state.along_m, off_m: engine.state.off_m!))
    }

    @Test func inaccurateFixesAreIgnored() {
        var engine = NavEngine(leg: legA, settings: settings)
        _ = engine.handle(fix(1000, Fixtures.p(0, 10)))
        let before = engine.state.along_m
        // Far away and inaccurate: no movement, no off-route, no events.
        for s in 2 ... 12 {
            #expect(engine.handle(fix(Int64(s) * 1000, Fixtures.p(200, 10), acc: settings.accuracyMax_m + 15)).isEmpty)
        }
        #expect(engine.state.along_m == before)
        #expect(engine.state.phase == .onRoute)
    }

    @Test func jitterNeverUnpassesATurn() {
        // Stand 30 s just past DP1 with 8 m of noise, then walk on.
        let script = ReplayScript(path: legA.main, speed_mps: speed, noiseSD_m: 8, seed: 11,
                                  faults: [.stop(atAlong: 100 + settings.turn_m + 2, seconds: 30)])
        var drive = Drive(leg: legA, settings: settings)
        drive.run(Replay.run(script))
        #expect(drive.passes == ["DP1", "DP2", "DP3"])
        // A pass is never taken back: each state's passed list only grows.
        var last: [String] = []
        for (_, state) in drive.states {
            #expect(state.passed.starts(with: last))
            last = state.passed
        }
        // Zone edges pair up as enter then exit for each point, and the last exit comes right
        // before its pass. (At 8 m of noise a zone may close and reopen once; passes never repeat.)
        for name in ["DP1", "DP2", "DP3"] {
            let edges = drive.events.compactMap { if case let .zone(dp, edge) = $0.event, dp == name { edge } else { nil } }
            #expect(!edges.isEmpty && edges.count.isMultiple(of: 2), "\(name): \(edges)")
            #expect(edges.enumerated().allSatisfy { $0.element == ($0.offset.isMultiple(of: 2) ? "enter" : "exit") }, "\(name): \(edges)")
            let i = drive.events.lastIndex { $0.event == .zone(dp: name, edge: "exit") }!
            #expect(drive.events[i + 1].event == .dpPass(dp: name, line: "main", via: "gps"))
        }
    }

    @Test func alongNeverDropsMoreThanTheBacktrackLimitPerFix() {
        var engine = NavEngine(leg: legA, settings: settings)
        // 60 m in after 45 s of walking.
        _ = engine.handle(fix(45_000, Fixtures.p(0, 60)))
        #expect(abs(engine.state.along_m - 60) < 0.5)
        // A fix 20 m back along the route moves along back by backtrackMax_m only.
        _ = engine.handle(fix(46_000, Fixtures.p(0, 40)))
        #expect(abs(engine.state.along_m - (60 - settings.backtrackMax_m)) < 0.5)
    }

    @Test func aFixFarAheadIsNotTakenAtOnce() {
        var engine = NavEngine(leg: legA, settings: settings)
        _ = engine.handle(fix(1000, Fixtures.p(0, 5)))
        // 140 m along after 2 s: beyond snapAhead_m plus the walking distance, so not snapped there.
        _ = engine.handle(fix(3000, Fixtures.p(40, 100)))
        #expect(engine.state.along_m < 5 + settings.snapAhead_m + 2 * speed + 0.5)
        #expect(engine.state.passed.isEmpty)
    }

    @Test func gpsLossAfterTheLossTimeThenBack() {
        let script = ReplayScript(path: legA.main, speed_mps: speed, faults: [.gpsDrop(atAlong: 60, seconds: 20)])
        var drive = Drive(leg: legA, settings: settings)
        drive.run(Replay.run(script))
        let dropStart = Int64(60 / speed * 1000)
        let lost = drive.states.first { $0.state.gpsLost }
        #expect(lost != nil)
        if let lost {
            let gap = lost.ms - (dropStart - 1000)
            #expect(Double(gap) >= settings.gpsLoss_s * 1000 && Double(gap) <= settings.gpsLoss_s * 1000 + 1000)
        }
        #expect(drive.states.last?.state.gpsLost == false)
        #expect(drive.count { if case .offRoute = $0 { true } else { false } } == 0)
        #expect(drive.passes == ["DP1", "DP2", "DP3"])
    }

    @Test func turnCuesComeOnceBeforeTurningPointsOnly() throws {
        var drive = Drive(leg: legA, settings: settings)
        drive.run(Replay.run(ReplayScript(path: legA.main, speed_mps: speed)))
        let cues = drive.events.compactMap { e -> (Int64, String)? in
            if case let .cue(dp?, "turn") = e.event { (e.ms, dp) } else { nil }
        }
        #expect(cues.map(\.1) == ["DP1", "DP2"], "DP3 is straight on: no cue")
        for (ms, name) in cues {
            let dp = try #require(legA.decisionPoints.first { $0.name == name })
            let along = Double(ms) / 1000 * speed
            let passMs = try #require(drive.firstMs { $0 == .dpPass(dp: name, line: "main", via: "gps") })
            #expect(ms < passMs)
            // Default schedule: 5 s or 8 m before the point, whichever comes first, at 1 Hz.
            let trigger = max(settings.turn_s * speed, settings.turn_m)
            #expect(dp.along - along <= trigger + 0.01)
            #expect(dp.along - along > trigger - speed - 0.01)
        }
        #expect(drive.count { $0 == .cue(dp: nil, kind: "arrive") } == 1)
    }

    @Test func practiceLoopDoesNotArriveAtTheStart() throws {
        let leg = try #require(pack.legs["practice"])
        var drive = Drive(leg: leg, settings: settings)
        drive.run(Replay.run(ReplayScript(path: leg.main, speed_mps: speed)))
        #expect(drive.passes == ["DP1", "DP2", "DP3"])
        let arrive = try #require(drive.firstMs { $0 == .arrive })
        #expect(Double(arrive) / 1000 * speed > leg.main.length - settings.arrival_m - speed)
    }

    @Test func returnLegPassesInReturnOrder() throws {
        let leg = try #require(pack.legs["A-back"])
        var drive = Drive(leg: leg, settings: settings)
        drive.run(Replay.run(ReplayScript(path: leg.main, speed_mps: speed)))
        #expect(drive.passes == ["DP1", "DP2", "DP3"])
        #expect(drive.engine.state.phase == .arrived)
    }

    // MARK: Wizard of Oz

    @Test func wozAdvanceLogsFirstThenPasses() {
        var engine = NavEngine(leg: legA, settings: settings)
        _ = engine.handle(fix(1000, Fixtures.p(0, 10)))
        let events = engine.apply(.advance)
        #expect(events == [.woz(action: "advance", dp: "DP1"), .dpPass(dp: "DP1", line: "main", via: "woz")])
        #expect(engine.state.nextDecisionPoint?.name == "DP2")
        // GPS later reaching DP1 doesn't pass it again.
        let more = engine.handle(fix(60_000, Fixtures.p(20, 100)))
        #expect(engine.state.along_m > 115)
        #expect(!more.contains { if case .dpPass = $0 { true } else { false } })
    }

    @Test func wozHoldFreezesTheStateUntilRelease() {
        var engine = NavEngine(leg: legA, settings: settings)
        _ = engine.handle(fix(1000, Fixtures.p(0, 10)))
        #expect(engine.apply(.hold) == [.woz(action: "hold", dp: "DP1")])
        #expect(engine.handle(fix(2000, Fixtures.p(20, 100))).isEmpty)
        #expect(engine.state.held)
        #expect(abs(engine.state.along_m - 10) < 0.5)
        #expect(engine.apply(.release) == [.woz(action: "release", dp: "DP1")])
        // A minute later the walker has reached 120 m.
        let events = engine.handle(fix(61_000, Fixtures.p(20, 100)))
        #expect(events.contains(.dpPass(dp: "DP1", line: "main", via: "gps")))
    }

    @Test func wozSetLineFireCueAndFlag() {
        var engine = NavEngine(leg: legA, settings: settings)
        _ = engine.handle(fix(1000, Fixtures.p(0, 10)))
        #expect(engine.apply(.setLine("alt-park")) == [.woz(action: "set_line:alt-park", dp: "DP1")])
        #expect(engine.state.activePath == "alt-park")
        // The alternative leaves at DP1, so DP1 is still next on its path.
        #expect(engine.state.nextDecisionPoint?.name == "DP1")
        // Walking into the alternative's own section logs the line change.
        let into = engine.handle(fix(60_000, Fixtures.p(-40, 100)))
        #expect(into.contains(.routeSwitch(from: "main", to: "alt-park", via: "branch")))
        #expect(engine.apply(.fireCue) == [.woz(action: "fire_cue", dp: "alt-park-DP1"), .cue(dp: "alt-park-DP1", kind: "woz")])
        #expect(engine.apply(.flagAssisted) == [.woz(action: "flag_assisted", dp: "alt-park-DP1")])
        #expect(engine.apply(.setLine("main")) == [.woz(action: "set_line:main", dp: "alt-park-DP1"),
                                                   .routeSwitch(from: "alt-park", to: "main", via: "woz")])
    }

    @Test func navEventsMapToLogEvents() {
        #expect(NavEvent.cue(dp: "DP2", kind: "turn").legEvent(cuePath: "haptic") == .cue(dp: "DP2", kind: "turn", path: "haptic"))
        #expect(NavEvent.offRoute(off_m: 12.34).legEvent(cuePath: "haptic").fields.map(\.0) == ["off_m"])
    }
}

/// JSONL lines from a whole simulated leg parse, keep their field order and have monotonic `ms`.
struct LegLogTests {
    @Test func aSimulatedLegWritesAValidLog() throws {
        let leg = try #require(Oslo.pack.legs["B-out"])
        let alt = try #require(leg.alternatives.first)
        let settings = Oslo.pack.settings
        var engine = NavEngine(leg: leg, settings: settings)
        let url = FileManager.default.temporaryDirectory.appending(path: "leg-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try JSONLWriter(url: url)
        let start = Date(timeIntervalSince1970: 1_796_119_924.12)
        func write(_ event: LegEvent, _ ms: Int64) {
            writer.append(event.line(t: start.addingTimeInterval(Double(ms) / 1000), ms: ms, leg: "B1-out"))
        }
        write(.legStart(participant: "P00", sequence: "S3", app: "wayfarer", route: "B", dir: "out", sim: true), 0)
        write(.syncFlash, 60)
        let script = ReplayScript(path: alt.path, speed_mps: settings.walkingSpeed_mps, noiseSD_m: 5, seed: 4,
                                  faults: [.gpsDrop(atAlong: 200, seconds: 18)])
        for step in Replay.run(script) {
            switch step {
            case .fix(var fix):
                // The first fix comes 880 ms after leg start, as in the spec's example.
                fix.ms += 880
                let events = engine.handle(fix)
                write(.loc(fix, nav: engine.state.locNav), fix.ms)
                for e in events { write(e.legEvent(cuePath: "haptic"), fix.ms) }
            case .noFix(let ms):
                _ = engine.tick(at: ms + 880)
            }
        }
        write(.legEnd(reason: "arrived", assisted: false), 999_999)
        writer.close()

        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(lines.count > 500)
        var lastMs: Int64 = -1
        let head = try NSRegularExpression(pattern: #"^\{"t":"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z","ms":(\d+),"ev":"[a-z_]+","leg":"B1-out"[,}]"#)
        for line in lines {
            let object = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
            #expect(object != nil, "\(line)")
            let match = head.firstMatch(in: line, range: NSRange(line.startIndex..., in: line))
            #expect(match != nil, "head fields out of order: \(line)")
            let ms = Int64(object?["ms"] as? Int ?? -1)
            #expect(ms >= lastMs)
            lastMs = ms
        }
        let kinds = Set(lines.compactMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any])?["ev"] as? String })
        #expect(kinds.isSuperset(of: ["leg_start", "sync_flash", "loc", "zone", "dp_pass", "cue", "route_switch", "arrive", "leg_end"]))
    }
}

struct EngineRestoreTests {
    @Test func restoreBringsBackPassesWithoutEvents() throws {
        let pack = Grid.pack
        let leg = try #require(pack.legs["A-out"])
        var engine = NavEngine(leg: leg, settings: pack.settings)
        engine.restore(activePath: "alt-park", passed: ["DP1", "nope"])
        #expect(engine.state.activePath == "alt-park")
        #expect(engine.state.passed == ["DP1"])
        #expect(engine.state.nextDecisionPoint?.name == "alt-park-DP1")
        #expect(abs(engine.state.along_m - 100) < 0.5)
        // Walking on along the alternative passes its own point, not DP1 again.
        var drive = Drive(leg: leg, settings: pack.settings)
        drive.engine = engine
        let alt = try #require(leg.alternative("alt-park"))
        let rest = Polyline(alt.path.slice(from: 100, to: alt.path.length))
        drive.run(Replay.run(ReplayScript(path: rest, speed_mps: pack.settings.walkingSpeed_mps)))
        #expect(drive.passes == ["alt-park-DP1", "DP3"])
    }
}
