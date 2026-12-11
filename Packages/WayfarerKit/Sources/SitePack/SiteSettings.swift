import Foundation

/// The `settings` object of `site.json` (docs/site-pack-format.md §3).
///
/// Every threshold the app uses is read from here, never hard-coded. Each key is optional in the
/// JSON and falls back to the default below, so a pack only lists what it changes.
public struct SiteSettings: Codable, Equatable, Sendable {
    public var snap_m: Double
    public var turn_m: Double
    public var zone_m: Double
    public var branch_m: Double
    public var switchFixes: Int
    public var offRoute_m: Double
    public var offRouteHold_s: Double
    public var onRouteFixes: Int
    public var accuracyMax_m: Double
    public var backtrackMax_m: Double
    public var gpsLoss_s: Double
    public var turn_s: Double
    public var cueSchedule: [CueTrigger]
    public var turnAngle_deg: Double
    public var walkingSpeed_mps: Double
    public var arrival_m: Double
    public var returnAlternatives: Bool
    public var exitLookahead_m: Double
    public var compassRadius_m: Double
    /// Compass mode's ring shows the areas you could pass on the way to the destination for at
    /// most this many extra minutes at `walkingSpeed_mps` (V3.4; Mason, 9 Dec).
    public var compassDetour_min: Double
    /// Compass mode draws each turn's picture on the ring's map as a disc this far around the
    /// turn, fixed on the ground, so the walker walks into it (V3.2; Mason, 11 Dec). At the ring's
    /// radius, the walker enters a turn's disc as the turn enters the ring.
    public var compassPreview_m: Double
    public var headingSmoothing_s: Double
    public var savedPlaceAttach_m: Double
    public var offlineMargin_m: Double
    public var snapshot: Snapshot
    /// The street network as white lines on the overview (canvas screen 1); off leaves only the tints.
    public var faintStreets: Bool
    public var busyIncludesRoads: Bool
    /// How far ahead of the last position (plus the walking distance since) a fix may snap.
    /// Keeps loops and routes that pass themselves from jumping ahead (Phase 2 addition).
    public var snapAhead_m: Double
    /// Snapping weighs a fix's distance from the route against how far along it would move the
    /// walker from where they should be: each metre of jump counts as this many metres of
    /// distance. Keeps the walker on their side of a route that doubles back on itself (Phase 4).
    public var snapContinuity: Double
    /// Time constant of the walking-speed average used to time cues (Phase 2 addition).
    public var speedSmoothing_s: Double
    /// Below this smoothed speed the walker counts as standing, and cue timing uses
    /// `walkingSpeed_mps` instead (Phase 2 addition).
    public var standingSpeed_mps: Double
    /// Validation target for an alternative's extra minutes (study plan §6): warns outside it.
    public var altExtraMinutesMin: Double
    public var altExtraMinutesMax: Double
    /// Validation target for how much routes A and B may differ in length, in percent.
    public var abLengthTolerance_pct: Double
    /// How far along the route a junction image's lines may run, before and after the point and
    /// along each alternative arm. The painter cuts them where they leave the picture, so they run
    /// to its edge; this only needs to reach past it (Phase 3, raised in Phase 4).
    public var overlayArm_m: Double
    /// Base-map areas within this distance of an alternative are listed in the validation report (Phase 3).
    public var areaNear_m: Double
    /// The overview camera's tilt (V1.1). Overview bubbles are rendered at it too, so they look at
    /// their junction from the same angle as the map around them (Phase 4).
    public var overviewPitch_deg: Double
    /// The walker's dot follows the position smoothed over this many seconds, so GPS jitter
    /// doesn't make it jump (Phase 4).
    public var positionSmoothing_s: Double

    /// One vibration before a turning decision point: fires once, when time to the point is ≤ `s` or distance is ≤ `m`.
    public struct CueTrigger: Codable, Equatable, Sendable {
        public var s: Double?
        public var m: Double?

        public init(s: Double? = nil, m: Double? = nil) {
            self.s = s
            self.m = m
        }
    }

    /// The camera for junction images (spec §6.3), shared by the Flyover snapshot and the base-map
    /// and plain stand-ins. 100 m shows the junction and its street edges, about 70 m across.
    public struct Snapshot: Codable, Equatable, Sendable {
        public var distance_m: Double
        public var pitch_deg: Double
        public var size_px: Int

        public static let defaults = Snapshot(distance_m: 100, pitch_deg: 55, size_px: 600)

        public init(distance_m: Double, pitch_deg: Double, size_px: Int) {
            self.distance_m = distance_m
            self.pitch_deg = pitch_deg
            self.size_px = size_px
        }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = Snapshot.defaults
            distance_m = try c.decodeIfPresent(Double.self, forKey: .distance_m) ?? d.distance_m
            pitch_deg = try c.decodeIfPresent(Double.self, forKey: .pitch_deg) ?? d.pitch_deg
            size_px = try c.decodeIfPresent(Int.self, forKey: .size_px) ?? d.size_px
        }
    }

    /// The defaults from docs/site-pack-format.md §3. Values the spec marks *proposed* are tuned in the pilot.
    public static let defaults = SiteSettings(
        snap_m: 20, turn_m: 8, zone_m: 15, branch_m: 15, switchFixes: 3,
        offRoute_m: 10, offRouteHold_s: 5, onRouteFixes: 3,
        accuracyMax_m: 25, backtrackMax_m: 15, gpsLoss_s: 15,
        turn_s: 5, cueSchedule: [CueTrigger(s: 5, m: 8)], turnAngle_deg: 30,
        walkingSpeed_mps: 1.35, arrival_m: 15, returnAlternatives: true,
        exitLookahead_m: 20, compassRadius_m: 60, compassDetour_min: 5, compassPreview_m: 60,
        headingSmoothing_s: 0.3, savedPlaceAttach_m: 40, offlineMargin_m: 300,
        snapshot: .defaults, faintStreets: true, busyIncludesRoads: false,
        snapAhead_m: 50, snapContinuity: 0.5, speedSmoothing_s: 3, standingSpeed_mps: 0.3,
        altExtraMinutesMin: 2, altExtraMinutesMax: 4, abLengthTolerance_pct: 10,
        overlayArm_m: 250, areaNear_m: 30, overviewPitch_deg: 50, positionSmoothing_s: 2
    )

    public init(
        snap_m: Double, turn_m: Double, zone_m: Double, branch_m: Double, switchFixes: Int,
        offRoute_m: Double, offRouteHold_s: Double, onRouteFixes: Int,
        accuracyMax_m: Double, backtrackMax_m: Double, gpsLoss_s: Double,
        turn_s: Double, cueSchedule: [CueTrigger], turnAngle_deg: Double,
        walkingSpeed_mps: Double, arrival_m: Double, returnAlternatives: Bool,
        exitLookahead_m: Double, compassRadius_m: Double, compassDetour_min: Double, compassPreview_m: Double,
        headingSmoothing_s: Double, savedPlaceAttach_m: Double, offlineMargin_m: Double,
        snapshot: Snapshot, faintStreets: Bool, busyIncludesRoads: Bool,
        snapAhead_m: Double, snapContinuity: Double, speedSmoothing_s: Double, standingSpeed_mps: Double,
        altExtraMinutesMin: Double, altExtraMinutesMax: Double, abLengthTolerance_pct: Double,
        overlayArm_m: Double, areaNear_m: Double, overviewPitch_deg: Double, positionSmoothing_s: Double
    ) {
        self.snap_m = snap_m
        self.turn_m = turn_m
        self.zone_m = zone_m
        self.branch_m = branch_m
        self.switchFixes = switchFixes
        self.offRoute_m = offRoute_m
        self.offRouteHold_s = offRouteHold_s
        self.onRouteFixes = onRouteFixes
        self.accuracyMax_m = accuracyMax_m
        self.backtrackMax_m = backtrackMax_m
        self.gpsLoss_s = gpsLoss_s
        self.turn_s = turn_s
        self.cueSchedule = cueSchedule
        self.turnAngle_deg = turnAngle_deg
        self.walkingSpeed_mps = walkingSpeed_mps
        self.arrival_m = arrival_m
        self.returnAlternatives = returnAlternatives
        self.exitLookahead_m = exitLookahead_m
        self.compassRadius_m = compassRadius_m
        self.compassDetour_min = compassDetour_min
        self.compassPreview_m = compassPreview_m
        self.headingSmoothing_s = headingSmoothing_s
        self.savedPlaceAttach_m = savedPlaceAttach_m
        self.offlineMargin_m = offlineMargin_m
        self.snapshot = snapshot
        self.faintStreets = faintStreets
        self.busyIncludesRoads = busyIncludesRoads
        self.snapAhead_m = snapAhead_m
        self.snapContinuity = snapContinuity
        self.speedSmoothing_s = speedSmoothing_s
        self.standingSpeed_mps = standingSpeed_mps
        self.altExtraMinutesMin = altExtraMinutesMin
        self.altExtraMinutesMax = altExtraMinutesMax
        self.abLengthTolerance_pct = abLengthTolerance_pct
        self.overlayArm_m = overlayArm_m
        self.areaNear_m = areaNear_m
        self.overviewPitch_deg = overviewPitch_deg
        self.positionSmoothing_s = positionSmoothing_s
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SiteSettings.defaults
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) throws -> T {
            try c.decodeIfPresent(T.self, forKey: key) ?? fallback
        }
        snap_m = try value(.snap_m, d.snap_m)
        turn_m = try value(.turn_m, d.turn_m)
        zone_m = try value(.zone_m, d.zone_m)
        branch_m = try value(.branch_m, d.branch_m)
        switchFixes = try value(.switchFixes, d.switchFixes)
        offRoute_m = try value(.offRoute_m, d.offRoute_m)
        offRouteHold_s = try value(.offRouteHold_s, d.offRouteHold_s)
        onRouteFixes = try value(.onRouteFixes, d.onRouteFixes)
        accuracyMax_m = try value(.accuracyMax_m, d.accuracyMax_m)
        backtrackMax_m = try value(.backtrackMax_m, d.backtrackMax_m)
        gpsLoss_s = try value(.gpsLoss_s, d.gpsLoss_s)
        turn_s = try value(.turn_s, d.turn_s)
        cueSchedule = try value(.cueSchedule, d.cueSchedule)
        turnAngle_deg = try value(.turnAngle_deg, d.turnAngle_deg)
        walkingSpeed_mps = try value(.walkingSpeed_mps, d.walkingSpeed_mps)
        arrival_m = try value(.arrival_m, d.arrival_m)
        returnAlternatives = try value(.returnAlternatives, d.returnAlternatives)
        exitLookahead_m = try value(.exitLookahead_m, d.exitLookahead_m)
        compassRadius_m = try value(.compassRadius_m, d.compassRadius_m)
        compassDetour_min = try value(.compassDetour_min, d.compassDetour_min)
        compassPreview_m = try value(.compassPreview_m, d.compassPreview_m)
        headingSmoothing_s = try value(.headingSmoothing_s, d.headingSmoothing_s)
        savedPlaceAttach_m = try value(.savedPlaceAttach_m, d.savedPlaceAttach_m)
        offlineMargin_m = try value(.offlineMargin_m, d.offlineMargin_m)
        snapshot = try value(.snapshot, d.snapshot)
        faintStreets = try value(.faintStreets, d.faintStreets)
        busyIncludesRoads = try value(.busyIncludesRoads, d.busyIncludesRoads)
        snapAhead_m = try value(.snapAhead_m, d.snapAhead_m)
        snapContinuity = try value(.snapContinuity, d.snapContinuity)
        speedSmoothing_s = try value(.speedSmoothing_s, d.speedSmoothing_s)
        standingSpeed_mps = try value(.standingSpeed_mps, d.standingSpeed_mps)
        altExtraMinutesMin = try value(.altExtraMinutesMin, d.altExtraMinutesMin)
        altExtraMinutesMax = try value(.altExtraMinutesMax, d.altExtraMinutesMax)
        abLengthTolerance_pct = try value(.abLengthTolerance_pct, d.abLengthTolerance_pct)
        overlayArm_m = try value(.overlayArm_m, d.overlayArm_m)
        areaNear_m = try value(.areaNear_m, d.areaNear_m)
        overviewPitch_deg = try value(.overviewPitch_deg, d.overviewPitch_deg)
        positionSmoothing_s = try value(.positionSmoothing_s, d.positionSmoothing_s)
    }
}
