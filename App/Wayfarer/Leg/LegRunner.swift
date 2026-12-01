import CoreLocation
import Foundation
import NavEngine
import Observation
import Replay
import SitePack
import StudyLog
import UIKit

/// Runs one leg: live or simulated fixes go through the engine (Wayfarer legs) and the recorder
/// (both conditions), with the lock, app-state and battery events of spec §7 (both conditions).
///
/// A simulated leg runs on a sped-up clock: at ×5, `ms` advances five times as fast as real time,
/// so every line in its test-run log — replayed fixes, ticks, locks — shares one timeline.
@Observable
final class LegRunner {
    let name: String
    let app: StudyApp
    let routeLeg: RouteLeg
    let packSHA: String
    let isSimulated: Bool
    let speed: Double

    private(set) var nav: NavState?
    private(set) var assisted = false
    private(set) var isFlashing = false
    private(set) var isEnded = false
    private(set) var gpsLost = false
    private(set) var wozCount = 0
    private(set) var lastEvent: String?

    /// Called when the path or passed points change, so the session can save them for recovery.
    @ObservationIgnored var onProgress: ((_ path: String, _ passed: [String]) -> Void)?

    @ObservationIgnored private var engine: NavEngine?
    @ObservationIgnored let recorder: LegRecorder
    @ObservationIgnored private let live = LiveLocation()
    @ObservationIgnored private let replay: [ReplayStep]?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(name: String, app: StudyApp, routeLeg: RouteLeg, settings: SiteSettings, packSHA: String, url: URL,
         clock: LegClock = LegClock(), simulation: (steps: [ReplayStep], speed: Double)? = nil,
         restore: (path: String, passed: [String])? = nil) throws {
        self.name = name
        self.app = app
        self.routeLeg = routeLeg
        self.packSHA = packSHA
        isSimulated = simulation != nil
        speed = simulation?.speed ?? 1
        replay = simulation?.steps
        if app == .wayfarer {
            var engine = NavEngine(leg: routeLeg, settings: settings, start_ms: 0)
            if let restore { engine.restore(activePath: restore.path, passed: restore.passed) }
            self.engine = engine
            nav = engine.state
        }
        let factor = speed
        let now: (LegClock) -> (t: Date, ms: Int64) = { clock in
            let real = clock.stamp()
            guard factor != 1 else { return real }
            let ms = Int64((Double(real.ms) * factor).rounded())
            return (clock.startDate.addingTimeInterval(Double(ms) / 1000), ms)
        }
        // Wayfarer adds line, along_m and off_m to each loc; a control leg adds nothing (spec G3).
        weak var weakSelf: LegRunner?
        recorder = try LegRecorder(leg: name, url: url, clock: clock, gpsLoss_s: settings.gpsLoss_s,
                                   accuracyMax_m: settings.accuracyMax_m,
                                   enrich: app == .wayfarer ? { _ in MainActor.assumeIsolated { weakSelf?.engine?.state.locNav } } : nil,
                                   now: now)
        weakSelf = self
    }

    // MARK: Lifecycle

    /// `leg_start`, the 300 ms white flash with `sync_flash`, then fixes and events.
    func start(_ legStart: LegEvent) {
        recorder.log(legStart)
        isFlashing = true
        recorder.log(.syncFlash)
        tasks.append(Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            self?.isFlashing = false
        })
        begin()
    }

    /// The app was killed during the leg: same file, `app_restart`, carry on (spec §8 Recovery).
    func resume() {
        recorder.log(.appRestart)
        begin()
    }

    private func begin() {
        UIApplication.shared.isIdleTimerDisabled = true
        UIDevice.current.isBatteryMonitoringEnabled = true
        live.start { [weak self] location in
            guard let self, self.replay == nil else { return }
            let s = self.recorder.stamp()
            self.handle(Fix(t: location.timestamp, ms: s.ms, lat: location.coordinate.latitude, lon: location.coordinate.longitude,
                            acc: location.horizontalAccuracy, spd: location.speed, crs: location.course))
        }
        if let replay {
            let factor = speed, start = recorder.clock.startDate
            tasks.append(Task { @MainActor [weak self] in
                // The walk starts when this task does, which can be a second after the leg while
                // the app is still busy. Read the leg clock at the same moment, or every fix is
                // stamped that much (times the speed) before the events it causes.
                guard let offset = self?.recorder.stamp().ms else { return }
                let began = ContinuousClock.now
                for step in replay {
                    let due = began + .milliseconds(Int64(Double(step.ms) / factor))
                    try? await Task.sleep(until: due, clock: .continuous)
                    guard let self, !Task.isCancelled, !self.isEnded else { return }
                    if var fix = step.fix {
                        fix.ms += offset
                        fix.t = start.addingTimeInterval(Double(fix.ms) / 1000)
                        self.handle(fix)
                    }
                }
                // At the end the walker stands at the destination until the researcher ends the
                // leg, as a participant would, so GPS doesn't read as lost.
                guard var last = replay.last(where: { $0.fix != nil })?.fix else { return }
                last.spd = 0
                var ms = last.ms
                while !Task.isCancelled {
                    ms += 1000
                    try? await Task.sleep(until: began + .milliseconds(Int64(Double(ms) / factor)), clock: .continuous)
                    guard let self, !self.isEnded else { return }
                    last.ms = ms + offset
                    last.t = start.addingTimeInterval(Double(last.ms) / 1000)
                    self.handle(last)
                }
            })
        }
        tasks.append(Task { @MainActor [weak self] in
            var seconds = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !self.isEnded else { return }
                self.tick()
                seconds += 1
                if seconds % 60 == 0 { self.logBattery() }
            }
        })
        let center = NotificationCenter.default
        let watch: [(Notification.Name, LegEvent)] = [
            (UIApplication.protectedDataWillBecomeUnavailableNotification, .lock),
            (UIApplication.protectedDataDidBecomeAvailableNotification, .unlock),
            (UIApplication.didEnterBackgroundNotification, .appState("background")),
            (UIApplication.willEnterForegroundNotification, .appState("foreground")),
        ]
        for (name, event) in watch {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.recorder.log(event) }
            })
        }
        logBattery()
    }

    /// Battery level every 60 s; left out where it's unknown, as on the Simulator.
    private func logBattery() {
        let level = UIDevice.current.batteryLevel
        if level >= 0 { recorder.log(.battery(level: Double(level))) }
    }

    /// Ends the leg: `leg_end`, then everything stops.
    func end(reason: String) {
        guard !isEnded else { return }
        recorder.end(reason: reason, assisted: assisted)
        stop()
    }

    private func stop() {
        isEnded = true
        tasks.forEach { $0.cancel() }
        tasks = []
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        live.stop()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    // MARK: Inputs

    private func handle(_ fix: Fix) {
        let events = engine?.handle(fix) ?? []
        recorder.record(fix)
        log(events)
        gpsLost = recorder.gpsLost
        if let engine { nav = engine.state }
    }

    private func tick() {
        let now = recorder.stamp().ms
        _ = engine?.tick(at: now)
        recorder.tick()
        gpsLost = recorder.gpsLost
        if let engine { nav = engine.state }
    }

    /// A Wizard-of-Oz action from the leg panel (spec W1–W2). Every action flags the leg assisted.
    func apply(_ action: WozAction) {
        guard !isEnded else { return }
        if var engine {
            let events = engine.apply(action)
            self.engine = engine
            log(events)
            nav = engine.state
        } else {
            recorder.log(.woz(action: action.logName, dp: nil))
            lastEvent = "woz"
        }
        assisted = true
        wozCount = recorder.wozCount
    }

    private func log(_ events: [NavEvent]) {
        var progressed = false
        for event in events {
            // Cues are logged as intents until the cue player arrives in Phase 5.
            recorder.log(event.legEvent(cuePath: "none"))
            switch event {
            case .dpPass, .routeSwitch: progressed = true
            default: break
            }
            lastEvent = event.legEvent(cuePath: "none").name
        }
        if progressed, let state = engine?.state { onProgress?(state.activePath, state.passed) }
        wozCount = recorder.wozCount
    }
}
