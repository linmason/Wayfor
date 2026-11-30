import Foundation
import Testing
@testable import SitePack

struct SiteSettingsTests {
    @Test func emptyObjectGivesTheDefaults() throws {
        let s = try JSONDecoder().decode(SiteSettings.self, from: Data("{}".utf8))
        #expect(s == SiteSettings.defaults)
    }

    @Test func defaultsMatchTheFormatDoc() {
        let d = SiteSettings.defaults
        #expect(d.snap_m == 20)
        #expect(d.turn_m == 8)
        #expect(d.branch_m == 15)
        #expect(d.offRoute_m == 10)
        #expect(d.accuracyMax_m == 25)
        #expect(d.walkingSpeed_mps == 1.35)
        #expect(d.headingSmoothing_s == 0.3)
        #expect(d.cueSchedule == [SiteSettings.CueTrigger(s: 5, m: 8)])
        #expect(d.snapshot == SiteSettings.Snapshot(distance_m: 180, pitch_deg: 55, size_px: 600))
    }

    @Test func listedKeysOverrideOnlyThemselves() throws {
        let json = #"{"turn_m": 10, "snapshot": {"pitch_deg": 60}, "cueSchedule": [{"s": 6}, {"m": 3}]}"#
        let s = try JSONDecoder().decode(SiteSettings.self, from: Data(json.utf8))
        #expect(s.turn_m == 10)
        #expect(s.snap_m == 20)
        #expect(s.snapshot.pitch_deg == 60)
        #expect(s.snapshot.distance_m == 180)
        #expect(s.cueSchedule == [SiteSettings.CueTrigger(s: 6), SiteSettings.CueTrigger(m: 3)])
    }

    @Test func wrongTypeIsAnError() {
        let json = #"{"turn_m": "eight"}"#
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(SiteSettings.self, from: Data(json.utf8))
        }
    }
}
