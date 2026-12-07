import Foundation
import GeoKit

/// Which way a route leg is walked.
public enum LegDirection: String, Sendable, Codable {
    case out, back, loop
}

public enum Turn: String, Sendable, Codable {
    case left, right, straight
}

/// A decision point on one route leg, with everything derived for it (docs/site-pack-format.md §4).
public struct DecisionPoint: Sendable, Equatable {
    /// The leg's own name: `DP1…` on the main route, `alt-park-DP1…` on an alternative.
    public var name: String
    /// The waypoint's name in the GPX file.
    public var sourceName: String
    /// `main` or the alternative's line name, e.g. `alt-park`.
    public var line: String
    public var coordinate: LatLon
    /// Metres along its own line (the main route, or the alternative's own track).
    public var along: Double
    public var approachBearing: Double
    /// The compass arrow aims here.
    public var exitBearing: Double
    /// Exit minus approach bearing, in (−180, 180].
    public var turnAngle: Double
    public var turn: Turn

    /// The destination's name as a turn (`RouteLeg.destinationPoint`).
    public static let destinationName = "destination"

    /// Whether this is the destination, which the participant's views and pictures treat as the
    /// route's last turn (Mason, 6 Dec). The engine never passes it: it arrives.
    public var isDestination: Bool { name == Self.destinationName }
}

public struct Place: Sendable, Equatable {
    public var name: String
    public var symbol: String?
    public var coordinate: LatLon
}

/// A planted alternative: its own track, and the whole path a walker takes when they choose it.
public struct Alternative: Sendable, Equatable {
    /// The line name, as it appears in logs: `alt-park`.
    public var id: String
    /// `park`, `water`, `quiet` or `other`.
    public var type: String?
    /// The alternative's own track, from where it leaves the main route to where it rejoins.
    public var line: Polyline
    /// Where it leaves and rejoins, in metres along the main route.
    public var branchAlong: Double
    public var rejoinAlong: Double
    /// Main route before the branch, then this track, then main route after the rejoin.
    public var path: Polyline
    /// Where this track starts and ends on `path`.
    public var sectionStart: Double
    public var sectionEnd: Double
    public var extraMetres: Double
    public var extraMinutes: Int
    /// The alternative's decision points, in walking order.
    public var decisionPoints: [DecisionPoint]
    /// Where its bubble goes: its first decision point, or its point farthest from the main route.
    public var bubble: LatLon
    public var place: Place?
}

/// One walkable route leg (`practice`, `A-out`, `A-back`, `B-out`, `B-back`), ready for the engine.
public struct RouteLeg: Sendable, Equatable {
    /// `practice`, `A-out`, …: the key for images, overrides and the validation report.
    public var key: String
    /// `practice`, `A` or `B`.
    public var route: String
    public var direction: LegDirection
    public var main: Polyline
    public var decisionPoints: [DecisionPoint]
    public var alternatives: [Alternative]
    public var destination: LatLon
    /// The destination as the route's last turn, for its bubble, strip, preview and pictures
    /// (Mason, 6 Dec): at the destination, approached along the end of the main route and going
    /// straight on. It is not in `decisionPoints`, which the engine passes.
    public var destinationPoint: DecisionPoint
    public var foils: [GPXDocument.Waypoint]

    public func alternative(_ id: String) -> Alternative? {
        alternatives.first { $0.id == id }
    }

    /// The path for a line: `main`, or an alternative's whole path.
    public func path(_ id: String) -> Polyline? {
        id == "main" ? main : alternative(id)?.path
    }

    public var pathIDs: [String] { ["main"] + alternatives.map(\.id) }

    /// The destination on a path, at the path's end: every path ends on the main route's last stretch.
    public func destination(onPath id: String) -> (point: DecisionPoint, along: Double) {
        (destinationPoint, path(id)?.length ?? main.length)
    }

    /// Decision points on a path, in walking order, with their position along that path.
    public func decisionPoints(onPath id: String) -> [(point: DecisionPoint, along: Double)] {
        guard id != "main", let alt = alternative(id) else {
            return decisionPoints.map { ($0, $0.along) }
        }
        var result: [(DecisionPoint, Double)] = []
        for dp in decisionPoints where dp.along <= alt.branchAlong {
            result.append((dp, dp.along))
        }
        for dp in alt.decisionPoints {
            result.append((dp, alt.sectionStart + dp.along))
        }
        for dp in decisionPoints where dp.along >= alt.rejoinAlong {
            result.append((dp, alt.sectionEnd + (dp.along - alt.rejoinAlong)))
        }
        return result.sorted { $0.1 < $1.1 }
    }

    /// The line name at a position on a path: the alternative's name inside its own section,
    /// otherwise `main`.
    public func lineName(onPath id: String, at along: Double) -> String {
        guard let alt = alternative(id), along > alt.sectionStart, along < alt.sectionEnd else { return "main" }
        return alt.id
    }
}

// MARK: Building legs

/// Builds a route leg from parsed tracks and waypoints. Validation runs separately and decides
/// whether the result may be used; this only derives values, skipping anything that can't be.
public enum RouteLegBuilder {
    public struct Input: Sendable {
        public var key: String
        public var route: String
        public var direction: LegDirection
        public var main: [LatLon]
        public var alternatives: [GPXDocument.Track]
        public var decisions: [GPXDocument.Waypoint]
        public var destination: LatLon
        public var foils: [GPXDocument.Waypoint]
        public var places: [GPXDocument.Waypoint]

        public init(key: String, route: String, direction: LegDirection, main: [LatLon],
                    alternatives: [GPXDocument.Track], decisions: [GPXDocument.Waypoint], destination: LatLon,
                    foils: [GPXDocument.Waypoint] = [], places: [GPXDocument.Waypoint] = []) {
            self.key = key
            self.route = route
            self.direction = direction
            self.main = main
            self.alternatives = alternatives
            self.decisions = decisions
            self.destination = destination
            self.foils = foils
            self.places = places
        }
    }

    /// Problems found while deriving, reported by the validator.
    public enum Problem: Sendable, Equatable {
        case alternativeDoesNotBranch(id: String, distance: Double)
        case alternativeDoesNotRejoin(id: String, distance: Double)
        case decisionTooFar(name: String, distance: Double)
        case alternativeHasNoDecision(id: String)
        case placeUnattached(name: String)
    }

    public static func build(_ input: Input, settings: SiteSettings) -> (leg: RouteLeg, problems: [Problem]) {
        let main = Polyline(input.main)
        var problems: [Problem] = []

        // Alternatives: where each leaves and rejoins the main route.
        struct AltGeometry { var track: GPXDocument.Track; var line: Polyline; var branch: Double; var rejoin: Double }
        var geometries: [AltGeometry] = []
        // Alternatives that don't fit are dropped, but their decision points are still on a line:
        // reporting those as far from any route would only repeat the alternative's own problem.
        var dropped: [Polyline] = []
        for track in input.alternatives {
            let line = Polyline(track.points)
            guard let first = line.start, let last = line.end,
                  let branch = main.project(first), let rejoin = main.project(last) else { continue }
            if branch.distance > settings.snap_m {
                problems.append(.alternativeDoesNotBranch(id: track.name, distance: branch.distance))
                dropped.append(line)
                continue
            }
            // The rejoin must lie after the branch.
            let after = main.project(last, within: branch.along ... main.length)
            guard let after, after.distance <= settings.snap_m, after.along > branch.along else {
                problems.append(.alternativeDoesNotRejoin(id: track.name, distance: max(rejoin.distance, after?.distance ?? rejoin.distance)))
                dropped.append(line)
                continue
            }
            geometries.append(AltGeometry(track: track, line: line, branch: branch.along, rejoin: after.along))
        }

        // Decision points: each belongs to the nearest line. Ties go to the main route, so a
        // junction where an alternative leaves stays on the main route.
        var mainDPs: [(GPXDocument.Waypoint, Double)] = []
        var altDPs: [Int: [(GPXDocument.Waypoint, Double)]] = [:]
        for w in input.decisions {
            let onMain = main.project(w.coordinate)
            var best: (index: Int?, distance: Double, along: Double) = (nil, onMain?.distance ?? .infinity, onMain?.along ?? 0)
            for (i, g) in geometries.enumerated() {
                if let p = g.line.project(w.coordinate), p.distance < best.distance {
                    best = (i, p.distance, p.along)
                }
            }
            guard best.distance <= settings.snap_m else {
                if !dropped.contains(where: { $0.distance(to: w.coordinate) <= settings.snap_m }) {
                    problems.append(.decisionTooFar(name: w.name, distance: best.distance))
                }
                continue
            }
            if let i = best.index {
                altDPs[i, default: []].append((w, best.along))
            } else {
                mainDPs.append((w, best.along))
            }
        }
        mainDPs.sort { $0.1 < $1.1 }

        let decisionPoints = mainDPs.enumerated().map { n, item in
            makeDecisionPoint(name: "DP\(n + 1)", waypoint: item.0, line: "main", along: item.1,
                              lineAlong: item.1, path: main, settings: settings)
        }

        // Alternatives with their whole path, minutes, bubble and place.
        var places = input.places
        var alternatives: [Alternative] = []
        for (i, g) in geometries.enumerated() {
            let prefix = main.slice(from: 0, to: g.branch)
            let suffix = main.slice(from: g.rejoin, to: main.length)
            let path = Polyline(prefix + g.line.points + suffix)
            let sectionStart = Polyline(prefix + [g.line.points[0]]).length
            let sectionEnd = sectionStart + g.line.length
            let extra = g.line.length - (g.rejoin - g.branch)
            let extraMinutes = Int((max(extra, 0) / settings.walkingSpeed_mps / 60).rounded(.up))

            let dps = (altDPs[i] ?? []).sorted { $0.1 < $1.1 }.enumerated().map { n, item in
                makeDecisionPoint(name: "\(g.track.name)-DP\(n + 1)", waypoint: item.0, line: g.track.name,
                                  along: item.1, lineAlong: sectionStart + item.1, path: path, settings: settings)
            }
            if dps.isEmpty { problems.append(.alternativeHasNoDecision(id: g.track.name)) }
            let bubble = dps.first?.coordinate ?? g.line.points.max { main.distance(to: $0) < main.distance(to: $1) } ?? g.line.points[0]

            // The nearest unattached place within reach.
            var place: Place?
            if let (index, w) = places.enumerated()
                .map({ ($0.offset, $0.element) })
                .filter({ g.line.distance(to: $0.1.coordinate) <= settings.savedPlaceAttach_m })
                .min(by: { g.line.distance(to: $0.1.coordinate) < g.line.distance(to: $1.1.coordinate) }) {
                place = Place(name: w.name, symbol: w.sym, coordinate: w.coordinate)
                places.remove(at: index)
            }

            alternatives.append(Alternative(
                id: g.track.name, type: g.track.type, line: g.line, branchAlong: g.branch, rejoinAlong: g.rejoin,
                path: path, sectionStart: sectionStart, sectionEnd: sectionEnd, extraMetres: extra,
                extraMinutes: extraMinutes, decisionPoints: dps, bubble: bubble, place: place))
        }
        for w in places { problems.append(.placeUnattached(name: w.name)) }

        let approach = main.bearing(arrivingAt: main.length, over: settings.exitLookahead_m)
        let destinationPoint = DecisionPoint(
            name: DecisionPoint.destinationName, sourceName: DecisionPoint.destinationName, line: "main",
            coordinate: input.destination, along: main.length, approachBearing: approach, exitBearing: approach, turnAngle: 0, turn: .straight)
        let leg = RouteLeg(key: input.key, route: input.route, direction: input.direction, main: main,
                           decisionPoints: decisionPoints, alternatives: alternatives,
                           destination: input.destination, destinationPoint: destinationPoint, foils: input.foils)
        return (leg, problems)
    }

    /// Approach and exit bearings come from the path the walker is on, so the approach to an
    /// alternative's first decision point can start on the main route.
    static func makeDecisionPoint(name: String, waypoint: GPXDocument.Waypoint, line: String, along: Double,
                                  lineAlong: Double, path: Polyline, settings: SiteSettings) -> DecisionPoint {
        let approach = path.bearing(arrivingAt: lineAlong, over: settings.exitLookahead_m)
        let exit = path.bearing(leaving: lineAlong, over: settings.exitLookahead_m)
        let angle = Geo.signedAngle(from: approach, to: exit)
        let turn: Turn = abs(angle) <= settings.turnAngle_deg ? .straight : (angle < 0 ? .left : .right)
        return DecisionPoint(name: name, sourceName: waypoint.name, line: line, coordinate: waypoint.coordinate,
                             along: along, approachBearing: approach, exitBearing: exit, turnAngle: angle, turn: turn)
    }
}
