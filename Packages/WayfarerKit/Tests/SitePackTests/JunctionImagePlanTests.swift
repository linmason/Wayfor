import Foundation
import GeoKit
import Testing
import TestSupport
@testable import SitePack

struct JunctionImagePlanTests {
    typealias F = Fixtures

    func pack() throws -> SitePack { try #require(F.load(F.pack()).pack) }

    @Test func everyDecisionPointOnEveryLegGetsASpec() throws {
        let pack = try pack()
        let specs = JunctionImagePlan.specs(for: pack)
        // practice 3; A-out, A-back, B-out, B-back: 3 main + 1 on the alternative each; and each leg's destination.
        #expect(specs.count == 3 + 4 * 4 + 5)
        #expect(Set(specs.map(\.key)).count == specs.count, "keys are unique")
        #expect(specs.prefix(5).map(\.key) == ["practice-DP1", "practice-DP2", "practice-DP3", "practice-destination", "A-out-DP1"])
        #expect(specs.contains { $0.key == "A-back-alt-park-DP1" })
    }

    /// The destination's pictures look along the way in, with no way on (Mason, 6 Dec).
    @Test func theDestinationGetsItsOwnPictures() throws {
        let pack = try pack()
        let spec = try #require(JunctionImagePlan.specs(for: pack).first { $0.key == "A-out-destination" })
        #expect(spec.isDestination && spec.junction == "A-out-destination")
        #expect(spec.variants == ImageVariant.allCases)
        #expect(Geo.distance(spec.center, F.p(100, 250)) < 0.01)
        #expect(abs(Geo.signedAngle(from: 0, to: spec.heading)) < 1, "arriving northbound")
        #expect(spec.exit.isEmpty && spec.arms.isEmpty)
        #expect(Polyline(spec.approach).length > 10)
        #expect(Geo.distance(try #require(spec.approach.last), F.p(100, 250)) < 0.5, "the way in ends at the destination")
        #expect(spec.overridePath == "overrides/A-out-destination.png")
    }

    @Test func cameraLooksAlongTheApproach() throws {
        let spec = try #require(JunctionImagePlan.specs(for: try pack()).first { $0.key == "A-out-DP2" })
        #expect(Geo.distance(spec.center, F.p(100, 100)) < 0.01)
        #expect(abs(Geo.signedAngle(from: 90, to: spec.heading)) < 1, "arriving eastbound")
        #expect(spec.distance_m == 100 && spec.pitch_deg == 55 && spec.size_px == 600)
        #expect(spec.fileName(.lock) == "A-out-DP2-lock.png")
        #expect(spec.overridePath == "overrides/A-out-DP2.png")
    }

    /// Long enough to run off the picture, but the approach stops short of the camera, since
    /// points behind it can't be placed.
    @Test func overlayLinesRunPastThePictureButNotBehindTheCamera() throws {
        let pack = try pack()
        let spec = try #require(JunctionImagePlan.specs(for: pack).first { $0.key == "A-out-DP2" })
        let leg = try #require(pack.legs["A-out"])
        let dp = try #require(leg.decisionPoints.first { $0.name == "DP2" })
        let s = pack.settings
        let cameraBack = s.snapshot.distance_m * sin(s.snapshot.pitch_deg * .pi / 180)
        #expect(abs(Polyline(spec.approach).length - min(s.overlayArm_m, cameraBack * 0.9, dp.along)) < 0.5)
        #expect(Polyline(spec.approach).length < cameraBack)
        #expect(abs(Polyline(spec.exit).length - min(s.overlayArm_m, leg.main.length - dp.along)) < 0.5)
        #expect(Geo.distance(spec.approach.last!, spec.center) < 0.01)
        #expect(Geo.distance(spec.exit.first!, spec.center) < 0.01)
        #expect(spec.arms.isEmpty)
    }

    @Test func theAlternativeArmIsDrawnWhereItLeaves() throws {
        let specs = JunctionImagePlan.specs(for: try pack())
        let dp1 = try #require(specs.first { $0.key == "A-out-DP1" })
        #expect(dp1.arms.map(\.id) == ["alt-park"])
        #expect(dp1.arms[0].extraMinutes == 2)
        // The arm heads west, away from the main route's exit east.
        let arm = Polyline(dp1.arms[0].points)
        let pack = try pack()
        let alt = try #require(pack.legs["A-out"]?.alternatives.first)
        let expected = min(alt.sectionStart + pack.settings.overlayArm_m, alt.path.length) - alt.branchAlong
        #expect(abs(arm.length - expected) < 1)
        #expect(arm.point(at: 30).lon < dp1.center.lon, "it leaves westward")
        // On the way back the arm is at return DP1, where the reversed alternative leaves.
        let back = try #require(specs.first { $0.key == "A-back-DP1" })
        #expect(back.arms.map(\.id) == ["alt-park"])
    }

    @Test func checksCoverEveryJunction() throws {
        let specs = JunctionImagePlan.specs(for: try pack())
        var checks = ImageChecks(packSHA256: "x")
        #expect(checks.missing(specs).count == specs.count)
        checks.checked = Set(specs.map(\.key).dropLast())
        #expect(checks.missing(specs) == [specs.last!.key])
        #expect(!checks.isComplete(specs))
        checks.checked.insert(specs.last!.key)
        #expect(checks.isComplete(specs))
        let json = try JSONEncoder().encode(checks)
        #expect(try JSONDecoder().decode(ImageChecks.self, from: json) == checks)
    }

    @Test func branchAwayFromAnyDecisionPointIsAWarning() {
        var files = F.pack()
        var a = F.routeA()
        // Leave 50 m before DP1 instead.
        a.tracks[1].points[0] = F.p(0, 50)
        a.tracks[1].points[1] = F.p(-80, 50)
        files["route-A.gpx"] = Data(a.xml().utf8)
        let warnings = F.load(files).report.warnings.map(\.message)
        #expect(warnings == ["A-out: alternative alt-park leaves the main route 50 m from the nearest decision point, so no junction image shows it"])
    }
}

struct AreaSetTests {
    typealias F = Fixtures

    /// A 40 m square park just west of the grid's main route.
    let park = AreaSet.Area(kind: .park, ring: [F.p(-60, 20), F.p(-20, 20), F.p(-20, 60), F.p(-60, 60)])
    let water = AreaSet.Area(kind: .water, ring: [F.p(300, 0), F.p(400, 0), F.p(400, 100), F.p(300, 100)])

    @Test func pointInPolygonAndDistance() {
        #expect(park.contains(F.p(-40, 40)))
        #expect(!park.contains(F.p(0, 40)))
        let main = Polyline([F.p(0, 0), F.p(0, 100)])
        #expect(abs(park.distance(to: main) - 20) < 0.5)
        let through = Polyline([F.p(-80, 40), F.p(0, 40)])
        #expect(park.distance(to: through) == 0)
    }

    @Test func areasNearALine() {
        let set = AreaSet(packSHA256: "x", areas: [park, water])
        let main = Polyline([F.p(0, 0), F.p(0, 100)])
        #expect(set.near(main, within: 30) == [.park: 1])
        #expect(set.near(main, within: 10).isEmpty)
        #expect(AreaSet.describe(set.near(main, within: 400)) == "park 1, water 1")
        #expect(AreaSet.describe([:]) == "none")
    }

    @Test func roundTripsAsJSON() throws {
        let set = AreaSet(packSHA256: "x", areas: [park])
        #expect(try JSONDecoder().decode(AreaSet.self, from: JSONEncoder().encode(set)) == set)
    }
}
