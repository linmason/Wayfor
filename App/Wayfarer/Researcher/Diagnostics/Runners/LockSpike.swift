import Foundation
import notify
import Observation
import StudyLog
import SwiftUI
import UIKit

/// Spike #4. Runs four lock detectors side by side while location keeps the app alive, and
/// measures each one's lag behind the earliest detector for every lock and unlock:
///
/// - `protected_data`: `protectedDataWillBecomeUnavailable` / `DidBecomeAvailable` (iOS can delay
///   the lock one by about 10 s, which would fail AT7's 1 s).
/// - `darwin`: the `com.apple.springboard.lockstate` Darwin notification.
/// - `app_state`: `willResignActive` / `didBecomeActive` (only while the app is in front).
/// - `poll`: `isProtectedDataAvailable` every 250 ms.
///
/// It also writes a line to spike.jsonl at each event, to show that writes work while locked.
@Observable
final class LockSpike {
    enum Edge: String { case lock, unlock }

    struct Event: Identifiable {
        let id = UUID()
        let detector: String
        let edge: Edge
        let ms: Int64
    }

    struct Cycle: Identifiable {
        let id = UUID()
        let edge: Edge
        /// Lag behind the earliest detector, per detector, in ms.
        var lags: [String: Int64]
    }

    static let detectors = ["protected_data", "darwin", "app_state", "poll"]
    static let holder = "4-lock"
    /// Events of the same edge within this window belong to one lock or unlock.
    static let groupWindow_ms: Int64 = 15_000

    private(set) var isRunning = false
    private(set) var events: [Event] = []
    private(set) var cycles: [Cycle] = []

    private let log: SpikeLog
    private let location: SpikeLocation
    @ObservationIgnored private var clock = LegClock()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var darwinToken: Int32 = NOTIFY_TOKEN_INVALID
    @ObservationIgnored private var pollTimer: Timer?
    @ObservationIgnored private var lastPolledAvailable = true

    init(log: SpikeLog, location: SpikeLocation) {
        self.log = log
        self.location = location
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        events = []
        cycles = []
        clock = LegClock()
        location.start(for: Self.holder)
        log.log(.lockUnlock, "start")

        let center = NotificationCenter.default
        let pairs: [(Notification.Name, String, Edge)] = [
            (UIApplication.protectedDataWillBecomeUnavailableNotification, "protected_data", .lock),
            (UIApplication.protectedDataDidBecomeAvailableNotification, "protected_data", .unlock),
            (UIApplication.willResignActiveNotification, "app_state", .lock),
            (UIApplication.didBecomeActiveNotification, "app_state", .unlock),
        ]
        for (name, detector, edge) in pairs {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.record(detector, edge) }
            })
        }

        let status = notify_register_dispatch("com.apple.springboard.lockstate", &darwinToken, .main) { [weak self] token in
            var state: UInt64 = 0
            notify_get_state(token, &state)
            MainActor.assumeIsolated { self?.record("darwin", state != 0 ? .lock : .unlock) }
        }
        if status != UInt32(NOTIFY_STATUS_OK) {
            log.log(.lockUnlock, "darwin_unavailable", [("status", .int(Int64(status)))])
        }

        lastPolledAvailable = UIApplication.shared.isProtectedDataAvailable
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    func stop() {
        guard isRunning else { return }
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        if darwinToken != NOTIFY_TOKEN_INVALID {
            notify_cancel(darwinToken)
            darwinToken = NOTIFY_TOKEN_INVALID
        }
        pollTimer?.invalidate()
        pollTimer = nil
        location.stop(for: Self.holder)
        isRunning = false

        var fields: [(String, JSONValue)] = []
        var best: (name: String, worst: Int64)?
        for detector in Self.detectors {
            for edge in [Edge.lock, .unlock] {
                let lags = cycles.filter { $0.edge == edge }.map { $0.lags[detector] }
                let seen = lags.compactMap { $0 }
                fields.append(("\(detector)_\(edge.rawValue)", .object([
                    ("seen", .int(Int64(seen.count))), ("missed", .int(Int64(lags.count - seen.count))),
                    ("max_lag_ms", seen.max().map { .int($0) } ?? .null),
                ])))
            }
            let all = cycles.map { $0.lags[detector] }
            if all.allSatisfy({ $0 != nil }), let worst = all.compactMap({ $0 }).max(), worst <= 1000 {
                if best == nil || worst < best!.worst { best = (detector, worst) }
            }
        }
        let locks = cycles.filter { $0.edge == .lock }.count
        let unlocks = cycles.count - locks
        let failures = log.writeStats?.failures ?? 0
        let summary = "\(locks) locks, \(unlocks) unlocks; within 1 s every time: \(best.map { "\($0.name) (worst \($0.worst) ms)" } ?? "none"); write failures \(failures)"
        log.result(.lockUnlock, summary: summary, fields + [
            ("locks", .int(Int64(locks))), ("unlocks", .int(Int64(unlocks))),
            ("pick", best.map { .string($0.name) } ?? .null), ("write_failures", .int(Int64(failures))),
        ])
    }

    private func poll() {
        let available = UIApplication.shared.isProtectedDataAvailable
        if available != lastPolledAvailable {
            lastPolledAvailable = available
            record("poll", available ? .unlock : .lock)
        }
    }

    private func record(_ detector: String, _ edge: Edge) {
        let ms = clock.stamp().ms
        events.append(Event(detector: detector, edge: edge, ms: ms))
        log.log(.lockUnlock, "detector", [
            ("detector", .string(detector)), ("edge", .string(edge.rawValue)), ("ms_since_start", .int(ms)),
            ("app", .string(UIApplication.shared.applicationState.logName)),
            ("protected_data", .bool(UIApplication.shared.isProtectedDataAvailable)),
        ])
        rebuildCycles()
    }

    /// Groups events into locks and unlocks: same edge, within `groupWindow_ms` of the group's first event.
    private func rebuildCycles() {
        var result: [Cycle] = []
        var groupStart: Int64 = 0
        for event in events.sorted(by: { $0.ms < $1.ms }) {
            if let last = result.last, last.edge == event.edge, event.ms - groupStart <= Self.groupWindow_ms {
                if result[result.count - 1].lags[event.detector] == nil {
                    result[result.count - 1].lags[event.detector] = event.ms - groupStart
                }
            } else {
                groupStart = event.ms
                result.append(Cycle(edge: event.edge, lags: [event.detector: 0]))
            }
        }
        cycles = result
    }
}

struct LockSpikeView: View {
    let spike: LockSpike

    var body: some View {
        Form {
            SpikeHeader(check: .lockUnlock)
            Section {
                if spike.isRunning {
                    Button("Stop and save the result", role: .destructive) { spike.stop() }
                } else {
                    Button("Start") { spike.start() }
                }
            } footer: {
                Text("Start, then lock and unlock the phone 10 times, about 10 s each way. Try a few with the app in front and a few from the home screen. Then stop.")
            }
            Section("Locks and unlocks (lag behind the first detector)") {
                if spike.cycles.isEmpty {
                    Text("None yet").foregroundStyle(.secondary)
                }
                ForEach(Array(spike.cycles.enumerated()), id: \.element.id) { index, cycle in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(index + 1). \(cycle.edge.rawValue.capitalized)").font(.headline)
                        ForEach(LockSpike.detectors, id: \.self) { detector in
                            SpikeStat(label: detector, value: cycle.lags[detector].map { "+\($0) ms" } ?? "missed")
                                .font(.caption)
                        }
                    }
                }
            }
        }
    }
}
