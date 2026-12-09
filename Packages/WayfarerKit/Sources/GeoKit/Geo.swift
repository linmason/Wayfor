import Foundation

/// A WGS84 position in degrees. Kept separate from `CLLocationCoordinate2D` so this module stays pure.
public struct LatLon: Hashable, Sendable, Codable {
    public var lat: Double
    public var lon: Double

    public init(lat: Double, lon: Double) {
        self.lat = lat
        self.lon = lon
    }
}

/// Spherical-earth geometry. Accurate to well under a metre over the few kilometres of a study site.
public enum Geo {
    /// Mean earth radius (IUGG), in metres.
    public static let earthRadius_m = 6_371_008.8

    /// Great-circle distance in metres (haversine).
    public static func distance(_ a: LatLon, _ b: LatLon) -> Double {
        let φ1 = a.lat.radians, φ2 = b.lat.radians
        let dφ = (b.lat - a.lat).radians, dλ = (b.lon - a.lon).radians
        let h = sin(dφ / 2) * sin(dφ / 2) + cos(φ1) * cos(φ2) * sin(dλ / 2) * sin(dλ / 2)
        return 2 * earthRadius_m * asin(min(1, sqrt(h)))
    }

    /// Initial bearing from `a` to `b`, in degrees clockwise from true north, in [0, 360).
    public static func bearing(from a: LatLon, to b: LatLon) -> Double {
        let φ1 = a.lat.radians, φ2 = b.lat.radians, dλ = (b.lon - a.lon).radians
        let y = sin(dλ) * cos(φ2)
        let x = cos(φ1) * sin(φ2) - sin(φ1) * cos(φ2) * cos(dλ)
        return normalizedDegrees(atan2(y, x).degrees)
    }

    /// The point `distance` metres from `origin` along `bearing` degrees.
    public static func destination(from origin: LatLon, bearing: Double, distance: Double) -> LatLon {
        let δ = distance / earthRadius_m
        let θ = bearing.radians
        let φ1 = origin.lat.radians, λ1 = origin.lon.radians
        let φ2 = asin(sin(φ1) * cos(δ) + cos(φ1) * sin(δ) * cos(θ))
        let λ2 = λ1 + atan2(sin(θ) * sin(δ) * cos(φ1), cos(δ) - sin(φ1) * sin(φ2))
        var lon = λ2.degrees
        lon = (lon + 540).truncatingRemainder(dividingBy: 360) - 180
        return LatLon(lat: φ2.degrees, lon: lon)
    }

    /// An angle in degrees mapped into [0, 360).
    public static func normalizedDegrees(_ degrees: Double) -> Double {
        let r = degrees.truncatingRemainder(dividingBy: 360)
        return r < 0 ? r + 360 : r
    }

    /// The signed turn from bearing `from` to bearing `to`, in (−180, 180]. Positive turns right.
    public static func signedAngle(from: Double, to: Double) -> Double {
        var d = (to - from).truncatingRemainder(dividingBy: 360)
        if d <= -180 { d += 360 }
        if d > 180 { d -= 360 }
        return d
    }
}

/// A flat frame in metres east and north of an origin, for plane geometry (clipping, angles) over
/// a study site. Equirectangular: off by a few metres at most a few kilometres from the origin.
public struct LocalFrame: Sendable {
    public typealias Point = (east: Double, north: Double)
    public let origin: LatLon
    private let metresPerDegreeLat: Double
    private let metresPerDegreeLon: Double

    public init(origin: LatLon) {
        self.origin = origin
        metresPerDegreeLat = Geo.earthRadius_m * .pi / 180
        metresPerDegreeLon = metresPerDegreeLat * cos(origin.lat.radians)
    }

    public func point(_ p: LatLon) -> Point {
        ((p.lon - origin.lon) * metresPerDegreeLon, (p.lat - origin.lat) * metresPerDegreeLat)
    }

    /// The bearing of a point seen from the origin, in degrees clockwise from north, in [0, 360).
    public static func bearing(_ p: Point) -> Double {
        Geo.normalizedDegrees(atan2(p.east, p.north).degrees)
    }
}

extension Double {
    var radians: Double { self * .pi / 180 }
    var degrees: Double { self * 180 / .pi }
}
