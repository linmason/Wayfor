import Foundation
import GeoKit

/// Parks, water and busy areas read once from the base map at import, kept with the site as
/// `areas.json` (spec B2). Compass arcs and the validation report both read them.
public struct AreaSet: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case park, water, busy
    }

    public struct Area: Codable, Sendable, Equatable {
        public var kind: Kind
        /// The outer ring, closed or not. Holes are left out: arcs only need the outline.
        public var ring: [LatLon]

        public init(kind: Kind, ring: [LatLon]) {
            self.kind = kind
            self.ring = ring
        }

        /// Distance from a line, 0 where the line enters the area.
        public func distance(to line: Polyline) -> Double {
            guard ring.count >= 3, !line.points.isEmpty else { return .infinity }
            if line.points.contains(where: contains) { return 0 }
            // A line can cross an area without a vertex inside it.
            let edges = zip(ring, ring.dropFirst() + [ring[0]])
            for (a, b) in zip(line.points, line.points.dropFirst()) where edges.contains(where: { Self.cross(a, b, $0.0, $0.1) }) {
                return 0
            }
            let outline = Polyline(ring + [ring[0]])
            let fromLine = line.points.map { outline.distance(to: $0) }.min() ?? .infinity
            let fromRing = ring.map { line.distance(to: $0) }.min() ?? .infinity
            return min(fromLine, fromRing)
        }

        /// Whether segments p1–p2 and q1–q2 cross, in a flat frame.
        static func cross(_ p1: LatLon, _ p2: LatLon, _ q1: LatLon, _ q2: LatLon) -> Bool {
            func side(_ a: LatLon, _ b: LatLon, _ c: LatLon) -> Double {
                (b.lon - a.lon) * (c.lat - a.lat) - (b.lat - a.lat) * (c.lon - a.lon)
            }
            let d1 = side(q1, q2, p1), d2 = side(q1, q2, p2), d3 = side(p1, p2, q1), d4 = side(p1, p2, q2)
            return (d1 > 0) != (d2 > 0) && (d3 > 0) != (d4 > 0)
        }

        /// Even–odd point-in-polygon test, in a flat frame (fine at street scale).
        public func contains(_ p: LatLon) -> Bool {
            var inside = false
            var j = ring.count - 1
            for i in ring.indices {
                let a = ring[i], b = ring[j]
                if (a.lat > p.lat) != (b.lat > p.lat),
                   p.lon < (b.lon - a.lon) * (p.lat - a.lat) / (b.lat - a.lat) + a.lon {
                    inside.toggle()
                }
                j = i
            }
            return inside
        }
    }

    /// The pack the areas were read for.
    public var packSHA256: String
    public var areas: [Area]

    public init(packSHA256: String, areas: [Area]) {
        self.packSHA256 = packSHA256
        self.areas = areas
    }

    /// How many areas of each kind lie within `distance` of a line: the validation report's
    /// "base-map areas near each alternative".
    public func near(_ line: Polyline, within distance: Double) -> [Kind: Int] {
        var counts: [Kind: Int] = [:]
        for area in areas where area.distance(to: line) <= distance {
            counts[area.kind, default: 0] += 1
        }
        return counts
    }

    /// One line for the report, e.g. "park 2, water 1".
    public static func describe(_ counts: [Kind: Int]) -> String {
        let parts = Kind.allCases.compactMap { kind in counts[kind].map { "\(kind.rawValue) \($0)" } }
        return parts.isEmpty ? "none" : parts.joined(separator: ", ")
    }
}
