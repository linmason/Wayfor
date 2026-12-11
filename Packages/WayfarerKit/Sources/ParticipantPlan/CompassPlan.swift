import Foundation
import GeoKit
import NavEngine
import SitePack

/// Compass mode's outer ring and preview (spec §4.3, V3.3–V3.5).
public enum CompassPlan {
    /// An area seen from the walker, as an arc of bearings, clockwise from `start` to `end`.
    public struct Arc: Sendable, Equatable {
        public var kind: AreaSet.Kind
        public var start: Double
        public var end: Double
        public var span: Double { end >= start ? end - start : end + 360 - start }
    }

    public struct RingIcon: Sendable, Equatable {
        public enum Kind: Sendable, Equatable {
            case place(symbol: String?)
            case destination
            /// Where the route leaves the inner ring, with the preview turn's direction.
            case turn(Turn)
        }
        public var kind: Kind
        public var bearing: Double

        /// Which icon shows on top where icons overlap (Mason, 9 Dec): the turn icon, then the
        /// destination, then saved places. Higher is on top.
        public var layer: Int {
            switch kind {
            case .turn: 2
            case .destination: 1
            case .place: 0
            }
        }
    }

    /// How far a detour may reach (V3.4; Mason, 9 Dec): the places you could pass on the way to the
    /// destination for at most `compassDetour_min` extra. Going via a place P costs walker → P →
    /// destination, so the places where that is at most `total` form an ellipse with the walker and
    /// the destination as its foci: long towards the destination, short behind the walker.
    public struct Reach: Sendable, Equatable {
        public var walker: LatLon
        public var destination: LatLon
        /// The most walker → place → destination may add up to, in metres.
        public var total: Double

        public init(walker: LatLon, destination: LatLon, total: Double) {
            self.walker = walker
            self.destination = destination
            self.total = total
        }

        public func contains(_ p: LatLon) -> Bool {
            Geo.distance(walker, p) + Geo.distance(p, destination) <= total
        }
    }

    /// The reach from the walker: the rest of the active line, so the whole route ahead is always
    /// inside however it winds (never less than the straight line), plus `compassDetour_min` of
    /// walking.
    public static func reach(leg: RouteLeg, state: NavState, settings: SiteSettings, walker: LatLon? = nil) -> Reach {
        let walker = walker ?? OverviewPlan.walkerPosition(leg: leg, state: state)
        let line = leg.path(state.activePath) ?? leg.main
        let remaining = max(line.length - state.along_m, Geo.distance(walker, leg.destination))
        return Reach(walker: walker, destination: leg.destination,
                     total: remaining + settings.compassDetour_min * 60 * settings.walkingSpeed_mps)
    }

    /// Which kind shows where areas of different kinds lie the same way, first wins (Mason, 9 Dec):
    /// parks are small places to head for, and water and busy areas are large enough to hide them.
    public static let areaRank: [AreaSet.Kind] = [.park, .water, .busy]

    /// The areas within reach as arcs by bearing, one kind in each direction (V3.4).
    ///
    /// An arc covers the directions in which some of the area lies within reach, not its whole
    /// outline: each edge is cut to the reach and only what is left counts. Seen from the walker, a
    /// line into an area crosses its outline first, so those pieces give exactly its directions.
    /// Where kinds share directions `areaRank` decides, and the area the walker stands in fills
    /// what no other area takes. Arcs come lowest rank first, the order to draw them in, so a
    /// higher rank's rounded ends lie on top.
    public static func arcs(areas: AreaSet, reach: Reach) -> [Arc] {
        let frame = LocalFrame(origin: reach.walker)
        guard let ellipse = Ellipse(destination: frame.point(reach.destination), total: reach.total) else { return [] }
        var near: [AreaSet.Kind: [(Double, Double)]] = [:]
        var standingIn: AreaSet.Kind?
        for area in areas.areas where area.ring.count >= 3 {
            if area.contains(reach.walker) {
                if standingIn.map({ rank(area.kind) < rank($0) }) ?? true { standingIn = area.kind }
                continue
            }
            let ring = area.ring.map(frame.point)
            for (a, b) in zip(ring, ring.dropFirst() + [ring[0]]) {
                guard let piece = ellipse.clip(a, b) else { continue }
                near[area.kind, default: []] += split(narrowest(LocalFrame.bearing(piece.0), LocalFrame.bearing(piece.1)))
            }
        }
        var taken: [(Double, Double)] = []
        var arcs: [Arc] = []
        for kind in areaRank {
            let own = subtract(union(near[kind] ?? []), taken)
            taken = union(taken + own)
            arcs.insert(contentsOf: arcList(kind, own), at: 0)
        }
        if let kind = standingIn {
            arcs.insert(contentsOf: arcList(kind, subtract([(0, 360)], taken)), at: 0)
        }
        return arcs
    }

    private static func rank(_ kind: AreaSet.Kind) -> Int { areaRank.firstIndex(of: kind) ?? areaRank.count }

    /// The shorter way round from one bearing to another, as (start, end) clockwise.
    static func narrowest(_ a: Double, _ b: Double) -> (Double, Double) {
        Geo.signedAngle(from: a, to: b) >= 0 ? (a, b) : (b, a)
    }

    /// Pieces within [0, 360) as arcs of one kind, joined where they meet, across north too.
    private static func arcList(_ kind: AreaSet.Kind, _ pieces: [(Double, Double)]) -> [Arc] {
        merge(pieces).map { piece in
            // A full ring keeps its 360; anything else wraps into [0, 360).
            let full = piece.0 == 0 && piece.1 >= 360
            return Arc(kind: kind, start: piece.0, end: full ? 360 : piece.1.truncatingRemainder(dividingBy: 360))
        }
    }

    /// Pieces within [0, 360), sorted, overlapping or touching ones joined. North is not joined.
    static func union(_ pieces: [(Double, Double)]) -> [(Double, Double)] {
        var joined: [(Double, Double)] = []
        for p in pieces.sorted(by: { $0.0 < $1.0 }) {
            if let last = joined.last, p.0 <= last.1 { joined[joined.count - 1].1 = max(last.1, p.1) } else { joined.append(p) }
        }
        return joined
    }

    /// Pieces within [0, 360) less the bearings in `cut`.
    static func subtract(_ pieces: [(Double, Double)], _ cut: [(Double, Double)]) -> [(Double, Double)] {
        var left = pieces
        for c in cut {
            left = left.flatMap { p -> [(Double, Double)] in
                guard p.0 < c.1, c.0 < p.1 else { return [p] }
                return [(p.0, c.0), (c.1, p.1)].filter { $0.1 - $0.0 > 1e-6 }
            }
        }
        return left
    }

    /// The reach in the walker's flat frame: foci at the walker (the origin) and the destination.
    struct Ellipse {
        let center: LocalFrame.Point
        let cosθ: Double, sinθ: Double
        /// Half the major and minor axes, in metres.
        let a: Double, b: Double

        init?(destination d: LocalFrame.Point, total: Double) {
            let focal = (d.east * d.east + d.north * d.north).squareRoot() / 2
            a = total / 2
            guard a > focal else { return nil }
            b = (a * a - focal * focal).squareRoot()
            center = (d.east / 2, d.north / 2)
            let θ = atan2(d.north, d.east)
            cosθ = cos(θ)
            sinθ = sin(θ)
        }

        /// The part of the segment p–q inside the ellipse, if any.
        func clip(_ p: LocalFrame.Point, _ q: LocalFrame.Point) -> (LocalFrame.Point, LocalFrame.Point)? {
            // In the ellipse's own frame, major axis along x: (x/a)² + (y/b)² ≤ 1, a quadratic in t.
            func own(_ v: LocalFrame.Point) -> (x: Double, y: Double) {
                let e = v.east - center.east, n = v.north - center.north
                return (e * cosθ + n * sinθ, n * cosθ - e * sinθ)
            }
            let u = own(p), w = own(q)
            let dx = w.x - u.x, dy = w.y - u.y
            let qa = dx * dx / (a * a) + dy * dy / (b * b)
            let qb = 2 * (u.x * dx / (a * a) + u.y * dy / (b * b))
            let qc = u.x * u.x / (a * a) + u.y * u.y / (b * b) - 1
            guard qa > 1e-12 else { return qc <= 0 ? (p, q) : nil }
            let disc = qb * qb - 4 * qa * qc
            guard disc > 0 else { return nil }
            let root = disc.squareRoot()
            let lo = max((-qb - root) / (2 * qa), 0), hi = min((-qb + root) / (2 * qa), 1)
            guard hi - lo > 1e-9 else { return nil }
            func at(_ t: Double) -> LocalFrame.Point { (p.east + t * (q.east - p.east), p.north + t * (q.north - p.north)) }
            return (at(lo), at(hi))
        }
    }

    /// An arc as one or two pieces within [0, 360).
    static func split(_ arc: (Double, Double)) -> [(Double, Double)] {
        arc.1 >= arc.0 ? [arc] : [(arc.0, 360), (0, arc.1)]
    }

    /// Joins overlapping pieces, and the pieces either side of north back into one arc.
    static func merge(_ pieces: [(Double, Double)]) -> [(Double, Double)] {
        var merged: [(Double, Double)] = []
        for p in pieces.sorted(by: { $0.0 < $1.0 }) {
            if let last = merged.last, p.0 <= last.1 { merged[merged.count - 1].1 = max(last.1, p.1) } else { merged.append(p) }
        }
        if merged.count > 1, merged.first!.0 == 0, merged.last!.1 >= 360, merged.first!.1 < merged.last!.0 {
            let first = merged.removeFirst()
            merged[merged.count - 1].1 = 360 + first.1
        }
        if merged.count == 1, merged[0].0 == 0, merged[0].1 >= 360 { return [(0, 360)] }
        return merged
    }

    /// The first turn outside the inner ring, or the destination: what the preview sheet shows (V3.5).
    public static func previewTurn(leg: RouteLeg, state: NavState, settings: SiteSettings, walker: LatLon? = nil) -> (point: DecisionPoint, along: Double, minutes: Int)? {
        let walker = walker ?? OverviewPlan.walkerPosition(leg: leg, state: state)
        guard let item = OverviewPlan.upcoming(leg: leg, state: state)
            .first(where: { Geo.distance(walker, $0.point.coordinate) > settings.compassRadius_m }) else { return nil }
        return (item.point, item.along, OverviewPlan.minutes(to: item.along, state: state, settings: settings))
    }

    /// The next decision point, or the destination, while it lies inside the inner ring, else nil.
    /// The pull then turns the ring into that turn's strip (T3).
    public static func ringTurn(leg: RouteLeg, state: NavState, settings: SiteSettings, walker: LatLon? = nil) -> DecisionPoint? {
        guard let next = OverviewPlan.upcoming(leg: leg, state: state).first else { return nil }
        let walker = walker ?? OverviewPlan.walkerPosition(leg: leg, state: state)
        return Geo.distance(walker, next.point.coordinate) <= settings.compassRadius_m ? next.point : nil
    }

    /// The turns whose picture shows on the inner ring's map (V3.2; Mason, 11 Dec): each decision
    /// point on the path being followed, and the destination, is a disc of `compassPreview_m` fixed
    /// on the ground, listed while any of it reaches into the ring. Turns already passed stay until
    /// the walker has left their disc behind, so a picture never goes as the walker passes its turn.
    /// Nearest first.
    public static func sections(leg: RouteLeg, state: NavState, settings: SiteSettings, walker: LatLon? = nil) -> [DecisionPoint] {
        let walker = walker ?? OverviewPlan.walkerPosition(leg: leg, state: state)
        let reach = settings.compassRadius_m + settings.compassPreview_m
        let turns = leg.decisionPoints(onPath: state.activePath).map(\.point) + [leg.destinationPoint]
        return turns.map { ($0, Geo.distance(walker, $0.coordinate)) }
            .filter { $0.1 < reach }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
    }

    /// Whether the next decision point lies inside the inner ring (spec T3).
    public static func nextIsInsideRing(leg: RouteLeg, state: NavState, settings: SiteSettings, walker: LatLon? = nil) -> Bool {
        ringTurn(leg: leg, state: state, settings: settings, walker: walker) != nil
    }

    /// Bearing at which the route ahead first leaves the inner ring.
    public static func exitBearing(leg: RouteLeg, state: NavState, settings: SiteSettings, walker: LatLon? = nil) -> Double? {
        guard let path = leg.path(state.activePath) else { return nil }
        let walker = walker ?? OverviewPlan.walkerPosition(leg: leg, state: state)
        var along = state.along_m
        let step = max(settings.compassRadius_m / 20, 1)
        while along <= path.length {
            let p = path.point(at: along)
            if Geo.distance(walker, p) > settings.compassRadius_m { return Geo.bearing(from: walker, to: p) }
            along += step
        }
        return nil
    }

    /// Icons on the ring. The anchors show at any distance, so the ring always says which way they
    /// lie (Mason, 9 Dec): saved places and the destination. Then the route's exit.
    /// `walker` is where the dot is drawn (`WalkerDot`); without it, the last fix.
    public static func icons(leg: RouteLeg, state: NavState, settings: SiteSettings, walker: LatLon? = nil) -> [RingIcon] {
        let walker = walker ?? OverviewPlan.walkerPosition(leg: leg, state: state)
        var icons: [RingIcon] = []
        for alt in leg.alternatives {
            if let place = alt.place {
                icons.append(RingIcon(kind: .place(symbol: place.symbol), bearing: Geo.bearing(from: walker, to: place.coordinate)))
            }
        }
        icons.append(RingIcon(kind: .destination, bearing: Geo.bearing(from: walker, to: leg.destination)))
        if let bearing = exitBearing(leg: leg, state: state, settings: settings, walker: walker) {
            let turn = previewTurn(leg: leg, state: state, settings: settings, walker: walker)?.point.turn ?? .straight
            icons.append(RingIcon(kind: .turn(turn), bearing: bearing))
        }
        return icons
    }

    /// The street already walked, behind the walker, for the inner ring (V3.3).
    public static func walked(leg: RouteLeg, state: NavState, settings: SiteSettings) -> [LatLon] {
        guard let path = leg.path(state.activePath) else { return [] }
        return path.slice(from: max(state.along_m - settings.compassRadius_m * 2, 0), to: state.along_m)
    }
}

/// Type words placed on the overview (V0.2), chosen so they don't crowd: larger areas first,
/// one word per `spacing` metres per kind, and only near the walk.
public enum AreaLabels {
    public struct Label: Sendable, Equatable {
        public var kind: AreaSet.Kind
        public var coordinate: LatLon
    }

    public static func pick(_ areas: AreaSet, near lines: [Polyline], within: Double, spacing: Double, perKind: Int) -> [Label] {
        var result: [Label] = []
        let ranked = areas.areas.filter { $0.ring.count >= 3 }.map { ($0, area(of: $0.ring)) }.sorted { $0.1 > $1.1 }
        for (a, _) in ranked {
            guard result.filter({ $0.kind == a.kind }).count < perKind else { continue }
            let c = centroid(a.ring)
            guard lines.contains(where: { $0.distance(to: c) <= within }),
                  !result.contains(where: { $0.kind == a.kind && Geo.distance($0.coordinate, c) < spacing }) else { continue }
            result.append(Label(kind: a.kind, coordinate: c))
        }
        return result
    }

    static func centroid(_ ring: [LatLon]) -> LatLon {
        LatLon(lat: ring.map(\.lat).reduce(0, +) / Double(ring.count), lon: ring.map(\.lon).reduce(0, +) / Double(ring.count))
    }

    /// Area in square metres (shoelace in a local flat frame).
    static func area(of ring: [LatLon]) -> Double {
        let o = ring[0], k = cos(o.lat * .pi / 180) * 111_320.0
        let pts = ring.map { ((($0.lon - o.lon) * k), ($0.lat - o.lat) * 110_540.0) }
        var sum = 0.0
        for (a, b) in zip(pts, pts.dropFirst() + [pts[0]]) { sum += a.0 * b.1 - b.0 * a.1 }
        return abs(sum) / 2
    }
}

/// The drag rule shared by every view change (spec T1).
public enum DragRule {
    /// Let go past this share of the way and the change completes.
    public static let completeAt = 2.0 / 3.0
    /// A flick faster than this (points per second, in the drag's direction) completes it too.
    public static let flickSpeed = 900.0

    public static func progress(translation: Double, distance: Double) -> Double {
        distance > 0 ? min(max(translation / distance, 0), 1) : 0
    }

    public static func completes(progress: Double, velocity: Double) -> Bool {
        progress > completeAt || velocity > flickSpeed
    }
}

/// Compass mode logs `heading` at most twice a second (build plan, Phase 4).
public struct HeadingLogGate: Sendable {
    public let interval_ms: Int64
    private var last: Int64?

    public init(interval_ms: Int64 = 500) { self.interval_ms = interval_ms }

    public mutating func allows(at ms: Int64) -> Bool {
        if let last, ms - last < interval_ms { return false }
        last = ms
        return true
    }
}
