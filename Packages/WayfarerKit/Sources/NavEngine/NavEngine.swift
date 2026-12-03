import Foundation
import GeoKit
import SitePack
import StudyLog

/// Leg states (build plan: *Waiting for fix → On route ⇄ Off route → Arrived*; GPS loss is a flag
/// on top of any of them, so views can hold their last state).
public enum NavPhase: String, Sendable, Equatable {
    case waitingForFix = "waiting"
    case onRoute = "on_route"
    case offRoute = "off_route"
    case arrived
}

/// Wizard-of-Oz actions (spec W1). They are engine inputs, so they take the same code path as GPS.
public enum WozAction: Sendable, Equatable {
    case advance
    case setLine(String)
    case fireCue
    case hold
    case release
    case flagAssisted

    public var logName: String {
        switch self {
        case .advance: "advance"
        case .setLine(let id): "set_line:\(id)"
        case .fireCue: "fire_cue"
        case .hold: "hold"
        case .release: "release"
        case .flagAssisted: "flag_assisted"
        }
    }
}

/// What changed on one input. Views reframe on `dpPass`; the logger writes each one.
public enum NavEvent: Sendable, Equatable {
    case zone(dp: String, edge: String)
    case dpPass(dp: String, line: String, via: String)
    case routeSwitch(from: String, to: String, via: String)
    case offRoute(off_m: Double)
    case onRoute(off_m: Double)
    case arrive
    /// `kind` is `turn`, `arrive` or `woz`. The app adds the path (haptic or notification).
    case cue(dp: String?, kind: String)
    case woz(action: String, dp: String?)

    /// The log event; `cuePath` is how the app fired the vibration.
    public func legEvent(cuePath: String) -> LegEvent {
        switch self {
        case let .zone(dp, edge): .zone(dp: dp, edge: edge)
        case let .dpPass(dp, line, via): .dpPass(dp: dp, line: line, via: via)
        case let .routeSwitch(from, to, via): .routeSwitch(from: from, to: to, via: via)
        case let .offRoute(off_m): .offRoute(off_m: off_m)
        case let .onRoute(off_m): .onRoute(off_m: off_m)
        case .arrive: .arrive
        case let .cue(dp, kind): .cue(dp: dp, kind: kind, path: cuePath)
        case let .woz(action, dp): .woz(action: action, dp: dp)
        }
    }
}

/// The one navigation state every view, cue and log line reads (spec §5).
public struct NavState: Sendable, Equatable {
    public var phase: NavPhase = .waitingForFix
    /// No usable fix for `gpsLoss_s`: views hold and show "Finding position".
    public var gpsLost = false
    /// The researcher is holding the state (WoZ).
    public var held = false
    /// The path being followed: `main` or an alternative's id.
    public var activePath = "main"
    /// The line under the walker: the alternative's id inside its own section, otherwise `main`.
    public var line = "main"
    /// Metres along the active path.
    public var along_m = 0.0
    /// Metres from the active path at the last usable fix.
    public var off_m: Double?
    public var nextDecisionPoint: DecisionPoint?
    /// Names of passed decision points, in the order they were passed.
    public var passed: [String] = []
    /// The decision point whose zone the walker is in.
    public var zone: String?
    /// Minutes to the destination along the active path (at least 1).
    public var minutes = 1
    /// Minutes to the destination through each alternative still ahead (each bubble's own minutes).
    public var alternativeMinutes: [String: Int] = [:]
    /// Where the compass arrow points, and its bearing from the walker.
    public var arrowTarget: LatLon?
    public var arrowBearing: Double?
    public var lastFix: Fix?
    /// Smoothed walking speed.
    public var speed_mps: Double?

    /// The `loc` line's Wayfarer fields.
    public var locNav: LegEvent.LocNav? {
        guard let off_m, phase != .waitingForFix else { return nil }
        return LegEvent.LocNav(line: line, along_m: along_m, off_m: off_m)
    }
}

/// The navigation state machine. Pure and deterministic: time comes only from the inputs' `ms`.
public struct NavEngine: Sendable {
    public let leg: RouteLeg
    public let settings: SiteSettings
    public private(set) var state = NavState()

    /// Progress on every path, so a switch can pick up where the walker is.
    struct PathTrack: Sendable {
        var along = 0.0
        var updated_ms: Int64 = 0
        /// Distance to the path near `along` (within the snapping window).
        var near = Double.infinity
    }

    private var tracks: [String: PathTrack] = [:]
    private let decisionPoints: [String: [(point: DecisionPoint, along: Double)]]
    private var passedNames = Set<String>()
    private var switchCounts: [String: Int] = [:]
    /// The furthest point reached on the active path: line changes on foot follow it.
    private var progress_m: Double = 0
    private var offSince_ms: Int64?
    private var onRouteCount = 0
    private var watchdog: GPSWatchdog
    private var firedCues: [String: Set<Int>] = [:]
    private var lastSpeedFix: Fix?

    public init(leg: RouteLeg, settings: SiteSettings, start_ms: Int64 = 0) {
        self.leg = leg
        self.settings = settings
        var lists: [String: [(point: DecisionPoint, along: Double)]] = [:]
        for id in leg.pathIDs {
            lists[id] = leg.decisionPoints(onPath: id)
            tracks[id] = PathTrack(updated_ms: start_ms)
        }
        decisionPoints = lists
        watchdog = GPSWatchdog(loss_s: settings.gpsLoss_s, start_ms: start_ms)
        refresh(position: nil)
    }

    /// Picks up a leg after the app was killed (spec §8 Recovery): the path and the points
    /// already passed come back without events, so nothing is logged twice. Position follows
    /// from the next fix.
    public mutating func restore(activePath: String, passed: [String]) {
        if leg.path(activePath) != nil { state.activePath = activePath }
        let known = Set(leg.pathIDs.flatMap { decisionPoints[$0] ?? [] }.map(\.point.name))
        for name in passed where known.contains(name) && !passedNames.contains(name) {
            passedNames.insert(name)
            state.passed.append(name)
        }
        // Progress resumes at the last passed point on the restored path.
        let along = decisionPoints[state.activePath]?.last { passedNames.contains($0.point.name) }?.along ?? 0
        tracks[state.activePath]?.along = along
        state.along_m = along
        progress_m = along
        state.line = leg.lineName(onPath: state.activePath, at: along)
        refresh(position: nil)
    }

    // MARK: Inputs

    /// A new fix, usable or not. Unusable fixes (accuracy worse than `accuracyMax_m`) are only
    /// logged by the caller; here they just let time pass.
    public mutating func handle(_ fix: Fix) -> [NavEvent] {
        state.lastFix = fix
        guard fix.isUsable(accuracyMax_m: settings.accuracyMax_m) else {
            return tick(at: fix.ms)
        }
        _ = watchdog.usableFix(at: fix.ms)
        state.gpsLost = false
        updateSpeed(fix)
        guard !state.held, state.phase != .arrived else { return [] }

        var events: [NavEvent] = []
        let position = LatLon(lat: fix.lat, lon: fix.lon)
        if state.phase == .waitingForFix { state.phase = .onRoute }

        // 1. Snap to every path within its window.
        var nearest = Double.infinity
        for id in leg.pathIDs {
            guard let path = leg.path(id), var track = tracks[id] else { continue }
            let gap_s = Double(fix.ms - track.updated_ms) / 1000
            let ahead = settings.snapAhead_m + max(gap_s, 0) * settings.walkingSpeed_mps
            let window = max(track.along - settings.backtrackMax_m, 0) ... track.along + ahead
            // Where the walker should be by now, at their pace: a fix is snapped near there in
            // preference to a nearer point much further along (a route doubling back, Phase 4).
            let pace = (state.speed_mps ?? 0) >= settings.standingSpeed_mps ? state.speed_mps! : settings.walkingSpeed_mps
            let expected = track.along + max(gap_s, 0) * pace
            if let p = path.project(position, within: window, expecting: expected, weight: settings.snapContinuity) {
                track.near = p.distance
                if p.distance <= settings.snap_m {
                    track.along = p.along
                    track.updated_ms = fix.ms
                }
            } else {
                track.near = .infinity
            }
            tracks[id] = track
            nearest = min(nearest, path.distance(to: position))
        }

        // 2. Route switch: past the branch and nearer the other path, for `switchFixes` fixes in a row.
        if let switched = switchCandidate() {
            events += changePath(to: switched, via: "switch")
        }

        // 3. Off route: farther than `offRoute_m` from every path for `offRouteHold_s`.
        if nearest > settings.offRoute_m {
            onRouteCount = 0
            if offSince_ms == nil { offSince_ms = fix.ms }
            if state.phase == .onRoute, let since = offSince_ms,
               Double(fix.ms - since) >= settings.offRouteHold_s * 1000 {
                state.phase = .offRoute
                events.append(.offRoute(off_m: nearest))
            }
        } else {
            offSince_ms = nil
            if state.phase == .offRoute {
                onRouteCount += 1
                if onRouteCount >= settings.onRouteFixes {
                    state.phase = .onRoute
                    onRouteCount = 0
                    events.append(.onRoute(off_m: nearest))
                }
            }
        }

        // 4. Progress on the active path: line, zones, passes, cues.
        let active = tracks[state.activePath] ?? PathTrack()
        state.along_m = active.along
        events += updateLine(via: nil)
        if active.near <= settings.snap_m {
            events += advanceDecisionPoints()
            if state.phase == .onRoute { events += dueCues() }
        }

        // 5. Arrival.
        if isArrived(at: position) {
            state.phase = .arrived
            if let zone = state.zone {
                events.append(.zone(dp: zone, edge: "exit"))
                state.zone = nil
            }
            events.append(.arrive)
            events.append(.cue(dp: nil, kind: "arrive"))
        }

        refresh(position: position)
        return events
    }

    /// Time passes with no fix (the app ticks once a second). Only GPS loss depends on it.
    public mutating func tick(at ms: Int64) -> [NavEvent] {
        if watchdog.check(at: ms) == .lost { state.gpsLost = true }
        return []
    }

    /// A Wizard-of-Oz action from the leg panel. Logs `woz` first, then whatever it changed.
    public mutating func apply(_ action: WozAction) -> [NavEvent] {
        var events: [NavEvent] = [.woz(action: action.logName, dp: state.nextDecisionPoint?.name)]
        switch action {
        case .advance:
            if let next = nextUnpassed() {
                if state.zone == next.point.name {
                    events.append(.zone(dp: next.point.name, edge: "exit"))
                    state.zone = nil
                }
                pass(next.point)
                events.append(.dpPass(dp: next.point.name, line: state.line, via: "woz"))
            }
        case .setLine(let id):
            if leg.path(id) != nil, id != state.activePath {
                events += changePath(to: id, via: "woz")
            }
        case .fireCue:
            events.append(.cue(dp: state.nextDecisionPoint?.name, kind: "woz"))
        case .hold:
            state.held = true
        case .release:
            state.held = false
        case .flagAssisted:
            break
        }
        refresh(position: state.lastFix.map { LatLon(lat: $0.lat, lon: $0.lon) })
        return events
    }

    // MARK: Rules

    /// The path to switch to, once its count reaches `switchFixes`.
    private mutating func switchCandidate() -> String? {
        let active = state.activePath
        guard let current = tracks[active] else { return nil }
        var result: String?
        for id in leg.pathIDs where id != active {
            guard let track = tracks[id] else { continue }
            // Only where the two paths differ: from branch_m past the branch to branch_m before
            // they meet again. Where they share a street, nearer means nothing.
            let pastBranch = track.along > divergence(of: id, from: active) + settings.branch_m
            let beforeRejoin = track.along < convergence(of: id, from: active) - settings.branch_m
            if pastBranch, beforeRejoin, track.near <= settings.snap_m, track.near < current.near {
                switchCounts[id, default: 0] += 1
                if switchCounts[id]! >= settings.switchFixes, result == nil { result = id }
            } else {
                switchCounts[id] = 0
            }
        }
        return result
    }

    /// Where path `id` leaves path `other`, in metres along `id`.
    private func divergence(of id: String, from other: String) -> Double {
        let a = leg.alternative(id), b = leg.alternative(other)
        switch (a, b) {
        case (nil, let b?): return b.branchAlong
        case (let a?, nil): return a.branchAlong
        case (let a?, let b?): return a.branchAlong >= b.rejoinAlong ? a.branchAlong : min(a.branchAlong, b.branchAlong)
        case (nil, nil): return 0
        }
    }

    /// Where path `id` meets path `other` again, in metres along `id`.
    private func convergence(of id: String, from other: String) -> Double {
        switch (leg.alternative(id), leg.alternative(other)) {
        case (let a?, _): return a.sectionEnd
        case (nil, let b?): return b.rejoinAlong
        case (nil, nil): return .infinity
        }
    }

    private mutating func changePath(to id: String, via: String) -> [NavEvent] {
        var events: [NavEvent] = []
        if let zone = state.zone {
            events.append(.zone(dp: zone, edge: "exit"))
            state.zone = nil
        }
        for key in switchCounts.keys { switchCounts[key] = 0 }
        state.activePath = id
        state.along_m = tracks[id]?.along ?? 0
        progress_m = state.along_m
        events += updateLine(via: via)
        return events
    }

    /// Logs a change of line: by a switch, or by walking into or out of an alternative's section.
    /// A switch names the line where the walker is. On foot, a section's end counts once the
    /// furthest point reached is `branch_m` past it, so the line only moves forward and GPS noise
    /// at the boundary can't flip it back and forth: each `route_switch` is a study measure.
    private mutating func updateLine(via: String?) -> [NavEvent] {
        progress_m = max(progress_m, state.along_m)
        let line: String
        if via != nil {
            line = leg.lineName(onPath: state.activePath, at: state.along_m)
        } else {
            line = leg.lineName(onPath: state.activePath, at: progress_m)
            guard line == leg.lineName(onPath: state.activePath, at: progress_m - settings.branch_m) else { return [] }
        }
        guard line != state.line else { return [] }
        let from = state.line
        state.line = line
        return [.routeSwitch(from: from, to: line, via: via ?? (line == "main" ? "rejoin" : "branch"))]
    }

    private func nextUnpassed() -> (point: DecisionPoint, along: Double)? {
        decisionPoints[state.activePath]?.first { !passedNames.contains($0.point.name) }
    }

    private mutating func pass(_ dp: DecisionPoint) {
        passedNames.insert(dp.name)
        state.passed.append(dp.name)
    }

    /// Zone edges, then passes in order. A pass can't be undone, so jitter never un-passes a turn.
    private mutating func advanceDecisionPoints() -> [NavEvent] {
        var events: [NavEvent] = []
        let along = state.along_m
        while let next = nextUnpassed() {
            let zoneStart = next.along - settings.zone_m, passAt = next.along + settings.turn_m
            if let zone = state.zone, zone != next.point.name {
                events.append(.zone(dp: zone, edge: "exit"))
                state.zone = nil
            }
            if along >= passAt {
                if state.zone == nil { events.append(.zone(dp: next.point.name, edge: "enter")) }
                events.append(.zone(dp: next.point.name, edge: "exit"))
                state.zone = nil
                pass(next.point)
                events.append(.dpPass(dp: next.point.name, line: state.line, via: "gps"))
                continue
            }
            if along >= zoneStart, state.zone == nil {
                state.zone = next.point.name
                events.append(.zone(dp: next.point.name, edge: "enter"))
            } else if along < zoneStart - settings.backtrackMax_m, state.zone == next.point.name {
                // Only a clear walk back closes the zone: GPS jitter at its edge would otherwise
                // log enter, exit, enter for one approach.
                state.zone = nil
                events.append(.zone(dp: next.point.name, edge: "exit"))
            }
            break
        }
        return events
    }

    /// The cue schedule before the next turning decision point (spec §5). Each entry fires once.
    private mutating func dueCues() -> [NavEvent] {
        guard !state.gpsLost, let next = nextUnpassed(), next.point.turn != .straight else { return [] }
        let distance = next.along - state.along_m
        guard distance >= 0 else { return [] }
        let speed = (state.speed_mps ?? 0) >= settings.standingSpeed_mps ? state.speed_mps! : settings.walkingSpeed_mps
        let seconds = distance / speed
        var events: [NavEvent] = []
        for (i, trigger) in settings.cueSchedule.enumerated() where !(firedCues[next.point.name]?.contains(i) ?? false) {
            let byTime = trigger.s.map { seconds <= $0 } ?? false
            let byDistance = trigger.m.map { distance <= $0 } ?? false
            if byTime || byDistance {
                firedCues[next.point.name, default: []].insert(i)
                events.append(.cue(dp: next.point.name, kind: "turn"))
            }
        }
        return events
    }

    private func isArrived(at position: LatLon) -> Bool {
        guard Geo.distance(position, leg.destination) <= settings.arrival_m,
              let path = leg.path(state.activePath) else { return false }
        // A loop starts at its destination: only count arrival on the second half.
        if let start = path.start, Geo.distance(start, leg.destination) <= settings.arrival_m {
            return state.along_m >= path.length / 2
        }
        return true
    }

    private mutating func updateSpeed(_ fix: Fix) {
        var sample = fix.spd >= 0 ? fix.spd : nil
        var dt = 1.0
        if let last = lastSpeedFix {
            dt = max(Double(fix.ms - last.ms) / 1000, 0.001)
            if sample == nil {
                sample = Geo.distance(LatLon(lat: last.lat, lon: last.lon), LatLon(lat: fix.lat, lon: fix.lon)) / dt
            }
        }
        lastSpeedFix = fix
        guard let sample else { return }
        guard let current = state.speed_mps, settings.speedSmoothing_s > 0 else {
            state.speed_mps = sample
            return
        }
        let alpha = 1 - exp(-dt / settings.speedSmoothing_s)
        state.speed_mps = current + alpha * (sample - current)
    }

    // MARK: Derived state

    private mutating func refresh(position: LatLon?) {
        guard let path = leg.path(state.activePath) else { return }
        let next = nextUnpassed()
        state.nextDecisionPoint = next?.point
        state.minutes = minutes(remaining: path.length - state.along_m)

        // An alternative is ahead until the walker passes where it leaves the path they follow.
        // Judged on that path: the alternative's own track stops moving once the walker is away
        // from it, and could keep it "ahead" all the way to the destination.
        var alternatives: [String: Int] = [:]
        for alt in leg.alternatives where alt.id != state.activePath {
            guard state.along_m < divergence(of: state.activePath, from: alt.id) else { continue }
            let along = tracks[alt.id]?.along ?? state.along_m
            alternatives[alt.id] = minutes(remaining: alt.path.length - along)
        }
        state.alternativeMinutes = alternatives

        guard let position, state.phase != .waitingForFix else {
            state.arrowTarget = nil
            state.arrowBearing = nil
            return
        }
        state.off_m = path.distance(to: position)
        let target: LatLon
        if state.phase == .offRoute {
            // The nearest point on the active path ahead of the last passed decision point.
            let lastPassed = decisionPoints[state.activePath]?.last { passedNames.contains($0.point.name) }?.along ?? 0
            target = path.project(position, within: lastPassed ... path.length)?.point ?? path.point(at: state.along_m)
        } else if let next {
            target = path.point(at: next.along + settings.exitLookahead_m)
        } else {
            target = leg.destination
        }
        state.arrowTarget = target
        state.arrowBearing = Geo.bearing(from: position, to: target)
    }

    private func minutes(remaining: Double) -> Int {
        max(1, Int((max(remaining, 0) / settings.walkingSpeed_mps / 60).rounded(.up)))
    }
}
