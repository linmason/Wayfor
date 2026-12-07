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
    }

    /// Areas within `range` metres as arcs by bearing; overlapping arcs of a kind are merged.
    /// An area the walker is inside fills the whole ring.
    public static func arcs(areas: AreaSet, walker: LatLon, range: Double) -> [Arc] {
        var byKind: [AreaSet.Kind: [(Double, Double)]] = [:]
        for area in areas.areas where area.ring.count >= 3 {
            let near = area.ring.filter { Geo.distance(walker, $0) <= range }
            guard !near.isEmpty || area.contains(walker) else { continue }
            if area.contains(walker) {
                byKind[area.kind, default: []].append((0, 360))
                continue
            }
            let bearings = area.ring.map { Geo.bearing(from: walker, to: $0) }
            byKind[area.kind, default: []] += split(span(of: bearings))
        }
        var result: [Arc] = []
        for kind in AreaSet.Kind.allCases {
            guard let pieces = byKind[kind] else { continue }
            result += merge(pieces).map { piece in
                // A full ring keeps its 360; anything else wraps into [0, 360).
                let full = piece.0 == 0 && piece.1 >= 360
                return Arc(kind: kind, start: piece.0, end: full ? 360 : piece.1.truncatingRemainder(dividingBy: 360))
            }
        }
        return result
    }

    /// The smallest arc that covers every bearing: the complement of the largest gap.
    static func span(of bearings: [Double]) -> (Double, Double) {
        let sorted = bearings.map(Geo.normalizedDegrees).sorted()
        guard sorted.count > 1 else { return (sorted.first ?? 0, sorted.first ?? 0) }
        var gap = 360 - sorted.last! + sorted.first!, start = sorted.first!, end = sorted.last!
        for (a, b) in zip(sorted, sorted.dropFirst()) where b - a > gap {
            gap = b - a
            start = b
            end = a
        }
        return (start, end)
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
    /// The ring is then that turn's bubble: it shows the turn's picture (V3.2) and becomes its strip (T3).
    public static func ringTurn(leg: RouteLeg, state: NavState, settings: SiteSettings, walker: LatLon? = nil) -> DecisionPoint? {
        guard let next = OverviewPlan.upcoming(leg: leg, state: state).first else { return nil }
        let walker = walker ?? OverviewPlan.walkerPosition(leg: leg, state: state)
        return Geo.distance(walker, next.point.coordinate) <= settings.compassRadius_m ? next.point : nil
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

    /// Icons on the ring: saved places and the destination within range, and the route's exit.
    /// `walker` is where the dot is drawn (`WalkerDot`); without it, the last fix.
    public static func icons(leg: RouteLeg, state: NavState, settings: SiteSettings, walker: LatLon? = nil) -> [RingIcon] {
        let walker = walker ?? OverviewPlan.walkerPosition(leg: leg, state: state)
        var icons: [RingIcon] = []
        for alt in leg.alternatives {
            if let place = alt.place, Geo.distance(walker, place.coordinate) <= settings.compassArcRange_m {
                icons.append(RingIcon(kind: .place(symbol: place.symbol), bearing: Geo.bearing(from: walker, to: place.coordinate)))
            }
        }
        if Geo.distance(walker, leg.destination) <= settings.compassArcRange_m {
            icons.append(RingIcon(kind: .destination, bearing: Geo.bearing(from: walker, to: leg.destination)))
        }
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
