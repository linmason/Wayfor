import Foundation
import GeoKit
import Testing
import TestSupport
@testable import SitePack

/// Every validation error and warning (docs/site-pack-format.md §5), each from one change to a
/// valid pack.
struct ValidatorTests {
    typealias F = Fixtures

    func issues(_ files: [String: Data]) -> [String] {
        F.load(files).report.issues.map(\.code)
    }

    func with(_ path: String, _ doc: GPXDocument, in files: [String: Data] = Fixtures.pack()) -> [String: Data] {
        var files = files
        files[path] = Data(doc.xml().utf8)
        return files
    }

    func routeA(_ change: (inout GPXDocument) -> Void) -> [String: Data] {
        var doc = F.routeA()
        change(&doc)
        return with("route-A.gpx", doc)
    }

    @Test func theFixtureIsCleanAndLoads() {
        let (pack, report) = F.load(F.pack())
        #expect(report.issues.isEmpty, "\(report.issues)")
        #expect(pack != nil)
        #expect(Set(pack?.legs.keys ?? [:].keys) == Set(SitePack.legKeys))
    }

    // MARK: Errors

    @Test func siteJSONMissingOrInvalid() {
        var files = F.pack()
        files["site.json"] = nil
        #expect(issues(files) == ["E-SITE-JSON"])
        files["site.json"] = Data("{".utf8)
        #expect(issues(files) == ["E-SITE-JSON"])
        files["site.json"] = Data(#"{"name": "x", "base": {"lat": 1, "lon": 2}}"#.utf8)
        let report = F.load(files).report
        #expect(report.errors.map(\.message) == ["site.json missing or invalid: missing id"])
        #expect(F.load(files).pack == nil)
    }

    @Test func missingRouteFile() {
        var files = F.pack()
        files["route-B.gpx"] = nil
        #expect(F.load(files).report.errors.map(\.message) == ["Required file route-B.gpx missing"])
    }

    @Test func notGPX() {
        var files = F.pack()
        files["route-A.gpx"] = Data("garbage".utf8)
        #expect(issues(files) == ["E-GPX"])
    }

    @Test func noMainRoute() {
        let files = routeA { $0.tracks[0].name = "route" }
        #expect(F.load(files).report.errors.map(\.message) == ["route-A.gpx: no main route (a <trk> named main)"])
    }

    @Test func twoMainRoutes() {
        let files = routeA { $0.tracks.append($0.tracks[0]) }
        #expect(issues(files).contains("E-MULTI-MAIN"))
    }

    @Test func destinationMissingOrDoubled() {
        #expect(issues(routeA { $0.waypoints.removeAll { $0.type == "destination" } }) == ["E-NO-DEST"])
        #expect(issues(routeA { $0.waypoints.append(.init(coordinate: F.p(100, 250), name: "End2", type: "destination")) }) == ["E-NO-DEST"])
    }

    @Test func duplicateWaypointName() {
        let files = routeA { $0.waypoints.append(.init(coordinate: F.p(60, 30), name: "F1", type: "foil")) }
        #expect(F.load(files).report.errors.map(\.message) == ["route-A.gpx: duplicate waypoint name F1"])
    }

    @Test func alternativeNeverRejoins() {
        let files = routeA { $0.tracks[1].points.removeLast() }
        #expect(F.load(files).report.errors.map(\.message) == ["route-A.gpx: alternative alt-park never rejoins the main route"])
    }

    @Test func alternativeDoesNotStartOnTheMainRoute() {
        let files = routeA { $0.tracks[1].points.removeFirst() }
        #expect(issues(files).filter { $0.hasPrefix("E-") } == ["E-NO-BRANCH"])
    }

    @Test func decisionPointTooFar() {
        let files = routeA { doc in
            let i = doc.waypoints.firstIndex { $0.name == "DP2" }!
            doc.waypoints[i].coordinate = F.p(50, 50)
        }
        let errors = F.load(files).report.errors.map(\.message)
        #expect(errors.first == "route-A.gpx: decision point DP2 is 50 m from any route (limit 20 m)")
        #expect(Set(errors.map { $0.components(separatedBy: ":").first! }) == ["route-A.gpx", "route-A.gpx (return)"])
    }

    @Test func destinationFarFromTheRouteEnd() {
        let files = routeA { doc in
            let i = doc.waypoints.firstIndex { $0.type == "destination" }!
            doc.waypoints[i].coordinate = F.p(100, 280)
        }
        #expect(F.load(files).report.errors.map(\.message) == ["route-A.gpx: destination is 30 m from the route end (limit 15 m)"])
    }

    @Test func mainRouteWithoutDecisionPoints() {
        let files = routeA { $0.waypoints.removeAll { $0.name.hasPrefix("DP") } }
        let errors = F.load(files).report.errors
        #expect(Set(errors.map(\.code)) == ["E-NO-DECISION"])
        #expect(errors.map(\.message).contains("route-A.gpx: main route has no decision waypoints"))
    }

    // MARK: Warnings

    @Test func noFoils() {
        #expect(issues(routeA { $0.waypoints.removeAll { $0.type == "foil" } }) == ["W-NO-FOILS"])
    }

    @Test func alternativeMinutesOutsideTheTarget() {
        var files = F.pack()
        files["site.json"] = Data(#"{"id": "grid", "name": "Grid", "base": {"lat": 59.91, "lon": 10.73}, "settings": {"altExtraMinutesMax": 1}}"#.utf8)
        let warnings = F.load(files).report.warnings.map(\.message)
        #expect(warnings == ["Alternative alt-park costs 2 extra min (target 2–1)", "Alternative alt-park costs 2 extra min (target 2–1)"])
    }

    @Test func routesOfDifferentLength() {
        var b = F.routeA(mirror: true)
        b.tracks[0].points[3] = F.p(100, -450)
        b.waypoints[b.waypoints.firstIndex { $0.type == "destination" }!].coordinate = F.p(100, -450)
        #expect(issues(with("route-B.gpx", b)) == ["W-AB-LENGTH"])
    }

    @Test func routesWithDifferentDecisionPointCounts() {
        var b = F.routeA(mirror: true)
        b.waypoints.removeAll { $0.name == "DP3" }
        let warnings = F.load(with("route-B.gpx", b)).report.warnings.map(\.message)
        #expect(warnings == ["Routes A and B have different decision-point counts (3 vs 2)"])
    }

    @Test func unattachedPlace() {
        let files = routeA { doc in
            let i = doc.waypoints.firstIndex { $0.type == "place" }!
            doc.waypoints[i].coordinate = F.p(200, 0)
        }
        #expect(issues(files) == ["W-PLACE-UNATTACHED"])
    }

    @Test func alternativeWithoutADecisionPoint() throws {
        let files = routeA { $0.waypoints.removeAll { $0.name == "P1" } }
        #expect(issues(files) == ["W-ALT-NO-DP"])
        // The bubble goes at the alternative's point farthest from the main route.
        let alt = try #require(F.load(files).pack?.legs["A-out"]?.alternative("alt-park"))
        #expect(Geo.distance(alt.bubble, F.p(-80, 160)) < 0.5)
    }

    @Test func routeStartingFarFromTheBase() {
        var files = F.pack()
        let base = F.p(0, -50)
        files["site.json"] = Data(#"{"id": "grid", "name": "Grid", "base": {"lat": \#(base.lat), "lon": \#(base.lon)}}"#.utf8)
        let warnings = F.load(files).report.warnings
        #expect(Set(warnings.map(\.code)) == ["W-START-FAR"])
        #expect(warnings.map(\.message).contains("route-A.gpx: route starts 50 m from the base"))
    }

    @Test func alternativeThatDoesNotFitTheReturnRoute() {
        let back = GPXDocument(
            tracks: [.init(name: "main", points: [F.p(100, 250), F.p(200, 250), F.p(200, 0), F.p(0, 0)])],
            waypoints: [.init(coordinate: F.p(200, 250), name: "R1", type: "decision"),
                        .init(coordinate: F.p(200, 0), name: "R2", type: "decision")])
        let files = with("route-A.return.gpx", back)
        let report = F.load(files).report
        #expect(report.issues.map(\.message) == ["Alternative alt-park doesn't fit the return route and is left off it"])
        #expect(F.load(files).pack?.legs["A-back"]?.alternatives.isEmpty == true)
    }
}
