import Foundation
import GeoKit
import Testing
import TestSupport
@testable import SitePack

/// Derived values (docs/site-pack-format.md §4), return legs, the pack hash and AT1.
struct DerivedValuesTests {
    typealias F = Fixtures

    func pack() throws -> SitePack {
        try #require(F.load(F.pack()).pack)
    }

    @Test func decisionPointsAreNumberedWithBearingsAndTurns() throws {
        let leg = try #require(try pack().legs["A-out"])
        #expect(leg.decisionPoints.map(\.name) == ["DP1", "DP2", "DP3"])
        #expect(leg.decisionPoints.map(\.turn) == [.right, .left, .straight])
        let dp1 = leg.decisionPoints[0]
        #expect(abs(dp1.along - 100) < 0.5)
        #expect(abs(Geo.signedAngle(from: 0, to: dp1.approachBearing)) < 1)
        #expect(abs(Geo.signedAngle(from: 90, to: dp1.exitBearing)) < 1)
        #expect(abs(dp1.turnAngle - 90) < 1)
    }

    @Test func alternativeGeometryMinutesAndPlace() throws {
        let alt = try #require(try pack().legs["A-out"]?.alternative("alt-park"))
        #expect(alt.type == "park")
        #expect(abs(alt.branchAlong - 100) < 0.5)
        #expect(abs(alt.rejoinAlong - 275) < 0.5)
        #expect(abs(alt.extraMetres - 160) < 1)
        #expect(alt.extraMinutes == 2)
        // The whole path: 100 m of main, the 335 m alternative, then the last 75 m of main.
        #expect(abs(alt.path.length - 510) < 1)
        #expect(alt.decisionPoints.map(\.name) == ["alt-park-DP1"])
        #expect(alt.decisionPoints[0].turn == .right)
        #expect(Geo.distance(alt.bubble, F.p(-80, 175)) < 0.5)
        #expect(alt.place?.name == "Cafe")
        #expect(alt.place?.symbol == "cafe")
    }

    @Test func decisionPointsAlongAnAlternativesPath() throws {
        let leg = try #require(try pack().legs["A-out"])
        let alt = try #require(leg.alternative("alt-park"))
        let onPath = leg.decisionPoints(onPath: "alt-park")
        // DP2 lies on the part of main the alternative skips; DP1 and DP3 are where it leaves and rejoins.
        #expect(onPath.map(\.point.name) == ["DP1", "alt-park-DP1", "DP3"])
        #expect(abs(onPath[1].along - (alt.sectionStart + 155)) < 0.5)
        #expect(abs(onPath[2].along - alt.sectionEnd) < 0.5)
        #expect(leg.lineName(onPath: "alt-park", at: 30) == "main")
        #expect(leg.lineName(onPath: "alt-park", at: alt.sectionStart + 100) == "alt-park")
        #expect(leg.lineName(onPath: "alt-park", at: alt.sectionEnd + 5) == "main")
    }

    @Test func returnLegReversesTheRouteAndRederivesTurns() throws {
        let pack = try pack()
        let out = try #require(pack.legs["A-out"]), back = try #require(pack.legs["A-back"])
        #expect(back.direction == .back)
        #expect(abs(back.main.length - out.main.length) < 0.01)
        #expect(Geo.distance(back.destination, F.p(0, 0)) < 0.01)
        // Return DP1 is the outbound point nearest the destination.
        #expect(back.decisionPoints.map(\.sourceName) == ["DP3", "DP2", "DP1"])
        #expect(back.decisionPoints.map(\.name) == ["DP1", "DP2", "DP3"])
        #expect(back.decisionPoints.map(\.turn) == [.straight, .right, .left])
        // Approach bearings are from the return side.
        #expect(abs(Geo.signedAngle(from: 180, to: back.decisionPoints[1].approachBearing)) < 1)
        // The alternative is reversed and fits.
        let alt = try #require(back.alternative("alt-park"))
        #expect(abs(alt.branchAlong - 75) < 0.5)
        #expect(abs(alt.rejoinAlong - 250) < 0.5)
        #expect(alt.decisionPoints.map(\.turn) == [.left])
    }

    @Test func returnFileWithItsOwnDecisionPoints() throws {
        var files = F.pack()
        let back = GPXDocument(
            tracks: [.init(name: "main", points: [F.p(100, 250), F.p(100, 100), F.p(0, 100), F.p(0, 0)])],
            waypoints: [.init(coordinate: F.p(100, 100), name: "R1", type: "decision")])
        files["route-A.return.gpx"] = Data(back.xml().utf8)
        let leg = try #require(F.load(files).pack?.legs["A-back"])
        #expect(leg.decisionPoints.map(\.sourceName) == ["R1"])
    }

    @Test func returnFileWithoutDecisionPointsBorrowsTheOutboundOnesNearIt() throws {
        var files = F.pack()
        let back = GPXDocument(tracks: [.init(name: "main", points: [F.p(100, 250), F.p(100, 100), F.p(0, 100), F.p(0, 0)])])
        files["route-A.return.gpx"] = Data(back.xml().utf8)
        let leg = try #require(F.load(files).pack?.legs["A-back"])
        #expect(leg.decisionPoints.map(\.sourceName) == ["DP3", "DP2", "DP1"])
    }

    @Test func practiceIsALoopToTheBase() throws {
        let leg = try #require(try pack().legs["practice"])
        #expect(leg.direction == .loop)
        #expect(leg.decisionPoints.map(\.turn) == [.right, .right, .right])
        #expect(abs(leg.main.length - 120) < 0.5)
    }

    @Test func settingsComeFromSiteJSON() throws {
        var files = F.pack()
        files["site.json"] = Data(#"{"id": "grid", "name": "Grid", "base": {"lat": 59.91, "lon": 10.73}, "settings": {"turnAngle_deg": 95}}"#.utf8)
        let pack = try #require(F.load(files).pack)
        #expect(pack.settings.turnAngle_deg == 95)
        #expect(pack.legs["A-out"]?.decisionPoints.map(\.turn) == [.straight, .straight, .straight])
    }

    @Test func packHashCoversEveryFile() {
        let files = F.pack()
        let hash = SitePackLoader.sha256(files)
        #expect(hash.count == 64)
        #expect(SitePackLoader.sha256(files) == hash)
        var changed = files
        changed["overrides/A-out-DP1.png"] = Data([1, 2, 3])
        #expect(SitePackLoader.sha256(changed) != hash)
        // Path and content are separated, so moving bytes between them changes the hash.
        #expect(SitePackLoader.sha256(["ab": Data("c".utf8)]) != SitePackLoader.sha256(["a": Data("bc".utf8)]))
    }
}

/// AT1 at logic level: the dev pack imports with no errors, and each broken pack is blocked
/// with the right message.
struct AT1PackValidationTests {
    @Test func osloDevImportsCleanly() throws {
        let (pack, report) = try Fixtures.sitePack("SitePacks/oslo-dev")
        #expect(report.errors.isEmpty, "\(report.errors)")
        #expect(report.warnings.isEmpty, "\(report.warnings)")
        let legs = try #require(pack?.legs)
        for key in ["A-out", "B-out"] {
            let leg = try #require(legs[key])
            #expect((5 ... 6).contains(leg.decisionPoints.count))
            #expect(abs(leg.main.length - 750) < 200, "\(key) is \(Int(leg.main.length)) m")
            #expect(leg.alternatives.allSatisfy { (2 ... 4).contains($0.extraMinutes) })
            #expect(leg.foils.count == 2)
        }
        #expect(legs["A-out"]?.alternatives.contains { $0.place?.symbol == "cafe" } == true)
        #expect((200 ... 400).contains(legs["practice"]?.main.length ?? 0))
    }

    @Test(arguments: [
        ("no-main", "E-NO-MAIN"), ("no-rejoin", "E-NO-REJOIN"), ("dp-beyond-snap", "E-DP-FAR"),
        ("dest-far", "E-DEST-FAR"), ("no-decision", "E-NO-DECISION"),
    ])
    func brokenPackIsBlocked(name: String, code: String) throws {
        let (pack, report) = try Fixtures.sitePack("SitePacks/broken/\(name)")
        #expect(pack == nil)
        #expect(!report.errors.isEmpty)
        #expect(Set(report.errors.map(\.code)) == [code], "\(report.errors)")
    }
}
