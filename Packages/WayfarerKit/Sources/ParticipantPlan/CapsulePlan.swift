import Foundation
import GeoKit
import NavEngine
import SitePack

/// Runs of upcoming turns whose windows overlap become one capsule (Mason, 3–4 Dec): a stadium from
/// the first turn to the last, one clean outline instead of circles cutting into each other. The
/// windows show the overview's imagery at 1× (`StageImagery` in the app), so a capsule is just a
/// bigger window onto the same picture, continuous with the map around it.
public enum CapsulePlan {
    public struct Point: Sendable, Equatable, Hashable {
        public var x: Double
        public var y: Double
        public init(x: Double, y: Double) { self.x = x; self.y = y }
        func distance(to p: Point) -> Double { hypot(p.x - x, p.y - y) }
    }

    /// An upcoming turn's window on screen. Groups are given in walking order.
    public struct Member: Sendable, Equatable {
        public var id: String
        public var point: Point
        public var diameter: Double
        public init(id: String, point: Point, diameter: Double) { self.id = id; self.point = point; self.diameter = diameter }
    }

    /// One capsule, in screen points.
    public struct Capsule: Sendable, Equatable {
        /// Its turns, in walking order.
        public var members: [String]
        public var radius: Double
        /// Its axis, from the first turn to the last.
        public var start: Point
        public var end: Point

        public init(members: [String], radius: Double, start: Point, end: Point) {
            self.members = members
            self.radius = radius
            self.start = start
            self.end = end
        }
    }

    /// Turns whose windows touch, rings included, joined into groups of two or more, each in
    /// walking order. A capsule is wider than its turns' circles between them, so a window that
    /// touches the capsule joins it too, until none does. `members` must be in walking order.
    public static func groups(_ members: [Member], ring: Double) -> [[Member]] {
        var parent = Array(members.indices)
        func root(_ i: Int) -> Int { parent[i] == i ? i : root(parent[i]) }
        for i in members.indices {
            for j in members.indices where j > i {
                let reach = (members[i].diameter + members[j].diameter) / 2 + 2 * ring
                if members[i].point.distance(to: members[j].point) < reach { parent[root(j)] = root(i) }
            }
        }
        var joined = true
        while joined {
            joined = false
            for group in Dictionary(grouping: members.indices, by: root).values where group.count > 1 {
                guard let capsule = capsule(group.sorted().map { members[$0] }) else { continue }
                for j in members.indices where root(j) != root(group[0]) {
                    let reach = capsule.radius + members[j].diameter / 2 + 2 * ring
                    if distance(members[j].point, toSegment: capsule.start, capsule.end) < reach {
                        parent[root(j)] = root(group[0])
                        joined = true
                    }
                }
                if joined { break }
            }
        }
        let grouped = Dictionary(grouping: members.indices, by: root)
        return grouped.values.filter { $0.count > 1 }.map { $0.sorted().map { members[$0] } }.sorted { a, b in
            members.firstIndex(of: a[0])! < members.firstIndex(of: b[0])!
        }
    }

    /// The capsule for a group: from its first turn to its last, as wide as the first turn's
    /// window, and wider if a turn between them sits off the axis.
    public static func capsule(_ group: [Member]) -> Capsule? {
        guard group.count > 1, let first = group.first, let last = group.last else { return nil }
        let r0 = first.diameter / 2
        let offAxis = group.map { distance($0.point, toSegment: first.point, last.point) }.max() ?? 0
        return Capsule(members: group.map(\.id), radius: max(r0, offAxis + r0 * 0.6), start: first.point, end: last.point)
    }

    /// Circles covering a capsule, for keeping pills and words off it, spaced along its axis.
    public static func discs(_ capsule: Capsule) -> [PillPlacement.Disc] {
        let length = capsule.start.distance(to: capsule.end)
        let steps = max(1, Int((length / max(capsule.radius / 2, 1)).rounded(.up)))
        return (0 ... steps).map { i in
            let f = Double(i) / Double(steps)
            return PillPlacement.Disc(x: capsule.start.x + (capsule.end.x - capsule.start.x) * f,
                                      y: capsule.start.y + (capsule.end.y - capsule.start.y) * f, r: capsule.radius)
        }
    }

    public static func distance(_ p: Point, toSegment a: Point, _ b: Point) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let l2 = dx * dx + dy * dy
        guard l2 > 0 else { return p.distance(to: a) }
        let t = min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / l2, 0), 1)
        return p.distance(to: Point(x: a.x + t * dx, y: a.y + t * dy))
    }

    // MARK: Looking ahead

    /// The turn the engine will count as passed next: the first on the path after the last one
    /// passed. The walker may already have reached it (it has left the overview) or not.
    static func nextToPass(leg: RouteLeg, state: NavState) -> (point: DecisionPoint, along: Double)? {
        let points = leg.decisionPoints(onPath: state.activePath)
        let passed = Set(state.passed)
        let last = points.lastIndex { passed.contains($0.point.name) } ?? -1
        return points.indices.first { $0 > last && !passed.contains(points[$0].point.name) }.map { points[$0] }
    }

    /// The engine's state as it will be just after the walker passes the next decision point:
    /// enough to frame the next stage and fetch its imagery early. Nil at the last.
    public static func nextStage(leg: RouteLeg, state: NavState) -> NavState? {
        guard let next = nextToPass(leg: leg, state: state), let path = leg.path(state.activePath),
              leg.decisionPoints(onPath: state.activePath).last?.point.name != next.point.name else { return nil }
        var later = state
        later.passed.append(next.point.name)
        later.along_m = max(state.along_m, next.along)
        later.alternativeMinutes = state.alternativeMinutes.filter { id, _ in
            (leg.alternative(id)?.branchAlong ?? 0) > next.along
        }
        let here = path.point(at: later.along_m)
        if var fix = state.lastFix {
            fix.lat = here.lat
            fix.lon = here.lon
            later.lastFix = fix
        }
        return later
    }
}
