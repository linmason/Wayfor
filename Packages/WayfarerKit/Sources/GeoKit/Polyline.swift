import Foundation

/// A line on the ground (a route, or one of its alternatives), measured in metres along it.
///
/// Lengths are haversine; projection is done in a local flat frame around each segment, which is
/// accurate to centimetres at street scale.
public struct Polyline: Sendable, Equatable {
    public let points: [LatLon]
    /// Distance along the line at each point; `cumulative[0] == 0`.
    public let cumulative: [Double]

    public var length: Double { cumulative.last ?? 0 }
    public var start: LatLon? { points.first }
    public var end: LatLon? { points.last }

    /// Consecutive duplicate points are dropped, so no segment has zero length.
    public init(_ points: [LatLon]) {
        var kept: [LatLon] = []
        for p in points where kept.last.map({ Geo.distance($0, p) > 0.01 }) ?? true {
            kept.append(p)
        }
        var cumulative: [Double] = kept.isEmpty ? [] : [0]
        for i in kept.indices.dropFirst() {
            cumulative.append(cumulative[i - 1] + Geo.distance(kept[i - 1], kept[i]))
        }
        self.points = kept
        self.cumulative = cumulative
    }

    /// The point `along` metres from the start, clamped to the line.
    public func point(at along: Double) -> LatLon {
        guard points.count > 1 else { return points.first ?? LatLon(lat: 0, lon: 0) }
        let a = min(max(along, 0), length)
        let i = segmentIndex(containing: a)
        let segLength = cumulative[i + 1] - cumulative[i]
        let t = segLength > 0 ? (a - cumulative[i]) / segLength : 0
        return Self.interpolate(points[i], points[i + 1], t)
    }

    /// Bearing of the segment at `along`, in degrees clockwise from north.
    public func bearing(at along: Double) -> Double {
        guard points.count > 1 else { return 0 }
        let i = segmentIndex(containing: min(max(along, 0), length))
        return Geo.bearing(from: points[i], to: points[i + 1])
    }

    /// Bearing from the point `back` metres before `along` to the point at `along`. Falls back to
    /// the segment bearing when the two points coincide (at the start of the line).
    public func bearing(arrivingAt along: Double, over back: Double) -> Double {
        let from = point(at: along - back), to = point(at: along)
        return Geo.distance(from, to) > 0.5 ? Geo.bearing(from: from, to: to) : bearing(at: along)
    }

    /// Bearing from the point at `along` to the point `ahead` metres after it. Falls back to the
    /// segment bearing arriving at the end of the line.
    public func bearing(leaving along: Double, over ahead: Double) -> Double {
        let from = point(at: along), to = point(at: along + ahead)
        if Geo.distance(from, to) > 0.5 { return Geo.bearing(from: from, to: to) }
        return bearing(at: max(along - 0.01, 0))
    }

    /// Where `p` projects onto the line.
    public struct Projection: Sendable, Equatable {
        /// Metres along the line.
        public var along: Double
        /// Metres from `p` to the line.
        public var distance: Double
        /// The nearest point on the line.
        public var point: LatLon
    }

    /// The nearest point on the line to `p`, optionally only within `range` (metres along).
    /// When several points are equally near, the one earliest along the line wins.
    public func project(_ p: LatLon, within range: ClosedRange<Double>? = nil) -> Projection? {
        guard let first = points.first else { return nil }
        let lo = max(range?.lowerBound ?? 0, 0), hi = min(range?.upperBound ?? length, length)
        guard points.count > 1 else {
            return Projection(along: 0, distance: Geo.distance(p, first), point: first)
        }
        guard lo <= hi else { return nil }
        var best: Projection?
        for i in 0 ..< points.count - 1 {
            let a0 = cumulative[i], a1 = cumulative[i + 1]
            guard a1 >= lo, a0 <= hi else { continue }
            let segLength = a1 - a0
            var t = Self.projectionParameter(p, onto: points[i], points[i + 1])
            if segLength > 0 {
                t = min(max(t, (lo - a0) / segLength), (hi - a0) / segLength)
            }
            t = min(max(t, 0), 1)
            let q = Self.interpolate(points[i], points[i + 1], t)
            let d = Geo.distance(p, q)
            if best == nil || d < best!.distance - 1e-9 {
                best = Projection(along: a0 + t * segLength, distance: d, point: q)
            }
        }
        return best
    }

    /// Like `project(_:within:)`, but weighing nearness against continuity: the point that
    /// minimises its distance from `p` plus `weight` × its distance along from `expected`. Where
    /// the line doubles back close to itself, the nearest point to a noisy `p` can be on the far
    /// side; this keeps to the stretch the walker is on. A `p` right on the line still lands where
    /// it is, since moving along costs a full metre of distance per metre and continuity less.
    public func project(_ p: LatLon, within range: ClosedRange<Double>? = nil, expecting expected: Double, weight: Double) -> Projection? {
        guard weight > 0, points.count > 1 else { return project(p, within: range) }
        let lo = max(range?.lowerBound ?? 0, 0), hi = min(range?.upperBound ?? length, length)
        guard lo <= hi else { return nil }
        func score(_ a: Double) -> Double { Geo.distance(p, point(at: a)) + weight * abs(a - expected) }
        // Candidates: every metre, where `p` projects on each segment, and the expected point.
        var candidates = Array(stride(from: lo, through: hi, by: 1.0)) + [hi, min(max(expected, lo), hi)]
        for i in 0 ..< points.count - 1 where cumulative[i + 1] >= lo && cumulative[i] <= hi {
            let t = min(max(Self.projectionParameter(p, onto: points[i], points[i + 1]), 0), 1)
            candidates.append(min(max(cumulative[i] + t * (cumulative[i + 1] - cumulative[i]), lo), hi))
        }
        var best = candidates.min { score($0) < score($1) } ?? lo
        // Refine between the neighbouring metres (golden section).
        var a = max(best - 1, lo), b = min(best + 1, hi)
        let g = (sqrt(5) - 1) / 2
        for _ in 0 ..< 24 where b - a > 0.01 {
            let c = b - g * (b - a), d = a + g * (b - a)
            if score(c) < score(d) { b = d } else { a = c }
        }
        if score((a + b) / 2) < score(best) { best = (a + b) / 2 }
        let q = point(at: best)
        return Projection(along: best, distance: Geo.distance(p, q), point: q)
    }

    /// Distance from `p` to the nearest point of the line.
    public func distance(to p: LatLon) -> Double {
        project(p)?.distance ?? .infinity
    }

    /// The points between `from` and `to` metres along, including interpolated end points.
    public func slice(from: Double, to: Double) -> [LatLon] {
        guard points.count > 1 else { return points }
        let a = min(max(from, 0), length), b = min(max(to, 0), length)
        guard a < b else { return [point(at: a)] }
        var result = [point(at: a)]
        for i in points.indices where cumulative[i] > a && cumulative[i] < b {
            result.append(points[i])
        }
        result.append(point(at: b))
        return result
    }

    public func reversed() -> Polyline { Polyline(points.reversed()) }

    // MARK: Helpers

    private func segmentIndex(containing along: Double) -> Int {
        // The last segment whose start is at or before `along`.
        var lo = 0, hi = points.count - 2
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if cumulative[mid] <= along { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    static func interpolate(_ a: LatLon, _ b: LatLon, _ t: Double) -> LatLon {
        LatLon(lat: a.lat + (b.lat - a.lat) * t, lon: a.lon + (b.lon - a.lon) * t)
    }

    /// Parameter of `p`'s projection onto the infinite line through `a` and `b`, in a flat frame
    /// centred on `a`.
    static func projectionParameter(_ p: LatLon, onto a: LatLon, _ b: LatLon) -> Double {
        let k = cos(a.lat * .pi / 180)
        let bx = (b.lon - a.lon) * k, by = b.lat - a.lat
        let px = (p.lon - a.lon) * k, py = p.lat - a.lat
        let len2 = bx * bx + by * by
        return len2 > 0 ? (px * bx + py * by) / len2 : 0
    }
}
