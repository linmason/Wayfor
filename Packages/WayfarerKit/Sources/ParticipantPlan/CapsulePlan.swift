import Foundation
import GeoKit
import NavEngine
import SitePack

/// Runs of upcoming turns whose bubbles overlap become one capsule-shaped magnifier (Mason, 3 Dec).
/// Stacked bubbles each magnified around their own centre can never agree: a corner shown in two
/// of them lands in two places, and one picture's route hides the other's. A capsule has one
/// centre and one zoom for the whole run, so its picture is one continuous view; and since the
/// turns are sequenced, they may read as one continuous affordance.
public enum CapsulePlan {
    public struct Point: Sendable, Equatable, Hashable {
        public var x: Double
        public var y: Double
        public init(x: Double, y: Double) { self.x = x; self.y = y }
        func distance(to p: Point) -> Double { hypot(p.x - x, p.y - y) }
    }

    /// An upcoming turn's image bubble on screen. Groups are given in walking order.
    public struct Member: Sendable, Equatable {
        public var id: String
        public var point: Point
        public var diameter: Double
        public init(id: String, point: Point, diameter: Double) { self.id = id; self.point = point; self.diameter = diameter }
    }

    /// One magnifier, in screen points.
    public struct Capsule: Sendable, Equatable {
        /// Its turns, in walking order.
        public var members: [String]
        /// Where the magnification is centred: the middle of its axis on the map.
        public var centre: Point
        /// How much it enlarges the map around `centre`.
        public var magnification: Double
        public var radius: Double
        /// Where each turn sits inside it: `centre + magnification × (on the map − centre)`.
        public var positions: [String: Point]
        /// Its axis, from the first turn to the last.
        public var start: Point
        public var end: Point

        public init(members: [String], centre: Point, magnification: Double, radius: Double, positions: [String: Point],
                    start: Point, end: Point) {
            self.members = members
            self.centre = centre
            self.magnification = magnification
            self.radius = radius
            self.positions = positions
            self.start = start
            self.end = end
        }
    }

    /// Turns whose bubbles touch, rings included, joined into groups of two or more, each in
    /// walking order. `members` must be in walking order.
    public static func groups(_ members: [Member], ring: Double) -> [[Member]] {
        var parent = Array(members.indices)
        func root(_ i: Int) -> Int { parent[i] == i ? i : root(parent[i]) }
        for i in members.indices {
            for j in members.indices where j > i {
                let reach = (members[i].diameter + members[j].diameter) / 2 + 2 * ring
                if members[i].point.distance(to: members[j].point) < reach { parent[root(j)] = root(i) }
            }
        }
        let grouped = Dictionary(grouping: members.indices, by: root)
        return grouped.values.filter { $0.count > 1 }.map { $0.sorted().map { members[$0] } }.sorted { a, b in
            members.firstIndex(of: a[0])! < members.firstIndex(of: b[0])!
        }
    }

    /// The capsule for a group: the first turn's zoom, so the nearest turn looks as its own bubble
    /// would, unless that makes the capsule longer than `maxLength`; never less than the map's.
    /// `mapScale` gives the map's points per metre at a screen point; a bubble shows `span_m`
    /// metres of ground across its diameter.
    public static func capsule(_ group: [Member], mapScale: (Point) -> Double?, span_m: Double, maxLength: Double) -> Capsule? {
        guard group.count > 1, let first = group.first, let last = group.last else { return nil }
        let r0 = first.diameter / 2
        let centre = Point(x: (first.point.x + last.point.x) / 2, y: (first.point.y + last.point.y) / 2)
        guard let k = mapScale(centre), k > 0 else { return nil }
        let own = first.diameter / span_m / k
        let length = first.point.distance(to: last.point)
        let cap = length > 0 ? (maxLength - 2 * r0) / length : own
        let m = max(1, min(own, cap))
        var positions: [String: Point] = [:]
        for member in group {
            positions[member.id] = Point(x: centre.x + m * (member.point.x - centre.x), y: centre.y + m * (member.point.y - centre.y))
        }
        let start = positions[first.id]!, end = positions[last.id]!
        // Turns off the axis still sit well inside.
        let offAxis = group.map { distance(positions[$0.id]!, toSegment: start, end) }.max() ?? 0
        let radius = max(r0, offAxis + r0 * 0.6)
        return Capsule(members: group.map(\.id), centre: centre, magnification: m, radius: radius,
                       positions: positions, start: start, end: end)
    }

    /// Circles covering a capsule, for keeping pills off it: one at each turn, and fillers along
    /// the axis between them.
    public static func discs(_ capsule: Capsule) -> [(id: String?, disc: PillPlacement.Disc)] {
        var result: [(id: String?, disc: PillPlacement.Disc)] = capsule.members.map { id in
            let p = capsule.positions[id]!
            return (id, PillPlacement.Disc(x: p.x, y: p.y, r: capsule.radius))
        }
        let length = capsule.start.distance(to: capsule.end)
        let steps = Int(length / max(capsule.radius / 2, 1))
        if steps > 1 {
            for i in 1 ..< steps {
                let f = Double(i) / Double(steps)
                result.append((nil, PillPlacement.Disc(x: capsule.start.x + (capsule.end.x - capsule.start.x) * f,
                                                       y: capsule.start.y + (capsule.end.y - capsule.start.y) * f, r: capsule.radius)))
            }
        }
        return result
    }

    public static func distance(_ p: Point, toSegment a: Point, _ b: Point) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let l2 = dx * dx + dy * dy
        guard l2 > 0 else { return p.distance(to: a) }
        let t = min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / l2, 0), 1)
        return p.distance(to: Point(x: a.x + t * dx, y: a.y + t * dy))
    }

    // MARK: Rendering

    /// What a capsule's picture needs, fixed when the overview reframes. `key` names the capsule
    /// (its leg, path, stage and turns); the camera can differ a little from one reframe to the
    /// next (the walker has moved on), and a picture made for one is reused for another while it
    /// still covers it sharply (`reusable(for:)`), so a capsule fetched ahead is used when its
    /// stage comes.
    public struct Render: Sendable, Hashable, Codable {
        public var key: String
        public var leg: String
        public var path: String
        public var members: [String]
        /// The ground at the capsule's centre, which the camera looks at.
        public var centre: LatLon
        public var bearing: Double
        public var pitch: Double
        /// Points per metre at the centre, as the capsule shows it.
        public var scale: Double
        /// The picture's size in points: the capsule's box with a margin.
        public var width: Double
        public var height: Double
        /// The capsule's radius in points; the margin beyond it is slack for reuse.
        public var radius: Double

        /// Whether a picture made for this render serves `wanted` too: the same capsule seen from
        /// the same way, about as sharp (within 15%), and still covering it with its margin.
        public func reusable(for wanted: Render) -> Bool {
            guard key == wanted.key, abs(Geo.signedAngle(from: bearing, to: wanted.bearing)) < 2, abs(pitch - wanted.pitch) < 1,
                  scale > 0, wanted.scale > 0 else { return false }
            let s = wanted.scale / scale
            guard s > 1 / 1.15, s < 1.15 else { return false }
            // How far apart the two centres are, in the wanted capsule's points.
            let offset = Geo.distance(centre, wanted.centre) * wanted.scale
            let slack = wanted.radius * (Render.margin - 1)
            return width / 2 * s >= wanted.width / 2 - slack + offset && height / 2 * s >= wanted.height / 2 - slack + offset
        }

        /// The margin around the capsule's box, in radii.
        static let margin = 1.4
    }

    /// The render for a capsule, given the ground at its centre and the overview's stage camera.
    public static func render(_ capsule: Capsule, leg: RouteLeg, state: NavState, centre: LatLon, mapScale: Double,
                              stage: OverviewStage, settings: SiteSettings) -> Render {
        let xs = [capsule.start.x, capsule.end.x], ys = [capsule.start.y, capsule.end.y]
        let margin = capsule.radius * Render.margin
        let width = ((xs.max()! - xs.min()!) + 2 * margin).rounded(), height = ((ys.max()! - ys.min()!) + 2 * margin).rounded()
        let key = [leg.key, state.activePath, stage.anchorName, capsule.members.joined(separator: "+")].joined(separator: "|")
        return Render(key: key, leg: leg.key, path: state.activePath, members: capsule.members, centre: centre,
                      bearing: stage.bearing, pitch: settings.overviewPitch_deg, scale: mapScale * capsule.magnification,
                      width: width, height: height, radius: capsule.radius)
    }

    /// The image spec the junction renderers draw a capsule's picture from, `pixelScale` pixels
    /// per point: the stage camera at the scale the capsule shows, and the route across it with
    /// any alternative leaving at one of its turns.
    public static func imageSpec(_ render: Render, leg: RouteLeg, settings: SiteSettings, pixelScale: Double) -> JunctionImageSpec? {
        let points = leg.decisionPoints(onPath: render.path).filter { render.members.contains($0.point.name) }
        guard let path = leg.path(render.path), let first = points.first, let last = points.last else { return nil }
        let heightPx = render.height * pixelScale
        // Mapbox's camera stands 1.5 view-heights from the centre (its 36.87° field of view), and
        // `scale` is by area, so it counts the tilt's foreshortening once: √cos(pitch).
        let distance = 1.5 * heightPx * sqrt(cos(render.pitch * .pi / 180)) / (render.scale * pixelScale)
        let limit = distance * sin(render.pitch * .pi / 180) * 0.9
        let middle = path.project(render.centre, within: first.along ... last.along)?.along ?? (first.along + last.along) / 2
        func inFront(_ line: [LatLon]) -> [LatLon] {
            JunctionImagePlan.cutBehind(line, center: render.centre, heading: render.bearing, limit: limit)
        }
        let arms = render.path == "main" ? points.flatMap { JunctionImagePlan.arms(at: $0.point, leg: leg, settings: settings) } : []
        return JunctionImageSpec(
            routeLeg: leg.key, decisionPoint: first.point, key: render.key, junction: "\(leg.key)-\(first.point.name)",
            variants: [.bubble], center: render.centre, heading: render.bearing, distance_m: distance, pitch_deg: render.pitch,
            size_px: Int(heightPx),
            approach: inFront(path.slice(from: first.along - settings.overlayArm_m, to: middle).reversed()).reversed(),
            exit: inFront(path.slice(from: middle, to: last.along + settings.overlayArm_m)),
            arms: arms.map { JunctionImageSpec.Arm(id: $0.id, points: inFront($0.points), extraMinutes: $0.extraMinutes) })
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

    /// The engine's state just after the walker reaches the next turn, before it counts as passed:
    /// the turn has left the overview and the next one has grown, but the camera hasn't moved.
    /// Nil once it has been reached.
    public static func reachingNext(leg: RouteLeg, state: NavState) -> NavState? {
        guard let next = nextToPass(leg: leg, state: state),
              OverviewPlan.upcoming(leg: leg, state: state).first?.point.name == next.point.name else { return nil }
        var later = state
        // Just past `OverviewPlan.upcoming`'s one-metre allowance.
        later.along_m = next.along + 2
        return later
    }

    /// The engine's state as it will be just after the walker passes the next decision point:
    /// enough to lay out the next stage's overview and fetch its capsules early. Nil at the last.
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
