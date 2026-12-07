import Foundation
import GeoKit
import NavEngine
import SitePack

/// The participant's three views and how they change (spec §4.5, T4).
public enum ParticipantView: String, Sendable, Equatable, CaseIterable {
    case overview
    case nextTurns = "next_turns"
    case compass
}

/// How a view change was made, as the `view` event logs it.
public enum ViewChange: String, Sendable, Equatable {
    case tap, back, swipe, pull
}

/// One bubble on the overview (spec V1.3).
public struct Bubble: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        case decision(Turn)
        case alternative(type: String?, extraMinutes: Int)
        case destination
        case place(symbol: String?)
    }

    /// The decision point's name, the alternative's id, `destination` or `place-<name>`.
    public var id: String
    public var kind: Kind
    public var coordinate: LatLon
    /// Diameter in points.
    public var diameter: Double
    /// Whether it is a window onto the overview's imagery (the next four turns, the destination
    /// among them, and the alternatives); false for a solid bubble.
    public var window: Bool
    /// Minutes to reach it. Nil on alternatives, which cost extra minutes instead.
    public var minutes: Int?
    /// Whether it carries a pill: the next turn (or the destination, once it is next), with its
    /// arrow or flag and minutes, and each alternative, with its extra minutes. Other bubbles have none, so the overview stays uncluttered (Mason,
    /// 6 Dec); the next turns view shows every turn's minutes.
    public var pill: Bool
    /// VoiceOver label: no metres, street or place names (V0.1, V0.4).
    public var accessibilityLabel: String

    public init(id: String, kind: Kind, coordinate: LatLon, diameter: Double, window: Bool, minutes: Int?,
                pill: Bool = false, accessibilityLabel: String) {
        self.id = id
        self.kind = kind
        self.coordinate = coordinate
        self.diameter = diameter
        self.window = window
        self.minutes = minutes
        self.pill = pill
        self.accessibilityLabel = accessibilityLabel
    }
}

/// The overview's bubbles and camera (spec §4.1).
public enum OverviewPlan {
    /// Bubble diameters by order: the next decision point, the two after it, then the fourth.
    public static let sizes: [Double] = [132, 84, 84]
    public static let smallSize: Double = 64
    /// Only the next four turns are windows onto the imagery. Later ones are small solid circles
    /// with the turn arrow inside, until they move up.
    public static let imageCount = 4
    public static let solidSize: Double = 36
    public static let alternativeSize: Double = 84
    public static let placeSize: Double = 30

    /// Decision points still ahead on the active path, in walking order, with their position on
    /// it, and then the destination until the walker arrives (`DecisionPoint.isDestination`): the
    /// views treat it as the last turn (Mason, 6 Dec).
    public static func upcoming(leg: RouteLeg, state: NavState) -> [(point: DecisionPoint, along: Double)] {
        let passed = Set(state.passed)
        let turns = leg.decisionPoints(onPath: state.activePath).filter { !passed.contains($0.point.name) && $0.along >= state.along_m - 1 }
        return state.phase == .arrived ? turns : turns + [leg.destination(onPath: state.activePath)]
    }

    /// Minutes to a point `along` metres down the active path (V0.1: rounded up, at least 1).
    public static func minutes(to along: Double, state: NavState, settings: SiteSettings) -> Int {
        max(1, Int((max(along - state.along_m, 0) / settings.walkingSpeed_mps / 60).rounded(.up)))
    }

    /// The overview camera's stage: which way it faces until the next pass or switch.
    public static func stage(leg: RouteLeg, state: NavState) -> OverviewStage {
        leg.overviewStage(onPath: state.activePath, passed: leg.passedCount(onPath: state.activePath, passed: state.passed))
    }

    public static func bubbles(leg: RouteLeg, state: NavState, settings: SiteSettings) -> [Bubble] {
        var result: [Bubble] = []
        for (i, item) in upcoming(leg: leg, state: state).enumerated() {
            let m = minutes(to: item.along, state: state, settings: settings)
            let window = i < imageCount
            // The destination is a window like a turn while it is among the next four, and keeps
            // its flag bubble's size beyond them.
            result.append(Bubble(
                id: item.point.name, kind: item.point.isDestination ? .destination : .decision(item.point.turn),
                coordinate: item.point.coordinate,
                diameter: i < sizes.count ? sizes[i] : window || item.point.isDestination ? smallSize : solidSize,
                window: window, minutes: m, pill: i == 0, accessibilityLabel: Words.point(item.point, minutes: m)))
        }
        // Alternatives not yet reached keep their bubble, showing what they cost.
        for alt in leg.alternatives where state.alternativeMinutes[alt.id] != nil {
            result.append(Bubble(
                id: alt.id, kind: .alternative(type: alt.type, extraMinutes: alt.extraMinutes), coordinate: alt.bubble,
                diameter: alternativeSize, window: true, minutes: nil, pill: true,
                accessibilityLabel: "Alternative \(Words.area(alt.type)), \(Words.minutes(alt.extraMinutes)) longer"))
            if let place = alt.place {
                result.append(Bubble(
                    id: "place-\(place.name)", kind: .place(symbol: place.symbol), coordinate: place.coordinate,
                    diameter: placeSize, window: false, minutes: nil, accessibilityLabel: "Saved \(Words.symbol(place.symbol))"))
            }
        }
        return result
    }

    /// The camera (V1.1): facing from the last decision point passed towards the destination
    /// (`OverviewStage`), fitting the stage's anchor, the destination, the turns still to pass
    /// and the alternatives not yet branched off. It depends only on the stage, not on where the
    /// GPS put the walker when the pass registered, so a stage is framed the same way every time
    /// and its imagery can be fetched ahead (Mason, 4 Dec). Off the route, the walker's fix is
    /// framed instead of the anchor, so they stay on screen.
    public static func framing(leg: RouteLeg, state: NavState) -> (bearing: Double, coordinates: [LatLon]) {
        let stage = stage(leg: leg, state: state)
        let points = leg.decisionPoints(onPath: state.activePath)
        let passed = Set(state.passed)
        let last = points.lastIndex { passed.contains($0.point.name) }
        let anchorAlong = last.map { points[$0].along } ?? 0
        var coordinates = [state.phase == .offRoute ? walkerPosition(leg: leg, state: state) : stage.anchor, leg.destination]
        coordinates += points.indices.filter { $0 > (last ?? -1) && !passed.contains(points[$0].point.name) }.map { points[$0].point.coordinate }
        if state.activePath == "main" {
            for alt in leg.alternatives where alt.branchAlong > anchorAlong {
                coordinates.append(alt.bubble)
                coordinates += stride(from: 0, through: alt.line.length, by: max(alt.line.length / 8, 1)).map { alt.line.point(at: $0) }
            }
        }
        return (stage.bearing, coordinates)
    }

    /// The last fix, or the walker's place on the path before there is one.
    public static func walkerPosition(leg: RouteLeg, state: NavState) -> LatLon {
        if let fix = state.lastFix { return LatLon(lat: fix.lat, lon: fix.lon) }
        return leg.path(state.activePath)?.point(at: state.along_m) ?? leg.main.start ?? leg.destination
    }
}

/// The next turns (spec §4.2): up to four strips, the next one first, the destination last.
public enum NextTurnsPlan {
    public struct Strip: Sendable, Equatable, Identifiable {
        public var id: String
        public var imageKey: String
        public var turn: Turn
        /// The destination's strip, with its flag instead of a turn arrow.
        public var destination: Bool
        public var minutes: Int
        public var accessibilityLabel: String
    }

    public static let maxCount = 4

    public static func strips(leg: RouteLeg, state: NavState, settings: SiteSettings) -> [Strip] {
        OverviewPlan.upcoming(leg: leg, state: state).prefix(maxCount).map { item in
            let m = OverviewPlan.minutes(to: item.along, state: state, settings: settings)
            return Strip(id: item.point.name, imageKey: "\(leg.key)-\(item.point.name)", turn: item.point.turn,
                         destination: item.point.isDestination, minutes: m, accessibilityLabel: Words.point(item.point, minutes: m))
        }
    }
}

/// Words for VoiceOver and labels: types and directions only, never names (V0.1).
public enum Words {
    public static func turn(_ turn: Turn) -> String {
        switch turn {
        case .left: "Turn left"
        case .right: "Turn right"
        case .straight: "Straight on"
        }
    }

    public static func minutes(_ m: Int) -> String { m == 1 ? "1 minute" : "\(m) minutes" }

    /// A turn, or the destination, and its minutes: "Turn left in 3 minutes", "Destination in 5 minutes".
    public static func point(_ point: DecisionPoint, minutes m: Int) -> String {
        "\(point.isDestination ? "Destination" : turn(point.turn)) in \(minutes(m))"
    }

    /// A direction relative to the way the phone faces, in words for VoiceOver.
    public static func clock(_ relative: Double) -> String {
        let a = Geo.normalizedDegrees(relative)
        switch a {
        case ..<22.5, 337.5...: return "ahead"
        case ..<67.5: return "ahead to your right"
        case ..<112.5: return "to your right"
        case ..<157.5: return "behind you to the right"
        case ..<202.5: return "behind you"
        case ..<247.5: return "behind you to the left"
        case ..<292.5: return "to your left"
        default: return "ahead to your left"
        }
    }

    public static func area(_ type: String?) -> String {
        switch type {
        case "park": "through the park"
        case "water": "by the water"
        case "quiet": "on quiet streets"
        default: "route"
        }
    }

    public static func areaWord(_ kind: AreaSet.Kind) -> String {
        switch kind {
        case .park: "Park"
        case .water: "Water"
        case .busy: "Busy"
        }
    }

    public static func symbol(_ symbol: String?) -> String {
        switch symbol {
        case "cafe": "café"
        case "bench": "bench"
        case "viewpoint": "viewpoint"
        default: "place"
        }
    }
}
