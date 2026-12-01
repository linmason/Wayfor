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
    /// The junction image it shows; nil for a solid bubble.
    public var image: BubbleImage?
    /// The image's key (`A-out-DP3@DP1`); nil for a solid bubble.
    public var imageKey: String? { image?.stage.key }
    /// Minutes to reach it, for the pill. Nil on alternatives, which show their extra minutes.
    public var minutes: Int?
    /// VoiceOver label: no metres, street or place names (V0.1, V0.4).
    public var accessibilityLabel: String

    public init(id: String, kind: Kind, coordinate: LatLon, diameter: Double, image: BubbleImage?, minutes: Int?,
                accessibilityLabel: String) {
        self.id = id
        self.kind = kind
        self.coordinate = coordinate
        self.diameter = diameter
        self.image = image
        self.minutes = minutes
        self.accessibilityLabel = accessibilityLabel
    }
}

/// Which picture a bubble shows, and the camera it was taken with, so the overview can bend it to
/// the map's own view at the bubble's place.
public struct BubbleImage: Sendable, Equatable {
    public struct Camera: Sendable, Equatable {
        public var key: String
        public var bearing: Double
        public var pitch: Double
    }

    /// Rendered for this stage, looking the overview camera's way at its tilt.
    public var stage: Camera
    /// The junction's own bubble along its approach, for a pack rendered before stage bubbles.
    public var fallback: Camera
}

/// The overview's bubbles and camera (spec §4.1).
public enum OverviewPlan {
    /// Bubble diameters by order: the next decision point, the two after it, then the fourth.
    public static let sizes: [Double] = [132, 84, 84]
    public static let smallSize: Double = 64
    /// Only the next four turns show their junction image. Later ones are small solid circles with
    /// the turn arrow inside, until they move up.
    public static let imageCount = JunctionImagePlan.bubbleImageCount
    public static let solidSize: Double = 36
    public static let alternativeSize: Double = 84
    public static let placeSize: Double = 30

    /// Decision points still ahead on the active path, in walking order, with their position on it.
    public static func upcoming(leg: RouteLeg, state: NavState) -> [(point: DecisionPoint, along: Double)] {
        let passed = Set(state.passed)
        return leg.decisionPoints(onPath: state.activePath).filter { !passed.contains($0.point.name) && $0.along >= state.along_m - 1 }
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
        let stage = stage(leg: leg, state: state)
        func image(_ dp: DecisionPoint) -> BubbleImage {
            BubbleImage(stage: .init(key: JunctionImagePlan.stageKey(leg: leg, decisionPoint: dp.name, stage: stage),
                                     bearing: stage.bearing, pitch: settings.overviewPitch_deg),
                        fallback: .init(key: "\(leg.key)-\(dp.name)", bearing: dp.approachBearing, pitch: settings.snapshot.pitch_deg))
        }
        var result: [Bubble] = []
        for (i, item) in upcoming(leg: leg, state: state).enumerated() {
            let m = minutes(to: item.along, state: state, settings: settings)
            result.append(Bubble(
                id: item.point.name, kind: .decision(item.point.turn), coordinate: item.point.coordinate,
                diameter: i < sizes.count ? sizes[i] : i < imageCount ? smallSize : solidSize,
                image: i < imageCount ? image(item.point) : nil, minutes: m,
                accessibilityLabel: "\(Words.turn(item.point.turn)) in \(Words.minutes(m))"))
        }
        // Alternatives not yet reached keep their bubble, showing what they cost.
        for alt in leg.alternatives where state.alternativeMinutes[alt.id] != nil {
            result.append(Bubble(
                id: alt.id, kind: .alternative(type: alt.type, extraMinutes: alt.extraMinutes), coordinate: alt.bubble,
                diameter: alternativeSize, image: alt.decisionPoints.first.map(image), minutes: nil,
                accessibilityLabel: "Alternative \(Words.area(alt.type)), \(Words.minutes(alt.extraMinutes)) longer"))
            if let place = alt.place {
                result.append(Bubble(
                    id: "place-\(place.name)", kind: .place(symbol: place.symbol), coordinate: place.coordinate,
                    diameter: placeSize, image: nil, minutes: nil, accessibilityLabel: "Saved \(Words.symbol(place.symbol))"))
            }
        }
        if state.phase != .arrived {
            result.append(Bubble(id: "destination", kind: .destination, coordinate: leg.destination, diameter: smallSize,
                                 image: nil, minutes: state.minutes, accessibilityLabel: "Destination in \(Words.minutes(state.minutes))"))
        }
        return result
    }

    /// The camera (V1.1): facing from the last decision point passed towards the destination
    /// (`OverviewStage`, where the walker is when it reframes), and every point that must fit —
    /// walker, destination, bubbles and the alternatives still ahead.
    public static func framing(leg: RouteLeg, state: NavState) -> (bearing: Double, coordinates: [LatLon]) {
        let walker = walkerPosition(leg: leg, state: state)
        var points = [walker, leg.destination]
        points += upcoming(leg: leg, state: state).map(\.point.coordinate)
        for alt in leg.alternatives where state.alternativeMinutes[alt.id] != nil {
            points.append(alt.bubble)
            points += stride(from: 0, through: alt.line.length, by: max(alt.line.length / 8, 1)).map { alt.line.point(at: $0) }
        }
        return (stage(leg: leg, state: state).bearing, points)
    }

    /// The last fix, or the walker's place on the path before there is one.
    public static func walkerPosition(leg: RouteLeg, state: NavState) -> LatLon {
        if let fix = state.lastFix { return LatLon(lat: fix.lat, lon: fix.lon) }
        return leg.path(state.activePath)?.point(at: state.along_m) ?? leg.main.start ?? leg.destination
    }
}

/// The next turns (spec §4.2): up to four strips, the next one first.
public enum NextTurnsPlan {
    public struct Strip: Sendable, Equatable, Identifiable {
        public var id: String
        public var imageKey: String
        public var turn: Turn
        public var minutes: Int
        public var accessibilityLabel: String
    }

    public static let maxCount = 4

    public static func strips(leg: RouteLeg, state: NavState, settings: SiteSettings) -> [Strip] {
        OverviewPlan.upcoming(leg: leg, state: state).prefix(maxCount).map { item in
            let m = OverviewPlan.minutes(to: item.along, state: state, settings: settings)
            return Strip(id: item.point.name, imageKey: "\(leg.key)-\(item.point.name)", turn: item.point.turn, minutes: m,
                         accessibilityLabel: "\(Words.turn(item.point.turn)) in \(Words.minutes(m))")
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
