import Foundation
import GeoKit
import SitePack

/// What the researcher sets up on the Simulate screen (spec S2–S3), turned into a replay.
public struct SimulationPlan: Sendable, Equatable {
    /// `main` or an alternative's id: the path the simulated walker takes.
    public var line: String
    /// Standard deviation of the GPS noise (spec S3 default: 5 m).
    public var noiseSD_m: Double
    public var faults: [Fault]
    public var seed: UInt64

    /// Faults placed at a decision point, numbered 1… along the chosen path.
    public enum Fault: Sendable, Equatable {
        /// Leave the route by `distance_m` at the point and come back.
        case leave(decisionPoint: Int, distance_m: Double)
        /// Stand still for `seconds` at the point, inside its zone.
        case stop(decisionPoint: Int, seconds: Double)
        /// No GPS for `seconds` from the point on.
        case dropGPS(decisionPoint: Int, seconds: Double)

        public var decisionPoint: Int {
            switch self {
            case .leave(let k, _), .stop(let k, _), .dropGPS(let k, _): k
            }
        }
    }

    public init(line: String = "main", noiseSD_m: Double = 5, faults: [Fault] = [], seed: UInt64 = 1) {
        self.line = line
        self.noiseSD_m = noiseSD_m
        self.faults = faults
        self.seed = seed
    }

    /// The replay for this plan on a leg, or nil if the line or a decision point doesn't exist.
    public func script(for leg: RouteLeg, settings: SiteSettings, startDate: Date) -> ReplayScript? {
        guard let path = leg.path(line) else { return nil }
        let points = leg.decisionPoints(onPath: line)
        var replayFaults: [ReplayScript.Fault] = []
        for fault in faults {
            guard (1 ... points.count).contains(fault.decisionPoint) else { return nil }
            let along = points[fault.decisionPoint - 1].along
            switch fault {
            case .leave(_, let distance):
                replayFaults.append(.detour(atAlong: along, distance_m: distance,
                                            side: Self.leaveSide(on: path, at: along, distance: distance, leg: leg)))
            case .stop(_, let seconds): replayFaults.append(.stop(atAlong: along, seconds: seconds))
            case .dropGPS(_, let seconds): replayFaults.append(.gpsDrop(atAlong: along, seconds: seconds))
            }
        }
        return ReplayScript(path: path, speed_mps: settings.walkingSpeed_mps, noiseSD_m: noiseSD_m, seed: seed,
                            faults: replayFaults, startDate: startDate)
    }

    /// The way to leave: straight on past the turn, left or right, whichever ends up farthest from
    /// every path of the leg. Decision points are turns, so one fixed side could walk down the
    /// route's next street or onto an alternative.
    static func leaveSide(on path: Polyline, at along: Double, distance: Double, leg: RouteLeg) -> ReplayScript.Side {
        let here = path.point(at: along), course = ReplayScript.course(on: path, at: along)
        let paths = leg.pathIDs.compactMap { leg.path($0) }
        func clearance(_ side: ReplayScript.Side) -> Double {
            let out = Geo.destination(from: here, bearing: course + side.turn, distance: distance)
            return paths.map { $0.distance(to: out) }.min() ?? 0
        }
        return [ReplayScript.Side.ahead, .left, .right].max { clearance($0) < clearance($1) } ?? .ahead
    }
}
