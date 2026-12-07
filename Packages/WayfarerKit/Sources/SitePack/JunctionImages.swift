import Foundation
import GeoKit

/// The images each decision point, and the destination, gets (spec §6.3).
public enum ImageVariant: String, Sendable, Codable, CaseIterable {
    /// Round bubble for the overview.
    case bubble
    /// Full-width strip for the next turns.
    case strip
    /// Compass mode's preview sheet: the strip's picture carried on downwards, towards the walker,
    /// at the same scale with the junction in the same place, so pulling the sheet down uncovers
    /// more ground instead of zooming in (T3, Mason 4 Dec).
    case sheet
    /// Smaller square for the lock screen, with any alternative in navy and its extra minutes.
    case lock
}

/// Everything needed to render one decision point's images: the camera and the overlay, in
/// coordinates. The app turns it into pixels (snapshot plus `OverlayPainter`).
public struct JunctionImageSpec: Sendable, Equatable {
    /// The route leg: `practice`, `A-out`, …
    public var routeLeg: String
    public var decisionPoint: DecisionPoint
    /// `A-out-DP3`: the cache key. An overview-stage bubble adds its stage: `A-out-DP3@DP1`.
    public var key: String
    /// `A-out-DP3`: the junction it shows, for the preview's tick and the override.
    public var junction: String
    /// Which images this spec is rendered as: all three for a junction, the bubble alone for a stage.
    public var variants: [ImageVariant]
    public var center: LatLon
    /// The camera looks along the approach.
    public var heading: Double
    public var distance_m: Double
    public var pitch_deg: Double
    public var size_px: Int
    /// The approach, ending at the decision point: `overlayArm_m`, but never back past where the
    /// camera stands, since points behind it can't be placed on the picture.
    public var approach: [LatLon]
    /// The first `overlayArm_m` of the way on. Drawn to the picture's edge, with the direction
    /// arrow on it. Empty for the destination, which gets its marker instead.
    public var exit: [LatLon]
    /// Alternatives that leave the route at this decision point.
    public var arms: [Arm]

    public struct Arm: Sendable, Equatable {
        public var id: String
        public var points: [LatLon]
        public var extraMinutes: Int

        public init(id: String, points: [LatLon], extraMinutes: Int) {
            self.id = id
            self.points = points
            self.extraMinutes = extraMinutes
        }
    }

    public init(routeLeg: String, decisionPoint: DecisionPoint, key: String, junction: String, variants: [ImageVariant],
                center: LatLon, heading: Double, distance_m: Double, pitch_deg: Double, size_px: Int,
                approach: [LatLon], exit: [LatLon], arms: [Arm]) {
        self.routeLeg = routeLeg
        self.decisionPoint = decisionPoint
        self.key = key
        self.junction = junction
        self.variants = variants
        self.center = center
        self.heading = heading
        self.distance_m = distance_m
        self.pitch_deg = pitch_deg
        self.size_px = size_px
        self.approach = approach
        self.exit = exit
        self.arms = arms
    }

    /// The destination's pictures, with the way in and the destination's marker.
    public var isDestination: Bool { decisionPoint.isDestination }

    /// The hand-made image that replaces this point's snapshot and overlay, if the pack has one.
    public var overridePath: String { "overrides/\(junction).png" }

    public func fileName(_ variant: ImageVariant) -> String { "\(key)-\(variant.rawValue).png" }
}

public enum JunctionImagePlan {
    /// Every image spec in the pack: legs in order, then each leg's decision points in walking
    /// order, main route first, then each alternative's, then its destination.
    public static func specs(for pack: SitePack) -> [JunctionImageSpec] {
        SitePack.legKeys.compactMap { pack.legs[$0] }.flatMap { specs(for: $0, settings: pack.settings) }
    }

    public static func specs(for leg: RouteLeg, settings: SiteSettings) -> [JunctionImageSpec] {
        var result: [JunctionImageSpec] = []
        for dp in leg.decisionPoints {
            result.append(spec(leg: leg, dp: dp, path: leg.main, along: dp.along, heading: dp.approachBearing,
                               pitch: settings.snapshot.pitch_deg, arms: arms(at: dp, leg: leg, settings: settings), settings: settings))
        }
        for alt in leg.alternatives {
            for dp in alt.decisionPoints {
                result.append(spec(leg: leg, dp: dp, path: alt.path, along: alt.sectionStart + dp.along, heading: dp.approachBearing,
                                   pitch: settings.snapshot.pitch_deg, arms: [], settings: settings))
            }
        }
        // The destination, as the walker arrives along the main route: the way in, and no way on.
        var end = spec(leg: leg, dp: leg.destinationPoint, path: leg.main, along: leg.main.length,
                       heading: leg.destinationPoint.approachBearing, pitch: settings.snapshot.pitch_deg, arms: [], settings: settings)
        end.exit = []
        result.append(end)
        return result
    }

    /// Alternatives that leave the route at this decision point, as dashed arms.
    public static func arms(at dp: DecisionPoint, leg: RouteLeg, settings: SiteSettings) -> [JunctionImageSpec.Arm] {
        leg.alternatives
            .filter { $0.branchAlong >= dp.along - settings.zone_m && $0.branchAlong <= dp.along + settings.turn_m }
            .map { JunctionImageSpec.Arm(id: $0.id, points: $0.path.slice(from: $0.branchAlong, to: $0.sectionStart + settings.overlayArm_m),
                                        extraMinutes: $0.extraMinutes) }
    }

    static func spec(leg: RouteLeg, dp: DecisionPoint, path: Polyline, along: Double, heading: Double, pitch: Double,
                     arms: [JunctionImageSpec.Arm], settings: SiteSettings, stage: String? = nil) -> JunctionImageSpec {
        // The tilted camera stands this far back from the junction, on the ground: lines are cut
        // before they pass behind it, since points there can't be placed on the picture.
        let limit = settings.snapshot.distance_m * sin(pitch * .pi / 180) * 0.9
        func inFront(_ line: [LatLon]) -> [LatLon] { cutBehind(line, center: dp.coordinate, heading: heading, limit: limit) }
        let junction = "\(leg.key)-\(dp.name)"
        return JunctionImageSpec(
            routeLeg: leg.key, decisionPoint: dp, key: stage.map { "\(junction)@\($0)" } ?? junction, junction: junction,
            variants: stage == nil ? ImageVariant.allCases : [.bubble], center: dp.coordinate,
            heading: heading, distance_m: settings.snapshot.distance_m, pitch_deg: pitch, size_px: settings.snapshot.size_px,
            approach: inFront(path.slice(from: along - settings.overlayArm_m, to: along).reversed()).reversed(),
            exit: inFront(path.slice(from: along, to: along + settings.overlayArm_m)),
            arms: arms.map { JunctionImageSpec.Arm(id: $0.id, points: inFront($0.points), extraMinutes: $0.extraMinutes) })
    }

    /// The line from its first point until it first passes `limit` metres behind `center`, seen
    /// along `heading`, ending on that limit.
    public static func cutBehind(_ line: [LatLon], center: LatLon, heading: Double, limit: Double) -> [LatLon] {
        func depth(_ p: LatLon) -> Double {
            Geo.distance(center, p) * cos((Geo.bearing(from: center, to: p) - heading) * .pi / 180)
        }
        guard let first = line.first else { return [] }
        var kept = [first]
        for (a, b) in zip(line, line.dropFirst()) {
            let da = depth(a), db = depth(b)
            if db < -limit {
                let f = da == db ? 0 : (da + limit) / (da - db)
                kept.append(LatLon(lat: a.lat + (b.lat - a.lat) * f, lon: a.lon + (b.lon - a.lon) * f))
                break
            }
            kept.append(b)
        }
        return kept
    }
}

/// Which junctions the researcher has checked in the render preview, saved as `checks.json`
/// beside the pack. A session can't start until every junction is ticked (spec §8 step 3).
/// One tick covers a junction's three variants, which the preview shows together.
public struct ImageChecks: Codable, Sendable, Equatable {
    public var packSHA256: String
    public var checked: Set<String> = []

    public init(packSHA256: String, checked: Set<String> = []) {
        self.packSHA256 = packSHA256
        self.checked = checked
    }

    public func missing(_ specs: [JunctionImageSpec]) -> [String] {
        specs.map(\.key).filter { !checked.contains($0) }
    }

    public func isComplete(_ specs: [JunctionImageSpec]) -> Bool { missing(specs).isEmpty }
}
