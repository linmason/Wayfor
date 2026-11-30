import Testing
@testable import GeoKit

struct PolylineTests {
    static let origin = LatLon(lat: 59.91, lon: 10.73)

    /// A point `east`, `north` metres from the origin (small offsets only).
    static func p(_ east: Double, _ north: Double) -> LatLon {
        let x = Geo.destination(from: origin, bearing: east >= 0 ? 90 : 270, distance: abs(east))
        return Geo.destination(from: x, bearing: north >= 0 ? 0 : 180, distance: abs(north))
    }

    /// An L: 100 m north, then 100 m east.
    let l = Polyline([p(0, 0), p(0, 100), p(100, 100)])

    @Test func lengthAndPoints() {
        #expect(abs(l.length - 200) < 0.1)
        #expect(Geo.distance(l.point(at: 50), Self.p(0, 50)) < 0.1)
        #expect(Geo.distance(l.point(at: 150), Self.p(50, 100)) < 0.1)
        #expect(Geo.distance(l.point(at: -10), Self.p(0, 0)) < 0.01)
        #expect(Geo.distance(l.point(at: 999), Self.p(100, 100)) < 0.01)
    }

    @Test func duplicatePointsAreDropped() {
        let line = Polyline([Self.p(0, 0), Self.p(0, 0), Self.p(0, 10), Self.p(0, 10)])
        #expect(line.points.count == 2)
    }

    @Test func projectionGivesAlongAndDistance() throws {
        let proj = try #require(l.project(Self.p(10, 40)))
        #expect(abs(proj.along - 40) < 0.2)
        #expect(abs(proj.distance - 10) < 0.2)
        let corner = try #require(l.project(Self.p(-5, 120)))
        #expect(abs(corner.along - 100) < 0.5)
    }

    @Test func projectionCanBeLimitedToARange() throws {
        // Near the corner, but only the second leg may be used.
        let proj = try #require(l.project(Self.p(-10, 90), within: 120 ... 200))
        #expect(abs(proj.along - 120) < 0.2)
    }

    @Test func aLoopProjectsToItsEarliestPointOnATie() throws {
        let loop = Polyline([Self.p(0, 0), Self.p(0, 30), Self.p(30, 30), Self.p(30, 0), Self.p(0, 0)])
        let atBase = try #require(loop.project(Self.p(0, 0)))
        #expect(atBase.along < 0.01)
    }

    @Test func bearingsAroundACorner() {
        #expect(abs(Geo.signedAngle(from: 0, to: l.bearing(arrivingAt: 100, over: 20))) < 0.5)
        #expect(abs(Geo.signedAngle(from: 90, to: l.bearing(leaving: 100, over: 20))) < 0.5)
        // At the start there is nothing before: the first segment's bearing.
        #expect(abs(Geo.signedAngle(from: 0, to: l.bearing(arrivingAt: 0, over: 20))) < 0.5)
        // At the end there is nothing after: the last segment's bearing.
        #expect(abs(Geo.signedAngle(from: 90, to: l.bearing(leaving: 200, over: 20))) < 0.5)
    }

    @Test func sliceAndReverse() {
        let slice = Polyline(l.slice(from: 50, to: 150))
        #expect(abs(slice.length - 100) < 0.2)
        let back = l.reversed()
        #expect(back.start == l.end)
        #expect(abs(back.length - l.length) < 0.01)
    }
}
