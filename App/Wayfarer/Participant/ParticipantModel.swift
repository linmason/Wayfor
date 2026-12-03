import CoreLocation
import GeoKit
import NavEngine
import Observation
import ParticipantPlan
import SitePack
import StudyLog
import SwiftUI

/// The participant side of a Wayfarer leg (spec §4): which view shows, the change in progress,
/// the compass heading, and the `view`, `tap` and `heading` events.
@Observable
final class ParticipantModel {
    let runner: LegRunner
    let settings: SiteSettings
    let areas: AreaSet?

    private(set) var view: ParticipantView = .overview
    /// Which view opened the next turns, so back returns there (V2.3).
    private(set) var nextTurnsOrigin: ParticipantView = .overview
    /// A change of view in progress (spec T1–T4).
    var transition: Transition?
    /// Bumped to reframe the overview: a pass, a route switch, or the north button (V1.1).
    private(set) var frameToken = 0
    /// Where each overview bubble sits on screen, for the bubble-to-strip morph (T2).
    var bubbleFrames: [String: CGRect] = [:]
    /// Each bubble's picture and the map's view at it, so the morph starts from what was on screen.
    var bubbleLooks: [String: BubbleLook] = [:]
    /// The compass ring and preview sheet on screen, for the ring-to-strip morph (T3).
    var ringFrame: CGRect = .zero
    var sheetFrame: CGRect = .zero
    /// The last few `view` events, for UI tests (`-WFUITestLog`).
    private(set) var viewLog: [String] = []

    // Heading (compass mode)
    private(set) var heading: Double?
    /// Where the walker's dot is drawn: on the route and steady through GPS jitter (`WalkerDot`).
    private(set) var walker: LatLon?
    @ObservationIgnored private var dot = WalkerDot()
    var headingOverride: Double?
    @ObservationIgnored private var smoother: HeadingSmoother
    @ObservationIgnored private var gate = HeadingLogGate()
    @ObservationIgnored private var lastHeadingInstant: ContinuousClock.Instant?
    @ObservationIgnored private let compass = CompassHeading()
    @ObservationIgnored private var lastPassCount = 0
    @ObservationIgnored private var lastPath = "main"

    struct Transition: Equatable {
        var from: ParticipantView
        var to: ParticipantView
        var via: ViewChange
        /// 0 = `from` fully shown, 1 = `to`.
        var progress: Double
        /// Whether a finger is driving it (otherwise it is animating).
        var interactive: Bool
    }

    init(runner: LegRunner, settings: SiteSettings, areas: AreaSet?) {
        self.runner = runner
        self.settings = settings
        self.areas = areas
        smoother = HeadingSmoother(timeConstant_s: settings.headingSmoothing_s)
    }

    var leg: RouteLeg { runner.routeLeg }
    var nav: NavState? { runner.nav }
    /// Seconds between fixes on screen: 1 s live, shorter on a sped-up simulated walk.
    var fixInterval: Double { runner.isSimulated ? 1 / max(runner.speed, 1) : 1 }

    /// Called whenever the engine state changes: reframes on a pass or a route switch.
    func navChanged() {
        guard let nav else { return }
        dot.update(leg: leg, state: nav, settings: settings)
        if dot.position != walker { walker = dot.position }
        if nav.passed.count != lastPassCount || nav.activePath != lastPath {
            lastPassCount = nav.passed.count
            lastPath = nav.activePath
            frameToken += 1
        }
        if view == .compass || transition?.to == .compass { useCourseWithoutCompass() }
    }

    /// No compass (Simulator): the replay's course stands in until the slider moves (build plan,
    /// Simulator stand-ins).
    private func useCourseWithoutCompass() {
        guard headingOverride == nil, !CompassHeading.available, let fix = nav?.lastFix, fix.crs >= 0 else { return }
        updateHeading(fix.crs, accuracy: -1)
    }

    // MARK: Taps and view changes

    func tap(_ target: String) {
        runner.recorder.log(.tap(target: target))
    }

    func reframe() {
        tap("north-btn")
        frameToken += 1
    }

    /// Starts an animated change (a tap or the back button).
    func begin(to: ParticipantView, via: ViewChange) {
        guard transition == nil, to != view else { return }
        transition = Transition(from: view, to: to, via: via, progress: 0, interactive: false)
        // Compass mode fades in already facing the right way.
        if to == .compass { useCourseWithoutCompass() }
        withAnimation(.spring(duration: 0.45)) { transition?.progress = 1 } completion: { [weak self] in self?.finish() }
    }

    /// A finger drives a change: progress follows the drag (T1).
    func drag(to: ParticipantView, via: ViewChange, progress: Double) {
        if transition == nil {
            guard to != view else { return }
            transition = Transition(from: view, to: to, via: via, progress: 0, interactive: true)
        }
        transition?.progress = progress
    }

    /// Letting go: past two thirds or a flick completes, otherwise it springs back and logs nothing.
    func release(velocity: Double) {
        guard let t = transition, t.interactive else { return }
        transition?.interactive = false
        if DragRule.completes(progress: t.progress, velocity: velocity) {
            withAnimation(.spring(duration: 0.35)) { transition?.progress = 1 } completion: { [weak self] in self?.finish() }
        } else {
            withAnimation(.spring(duration: 0.35)) { transition?.progress = 0 } completion: { [weak self] in self?.transition = nil }
        }
    }

    private func finish() {
        guard let t = transition, t.progress >= 1 else { return }
        if t.to == .nextTurns { nextTurnsOrigin = t.from }
        view = t.to
        transition = nil
        runner.recorder.log(.view(from: t.from.rawValue, to: t.to.rawValue, via: t.via.rawValue))
        viewLog = Array((viewLog + ["\(t.from.rawValue)>\(t.to.rawValue):\(t.via.rawValue)"]).suffix(5))
        if t.to == .compass { startCompass() } else if t.from == .compass { stopCompass() }
    }

    // MARK: Heading

    private func startCompass() {
        smoother.reset()
        compass.start { [weak self] heading, accuracy in self?.updateHeading(heading, accuracy: accuracy) }
    }

    private func stopCompass() {
        compass.stop()
        heading = nil
    }

    /// A raw true heading: smoothed over `headingSmoothing_s` (V3.2), logged at most 2 Hz.
    func updateHeading(_ raw: Double, accuracy: Double) {
        let now = ContinuousClock.now
        let dt = lastHeadingInstant.map { Double(LegClock.milliseconds(now - $0)) / 1000 } ?? 0
        lastHeadingInstant = now
        heading = smoother.update(heading: headingOverride ?? raw, dt_s: dt)
        let stamp = runner.recorder.stamp()
        if gate.allows(at: stamp.ms), let heading {
            runner.recorder.log(.heading(trueDeg: heading, acc: accuracy), at: stamp)
        }
    }

    /// The heading the compass view turns to.
    var displayHeading: Double { headingOverride ?? heading ?? 0 }
}

/// The phone's true heading, while compass mode is open.
final class CompassHeading: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var handler: ((Double, Double) -> Void)?

    /// The Simulator says it has a heading but never sends a real one, so it counts as having none.
    static var available: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        CLLocationManager.headingAvailable()
        #endif
    }

    override init() {
        super.init()
        manager.delegate = self
        manager.headingFilter = kCLHeadingFilterNone
    }

    func start(_ handler: @escaping (Double, Double) -> Void) {
        self.handler = handler
        if Self.available { manager.startUpdatingHeading() }
    }

    func stop() {
        manager.stopUpdatingHeading()
        handler = nil
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let heading = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        let accuracy = newHeading.headingAccuracy
        MainActor.assumeIsolated { handler?(heading, accuracy) }
    }
}
