@preconcurrency import CoreLocation
import Observation
import StudyLog
import SwiftUI
import UIKit

/// Spike #3. Logs every fix for 15 minutes into its own JSONL file while Google Maps (or any other
/// app) is in front, and reports the largest gap between fixes. Pass: no gap over 2 s.
@Observable
final class BackgroundLoggingSpike {
    var duration_min = 15
    private(set) var isRunning = false
    private(set) var fixes = 0
    private(set) var maxGap_ms: Int64 = 0
    private(set) var gapsOver2s = 0
    private(set) var startedAt: Date?
    private(set) var appState = "active"
    private(set) var fileName: String?

    private let log: SpikeLog
    private let location: SpikeLocation
    @ObservationIgnored private var writer: JSONLWriter?
    @ObservationIgnored private var clock = LegClock()
    @ObservationIgnored private var lastFixInstant: ContinuousClock.Instant?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    static let holder = "3-bg-logging"
    static let leg = "spike-bg"

    init(log: SpikeLog, location: SpikeLocation) {
        self.log = log
        self.location = location
    }

    func start() {
        guard !isRunning else { return }
        let stamp = Date().formatted(.iso8601).replacingOccurrences(of: ":", with: "")
        let name = "bglog-\(stamp).jsonl"
        do {
            writer = try JSONLWriter(url: log.subfolder("bglog").appending(path: name))
        } catch {
            log.log(.backgroundLogging, "error", [("text", .string(String(describing: error)))])
            return
        }
        fileName = name
        clock = LegClock()
        fixes = 0
        maxGap_ms = 0
        gapsOver2s = 0
        lastFixInstant = nil
        startedAt = Date()
        isRunning = true
        write("leg_start", [("sim", false), ("duration_min", .int(Int64(duration_min)))])
        log.log(.backgroundLogging, "start", [("file", .string(name)), ("duration_min", .int(Int64(duration_min)))])

        location.start(for: Self.holder) { [weak self] fix in self?.handle(fix) }
        observeAppState()
        let minutes = duration_min
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(minutes * 60))
            guard !Task.isCancelled else { return }
            self?.stop(reason: "duration")
        }
    }

    func stop(reason: String = "researcher") {
        guard isRunning else { return }
        timer?.cancel()
        timer = nil
        location.stop(for: Self.holder)
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        let elapsed_s = startedAt.map { Date().timeIntervalSince($0) } ?? 0
        let hz = elapsed_s > 0 ? Double(fixes) / elapsed_s : 0
        write("leg_end", [("reason", .string(reason))])
        writer?.flush()
        let failures = writer?.stats.failures ?? 0
        writer = nil
        isRunning = false

        let pass = maxGap_ms <= 2000 && fixes > 0
        let summary = String(format: "%@: %ld fixes in %.1f min (%.2f Hz), largest gap %.1f s, %ld gaps over 2 s",
                             pass ? "Pass" : "Fail", fixes, elapsed_s / 60, hz, Double(maxGap_ms) / 1000, gapsOver2s)
        log.result(.backgroundLogging, summary: summary, [
            ("pass", .bool(pass)), ("fixes", .int(Int64(fixes))), ("duration_s", .rounded(elapsed_s, places: 1)),
            ("hz", .rounded(hz, places: 3)), ("max_gap_ms", .int(maxGap_ms)), ("gaps_over_2s", .int(Int64(gapsOver2s))),
            ("write_failures", .int(Int64(failures))), ("file", .string(fileName ?? "")), ("reason", .string(reason)),
        ])
    }

    /// Opens Google Maps walking navigation to a point 400 m north, so it is in front while logging.
    func openGoogleMaps() {
        let here = location.lastFix?.coordinate ?? CLLocationCoordinate2D(latitude: 59.9116, longitude: 10.7335)
        let destination = CLLocationCoordinate2D(latitude: here.latitude + 400 / 111_195, longitude: here.longitude)
        let url = GoogleMapsLinkSpike.navigationURL(to: destination)
        UIApplication.shared.open(url) { [weak self] ok in
            self?.log.log(.backgroundLogging, "gmaps_open", [("url", .string(url.absoluteString)), ("ok", .bool(ok))])
        }
    }

    private func handle(_ fix: CLLocation) {
        guard isRunning else { return }
        let now = ContinuousClock.now
        if let last = lastFixInstant {
            let gap = LegClock.milliseconds(now - last)
            maxGap_ms = max(maxGap_ms, gap)
            if gap > 2000 { gapsOver2s += 1 }
        }
        lastFixInstant = now
        fixes += 1
        write("loc", [
            ("lat", .rounded(fix.coordinate.latitude, places: 7)), ("lon", .rounded(fix.coordinate.longitude, places: 7)),
            ("acc", .rounded(fix.horizontalAccuracy, places: 1)), ("spd", .rounded(fix.speed, places: 2)),
            ("crs", .rounded(fix.course, places: 1)), ("app", .string(UIApplication.shared.applicationState.logName)),
        ])
    }

    private func observeAppState() {
        let center = NotificationCenter.default
        let names: [(Notification.Name, String)] = [
            (UIApplication.didEnterBackgroundNotification, "background"),
            (UIApplication.willEnterForegroundNotification, "foreground"),
        ]
        for (name, state) in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.appState = state
                    self?.write("app_state", [("state", .string(state))])
                }
            })
        }
    }

    private func write(_ ev: String, _ fields: [(String, JSONValue)]) {
        let (t, ms) = clock.stamp()
        writer?.append(LogLine(t: t, ms: ms, ev: ev, leg: Self.leg).appending(fields))
    }
}

struct BackgroundLoggingSpikeView: View {
    @Bindable var spike: BackgroundLoggingSpike

    var body: some View {
        Form {
            SpikeHeader(check: .backgroundLogging)
            Section {
                Stepper("Duration: \(spike.duration_min) min", value: $spike.duration_min, in: 1...30)
                    .disabled(spike.isRunning)
                if spike.isRunning {
                    Button("Open Google Maps navigation") { spike.openGoogleMaps() }
                    Button("Stop and save the result", role: .destructive) { spike.stop() }
                } else {
                    Button("Start logging") { spike.start() }
                }
            } footer: {
                Text("Start, then open Google Maps and walk or leave the phone. Come back when the time is up; the result is saved by itself.")
            }
            Section("Live") {
                if let started = spike.startedAt, spike.isRunning {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        SpikeStat(label: "Elapsed", value: Duration.seconds(context.date.timeIntervalSince(started)).formatted(.time(pattern: .minuteSecond)))
                    }
                }
                SpikeStat(label: "Fixes", value: "\(spike.fixes)")
                SpikeStat(label: "Largest gap", value: String(format: "%.1f s", Double(spike.maxGap_ms) / 1000))
                SpikeStat(label: "Gaps over 2 s", value: "\(spike.gapsOver2s)")
                SpikeStat(label: "App state", value: spike.appState)
                if let file = spike.fileName {
                    LabeledContent("File", value: "Spike/bglog/\(file)").font(.caption)
                }
            }
        }
    }
}
