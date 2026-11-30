import Testing
@testable import GeoKit

struct GeoTests {
    let oslo = LatLon(lat: 59.9116, lon: 10.7335)

    @Test func distanceOfOneDegreeOfLatitude() {
        let d = Geo.distance(LatLon(lat: 59, lon: 10), LatLon(lat: 60, lon: 10))
        #expect(abs(d - 111_195) < 5)
    }

    @Test func distanceIsZeroToItself() {
        #expect(Geo.distance(oslo, oslo) == 0)
    }

    @Test func bearingsToTheFourCompassPoints() {
        let north = Geo.destination(from: oslo, bearing: 0, distance: 100)
        let east = Geo.destination(from: oslo, bearing: 90, distance: 100)
        let south = Geo.destination(from: oslo, bearing: 180, distance: 100)
        let west = Geo.destination(from: oslo, bearing: 270, distance: 100)
        #expect(abs(Geo.bearing(from: oslo, to: north) - 0) < 0.01 || abs(Geo.bearing(from: oslo, to: north) - 360) < 0.01)
        #expect(abs(Geo.bearing(from: oslo, to: east) - 90) < 0.1)
        #expect(abs(Geo.bearing(from: oslo, to: south) - 180) < 0.01)
        #expect(abs(Geo.bearing(from: oslo, to: west) - 270) < 0.1)
    }

    @Test(arguments: [0.0, 37, 123, 200, 315])
    func destinationRoundTrips(bearing: Double) {
        let p = Geo.destination(from: oslo, bearing: bearing, distance: 250)
        #expect(abs(Geo.distance(oslo, p) - 250) < 0.01)
        #expect(abs(Geo.signedAngle(from: bearing, to: Geo.bearing(from: oslo, to: p))) < 0.1)
    }

    @Test func signedAngleWrapsAround() {
        #expect(Geo.signedAngle(from: 350, to: 10) == 20)
        #expect(Geo.signedAngle(from: 10, to: 350) == -20)
        #expect(Geo.signedAngle(from: 0, to: 180) == 180)
        #expect(Geo.signedAngle(from: 180, to: 0) == 180)
        #expect(Geo.signedAngle(from: 90, to: 45) == -45)
    }

    @Test func normalizedDegrees() {
        #expect(Geo.normalizedDegrees(-90) == 270)
        #expect(Geo.normalizedDegrees(720) == 0)
        #expect(Geo.normalizedDegrees(359.5) == 359.5)
    }
}

struct HeadingSmootherTests {
    @Test func firstSampleIsTakenAsIs() {
        var s = HeadingSmoother(timeConstant_s: 0.3)
        #expect(s.value == nil)
        #expect(abs(s.update(heading: 42, dt_s: 0) - 42) < 1e-9)
    }

    @Test func smoothsAcrossNorthWithoutSwingingSouth() {
        var s = HeadingSmoother(timeConstant_s: 0.3)
        s.update(heading: 350, dt_s: 0)
        let h = s.update(heading: 10, dt_s: 0.1)
        // Between 350 and 10 through north, never near 180.
        #expect(h > 350 || h < 10)
    }

    @Test func settlesAfterSeveralTimeConstants() {
        var s = HeadingSmoother(timeConstant_s: 0.3)
        s.update(heading: 0, dt_s: 0)
        var h = 0.0
        for _ in 0..<30 { h = s.update(heading: 90, dt_s: 0.1) }  // 3 s = 10 time constants
        #expect(abs(h - 90) < 0.5)
    }

    @Test func zeroTimeConstantFollowsImmediately() {
        var s = HeadingSmoother(timeConstant_s: 0)
        s.update(heading: 10, dt_s: 0)
        #expect(abs(s.update(heading: 200, dt_s: 0.1) - 200) < 1e-9)
    }
}
