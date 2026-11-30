import Foundation
import Testing
@testable import StudyLog

struct RunSheetTests {
    @Test func sequenceTableMatchesTheStudyPlan() {
        #expect(StudySequence.s1.blocks == [Block(app: .wayfarer, route: "A"), Block(app: .gmaps, route: "B")])
        #expect(StudySequence.s2.blocks == [Block(app: .gmaps, route: "A"), Block(app: .wayfarer, route: "B")])
        #expect(StudySequence.s3.blocks == [Block(app: .wayfarer, route: "B"), Block(app: .gmaps, route: "A")])
        #expect(StudySequence.s4.blocks == [Block(app: .gmaps, route: "B"), Block(app: .wayfarer, route: "A")])
    }

    @Test func participantsAreAssignedThreePerSequence() {
        #expect(["P01", "P05", "P09"].map(StudySequence.forParticipant) == [.s1, .s1, .s1])
        #expect(["P02", "P06", "P10"].map(StudySequence.forParticipant) == [.s2, .s2, .s2])
        #expect(["P03", "P07", "P11"].map(StudySequence.forParticipant) == [.s3, .s3, .s3])
        #expect(["P04", "P08", "P12"].map(StudySequence.forParticipant) == [.s4, .s4, .s4])
        #expect(StudySequence.forParticipant("P13") == nil)
        #expect(StudySequence.forParticipant("X01") == nil)
    }

    @Test func runSheetOrder() {
        let legs = RunSheet.legs(for: .s3)
        #expect(legs.map(\.name) == ["practice-wayfarer", "practice-gmaps", "B1-out", "B1-back", "B2-out", "B2-back"])
        #expect(legs.map(\.app) == [.wayfarer, .gmaps, .wayfarer, .wayfarer, .gmaps, .gmaps])
        #expect(legs.map(\.routeLeg) == ["practice", "practice", "B-out", "B-back", "A-out", "A-back"])
        #expect(legs[2].dir == "out" && legs[3].dir == "back" && legs[0].dir == "loop")
    }

    @Test func practiceFollowsBlockOrder() {
        #expect(RunSheet.legs(for: .s2).prefix(2).map(\.name) == ["practice-gmaps", "practice-wayfarer"])
    }

    @Test func everySequenceWalksBothRoutesWithBothApps() {
        for sequence in StudySequence.allCases {
            let outbound = RunSheet.legs(for: sequence).filter { $0.dir == "out" }
            #expect(Set(outbound.map(\.route)) == ["A", "B"])
            #expect(Set(outbound.map(\.app)) == [.wayfarer, .gmaps])
        }
    }
}

struct LegEventTests {
    let t = Date(timeIntervalSince1970: 1_796_119_924.120)

    func keys(_ event: LegEvent) -> [String] {
        event.line(t: t, ms: 1, leg: "B1-out").fields.map(\.0)
    }

    @Test func fieldsFollowTheHeadInTheSpecOrder() {
        let fix = Fix(t: t, ms: 880, lat: 59.9, lon: 10.7, acc: 6, spd: 1.3, crs: 82)
        #expect(keys(.loc(fix, nav: .init(line: "main", along_m: 3, off_m: 1.2)))
            == ["t", "ms", "ev", "leg", "lat", "lon", "acc", "spd", "crs", "line", "along_m", "off_m"])
        #expect(keys(.loc(fix, nav: nil)) == ["t", "ms", "ev", "leg", "lat", "lon", "acc", "spd", "crs"])
        #expect(keys(.cue(dp: "DP2", kind: "turn", path: "haptic")) == ["t", "ms", "ev", "leg", "dp", "kind", "path"])
        #expect(keys(.routeSwitch(from: "main", to: "alt-park", via: "switch")) == ["t", "ms", "ev", "leg", "from", "to", "via"])
        #expect(keys(.legEnd(reason: "done", assisted: true)) == ["t", "ms", "ev", "leg", "reason", "assisted"])
        #expect(keys(.gpsLost) == ["t", "ms", "ev", "leg"])
    }

    @Test func specExampleZoneLine() {
        let line = LegEvent.zone(dp: "DP1", edge: "enter").line(t: Date(timeIntervalSince1970: 1_796_120_021.300), ms: 97180, leg: "B1-out")
        #expect(line.encoded == #"{"t":"2026-12-01T10:13:41.300Z","ms":97180,"ev":"zone","leg":"B1-out","dp":"DP1","edge":"enter"}"#)
    }

    @Test func unknownSpeedAndCourseAreNull() {
        let fix = Fix(t: t, ms: 0, lat: 1, lon: 2, acc: 5)
        #expect(LegEvent.loc(fix, nav: nil).line(t: t, ms: 0, leg: "x").encoded.hasSuffix(#""acc":5,"spd":null,"crs":null}"#))
    }

    @Test func everyEventHasItsSpecName() {
        let names = [
            LegEvent.legStart(participant: "P01", sequence: "S1", app: "wayfarer", route: "A", dir: "out", sim: true),
            .syncFlash, .lock, .unlock, .appState("background"), .battery(level: 0.8), .view(from: "overview", to: "compass", via: "tap"),
            .tap(target: "DP2"), .heading(trueDeg: 12, acc: 5), .dpPass(dp: "DP1", line: "main", via: "gps"),
            .offRoute(off_m: 12), .onRoute(off_m: 3), .laUpdate(dp: "DP2", min: 4), .arrive, .gpsLost, .gpsBack,
            .woz(action: "advance", dp: "DP1"), .gmapsOpen(url: "https://example.org", ok: true), .appRestart,
        ].map(\.name)
        #expect(names == ["leg_start", "sync_flash", "lock", "unlock", "app_state", "battery", "view", "tap", "heading",
                          "dp_pass", "off_route", "on_route", "la_update", "arrive", "gps_lost", "gps_back", "woz",
                          "gmaps_open", "app_restart"])
    }
}

struct GPSWatchdogTests {
    @Test func lostAfterTheLossTimeAndBackOnTheNextUsableFix() {
        var dog = GPSWatchdog(loss_s: 15)
        #expect(dog.usableFix(at: 1000) == nil)
        #expect(dog.check(at: 15_999) == nil)
        #expect(dog.check(at: 16_000) == .lost)
        #expect(dog.check(at: 17_000) == nil, "reported once")
        #expect(dog.isLost)
        #expect(dog.usableFix(at: 20_000) == .back)
        #expect(dog.usableFix(at: 21_000) == nil)
    }

    @Test func aLegWithNoFixAtAllIsLostToo() {
        var dog = GPSWatchdog(loss_s: 15, start_ms: 0)
        #expect(dog.check(at: 15_000) == .lost)
    }

    @Test func usabilityFollowsTheAccuracyLimit() {
        let t = Date()
        #expect(Fix(t: t, ms: 0, lat: 0, lon: 0, acc: 25).isUsable(accuracyMax_m: 25))
        #expect(!Fix(t: t, ms: 0, lat: 0, lon: 0, acc: 25.1).isUsable(accuracyMax_m: 25))
        #expect(!Fix(t: t, ms: 0, lat: 0, lon: 0, acc: -1).isUsable(accuracyMax_m: 25))
    }
}
