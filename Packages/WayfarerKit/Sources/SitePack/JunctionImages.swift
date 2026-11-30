import Foundation
import GeoKit

/// The three images each decision point gets (spec §6.3).
public enum ImageVariant: String, Sendable, Codable, CaseIterable {
    /// Round bubble for the overview.
    case bubble
    /// Full-width strip for the next turns and compass mode's preview sheet.
    case strip
    /// Smaller square for the lock screen, with any alternative in navy and its extra minutes.
    case lock
}

/// Everything needed to render one decision point's images: the camera and the overlay, in
/// coordinates. The app turns it into pixels (snapshot plus `OverlayPainter`).
public struct JunctionImageSpec: Sendable, Equatable {
    /// The route leg: `practice`, `A-out`, …
    public var routeLeg: String
    public var decisionPoint: DecisionPoint
    /// `A-out-DP3`: the cache and override key.
    public var key: String
    public var center: LatLon
    /// The camera looks along the approach.
    public var heading: Double
    public var distance_m: Double
    public var pitch_deg: Double
    public var size_px: Int
    /// The last `overlayArm_m` of the approach, ending at the decision point.
    public var approach: [LatLon]
    /// The first `overlayArm_m` of the way on; the arrowhead goes at its end.
    public var exit: [LatLon]
    /// Alternatives that leave the route at this decision point.
    public var arms: [Arm]

    public struct Arm: Sendable, Equatable {
        public var id: String
        public var points: [LatLon]
        public var extraMinutes: Int
    }

    /// The hand-made image that replaces this point's snapshot and overlay, if the pack has one.
    public var overridePath: String { "overrides/\(key).png" }

    public func fileName(_ variant: ImageVariant) -> String { "\(key)-\(variant.rawValue).png" }
}

public enum JunctionImagePlan {
    /// Every image spec in the pack: legs in order, then each leg's decision points in walking
    /// order, main route first, then each alternative's.
    public static func specs(for pack: SitePack) -> [JunctionImageSpec] {
        SitePack.legKeys.compactMap { pack.legs[$0] }.flatMap { specs(for: $0, settings: pack.settings) }
    }

    public static func specs(for leg: RouteLeg, settings: SiteSettings) -> [JunctionImageSpec] {
        var result: [JunctionImageSpec] = []
        let arm = settings.overlayArm_m
        for dp in leg.decisionPoints {
            let arms = leg.alternatives
                .filter { $0.branchAlong >= dp.along - settings.zone_m && $0.branchAlong <= dp.along + settings.turn_m }
                .map { JunctionImageSpec.Arm(id: $0.id, points: $0.path.slice(from: $0.branchAlong, to: $0.sectionStart + arm),
                                            extraMinutes: $0.extraMinutes) }
            result.append(spec(leg: leg, dp: dp, path: leg.main, along: dp.along, arms: arms, settings: settings))
        }
        for alt in leg.alternatives {
            for dp in alt.decisionPoints {
                result.append(spec(leg: leg, dp: dp, path: alt.path, along: alt.sectionStart + dp.along, arms: [], settings: settings))
            }
        }
        return result
    }

    static func spec(leg: RouteLeg, dp: DecisionPoint, path: Polyline, along: Double, arms: [JunctionImageSpec.Arm],
                     settings: SiteSettings) -> JunctionImageSpec {
        JunctionImageSpec(
            routeLeg: leg.key, decisionPoint: dp, key: "\(leg.key)-\(dp.name)", center: dp.coordinate,
            heading: dp.approachBearing, distance_m: settings.snapshot.distance_m, pitch_deg: settings.snapshot.pitch_deg,
            size_px: settings.snapshot.size_px,
            approach: path.slice(from: along - settings.overlayArm_m, to: along),
            exit: path.slice(from: along, to: along + settings.overlayArm_m), arms: arms)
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
