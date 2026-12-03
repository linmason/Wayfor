import Foundation
import GeoKit
import NavEngine
import SitePack

/// Where the walker's dot is drawn (Mason, 2 Dec). GPS fixes wander by several metres, and the
/// simulator adds 5 m of noise on purpose (spec S3); the engine snaps each fix onto the route.
/// On the route, the dot sits on it at the engine's distance along, smoothed over
/// `positionSmoothing_s` and never stepping back for jitter, only once the walker is really
/// `backtrackMax_m` behind it, and never running ahead faster than twice walking pace, so a fix
/// the engine briefly snaps to the far side of a hairpin doesn't fling it ahead. Off the route it
/// shows where the walker is, smoothed the same way, so a detour is plain. Compass mode centres
/// on the same point.
public struct WalkerDot: Sendable, Equatable {
    public private(set) var position: LatLon?
    private var path: String?
    private var along: Double?
    private var offRoute: LatLon?
    private var lastMs: Int64?

    public init() {}

    public mutating func update(leg: RouteLeg, state: NavState, settings: SiteSettings) {
        guard let fix = state.lastFix else {
            position = OverviewPlan.walkerPosition(leg: leg, state: state)
            return
        }
        if let lastMs, fix.ms <= lastMs { return }
        let dt = lastMs.map { Double(fix.ms - $0) / 1000 } ?? 0
        lastMs = fix.ms
        // How far to move towards the new value: all the way after a long gap, a little per fix.
        let share = settings.positionSmoothing_s > 0 ? 1 - exp(-dt / settings.positionSmoothing_s) : 1
        let here = LatLon(lat: fix.lat, lon: fix.lon)

        if state.phase == .offRoute {
            path = nil
            along = nil
            let shown = offRoute.map { LatLon(lat: $0.lat + (here.lat - $0.lat) * share, lon: $0.lon + (here.lon - $0.lon) * share) } ?? here
            offRoute = shown
            position = shown
            return
        }
        offRoute = nil
        guard let line = leg.path(state.activePath) else {
            position = here
            return
        }
        let target = state.along_m
        var shown = target
        if let previous = along, path == state.activePath {
            let smoothed = min(previous + (target - previous) * share, previous + 2 * settings.walkingSpeed_mps * dt)
            shown = target < previous - settings.backtrackMax_m ? smoothed : max(previous, smoothed)
        }
        path = state.activePath
        along = shown
        position = line.point(at: shown)
    }
}
