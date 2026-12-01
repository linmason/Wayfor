import Foundation
import GeoKit

/// Which way the overview camera faces at a stage of the walk (V1.1): from the last decision point
/// passed (or the start) towards the destination. It only changes when a point is passed or the
/// path switches, so it is known in advance, and the overview bubbles can be rendered at import
/// looking the same way as the map around them.
public struct OverviewStage: Sendable, Equatable {
    /// `start`, or the name of the decision point passed last.
    public var anchorName: String
    public var anchor: LatLon
    public var bearing: Double
}

extension RouteLeg {
    /// The stage once `passed` of the decision points on path `id` are behind the walker.
    public func overviewStage(onPath id: String, passed: Int) -> OverviewStage {
        let points = decisionPoints(onPath: id)
        let path = path(id) ?? main
        let count = min(max(passed, 0), points.count)
        let name = count == 0 ? "start" : points[count - 1].point.name
        let anchor = count == 0 ? (path.start ?? destination) : points[count - 1].point.coordinate
        let along = count == 0 ? 0 : points[count - 1].along
        // Right next to the destination (a loop back to its start), face along the path instead.
        let bearing = Geo.distance(anchor, destination) > 30 ? Geo.bearing(from: anchor, to: destination) : path.bearing(at: along)
        return OverviewStage(anchorName: name, anchor: anchor, bearing: bearing)
    }

    /// How many of the decision points on path `id` are in `passed`.
    public func passedCount(onPath id: String, passed: [String]) -> Int {
        let names = Set(passed)
        return decisionPoints(onPath: id).filter { names.contains($0.point.name) }.count
    }
}
