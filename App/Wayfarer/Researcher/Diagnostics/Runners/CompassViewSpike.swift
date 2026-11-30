@preconcurrency import CoreLocation
import GeoKit
import MapKit
import Observation
import SitePack
import StudyLog
import SwiftUI
import UIKit

/// Spike #7. A heading-up live 3D view in a circle, as compass mode's inner ring will be, for
/// 11 minutes: smoothness and lag are judged by eye and Instruments, and the check logs the
/// heading update rate, battery and thermal state every 30 s.
///
/// Two camera modes: our own (the true heading smoothed over `headingSmoothing_s`), and MapKit's
/// built-in heading-up follow, as a baseline.
@Observable
final class CompassViewSpike {
    enum Mode: String, CaseIterable, Identifiable {
        case smoothed
        case mapKitFollow
        var id: String { rawValue }
        var label: String { self == .smoothed ? "Our smoothing" : "MapKit follow" }
    }

    var mode: Mode = .smoothed
    var duration_min = 11
    var distance_m = 260.0
    var pitch_deg = 30.0
    /// Debug-only stand-in for the compass on the Simulator (build plan, Phase 4).
    var debugHeading = 0.0
    private(set) var isRunning = false
    private(set) var startedAt: Date?
    private(set) var smoothedHeading = 0.0
    private(set) var headingUpdates = 0
    private(set) var batteryStart: Float = -1
    var position: MapCameraPosition = .automatic

    private let log: SpikeLog
    private let location: SpikeLocation
    @ObservationIgnored private var smoother = HeadingSmoother(timeConstant_s: SiteSettings.defaults.headingSmoothing_s)
    @ObservationIgnored private var lastSample: ContinuousClock.Instant?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var frameTimer: Timer?
    static let holder = "7-compass-view"
    static let fallbackCentre = CLLocationCoordinate2D(latitude: 59.911459, longitude: 10.743129)

    init(log: SpikeLog, location: SpikeLocation) {
        self.log = log
        self.location = location
    }

    var usesDebugHeading: Bool {
        #if DEBUG
        !SpikeLocation.headingAvailable
        #else
        false
        #endif
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        startedAt = Date()
        headingUpdates = 0
        smoother.reset()
        UIDevice.current.isBatteryMonitoringEnabled = true
        batteryStart = UIDevice.current.batteryLevel
        UIApplication.shared.isIdleTimerDisabled = true
        location.start(for: Self.holder)
        location.startHeading(for: Self.holder) { [weak self] heading in self?.onHeading(heading) }
        log.log(.compassView, "start", [("mode", .string(mode.rawValue)), ("distance_m", .double(distance_m)),
                                        ("pitch_deg", .double(pitch_deg)), ("battery", .rounded(Double(batteryStart), places: 3))])
        applyMode()

        // Camera at 30 Hz in our mode.
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.frame() }
        }
        RunLoop.main.add(timer, forMode: .common)
        frameTimer = timer

        let minutes = duration_min
        task = Task { [weak self] in
            var elapsed = 0
            while elapsed < minutes * 60 {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled, let self else { return }
                elapsed += 30
                self.logStatus()
            }
            self?.stop(reason: "duration")
        }
    }

    func stop(reason: String = "researcher") {
        guard isRunning else { return }
        task?.cancel()
        task = nil
        frameTimer?.invalidate()
        frameTimer = nil
        location.stopHeading(for: Self.holder)
        location.stop(for: Self.holder)
        UIApplication.shared.isIdleTimerDisabled = false
        isRunning = false
        let minutes = startedAt.map { Date().timeIntervalSince($0) / 60 } ?? 0
        let batteryEnd = UIDevice.current.batteryLevel
        let drop = batteryStart >= 0 && batteryEnd >= 0 ? Double(batteryStart - batteryEnd) * 100 : .nan
        let hz = minutes > 0 ? Double(headingUpdates) / (minutes * 60) : 0
        let summary = String(format: "%@, %.1f min: battery −%.0f%%, heading %.1f Hz, thermal %@",
                             mode.label, minutes, drop, hz, Self.thermalName)
        log.result(.compassView, summary: summary, [
            ("mode", .string(mode.rawValue)), ("minutes", .rounded(minutes, places: 2)),
            ("battery_drop_pct", .rounded(drop, places: 1)), ("heading_hz", .rounded(hz, places: 2)),
            ("thermal", .string(Self.thermalName)), ("reason", .string(reason)),
        ])
    }

    func applyMode() {
        switch mode {
        case .mapKitFollow:
            position = .userLocation(followsHeading: true, fallback: .camera(camera(heading: 0)))
        case .smoothed:
            position = .camera(camera(heading: smoothedHeading))
        }
    }

    private func onHeading(_ heading: CLHeading) {
        guard heading.trueHeading >= 0 else { return }
        headingUpdates += 1
        sample(heading.trueHeading)
    }

    private func sample(_ degrees: Double) {
        let now = ContinuousClock.now
        let dt = lastSample.map { Double(LegClock.milliseconds(now - $0)) / 1000 } ?? 0
        lastSample = now
        smoothedHeading = smoother.update(heading: degrees, dt_s: dt)
    }

    private func frame() {
        if usesDebugHeading { sample(debugHeading) }
        guard mode == .smoothed else { return }
        position = .camera(camera(heading: smoothedHeading))
    }

    private func camera(heading: Double) -> MapCamera {
        let centre = location.lastFix?.coordinate ?? Self.fallbackCentre
        return MapCamera(centerCoordinate: centre, distance: distance_m, heading: heading, pitch: pitch_deg)
    }

    private func logStatus() {
        log.log(.compassView, "status", [
            ("heading_updates", .int(Int64(headingUpdates))), ("battery", .rounded(Double(UIDevice.current.batteryLevel), places: 3)),
            ("thermal", .string(Self.thermalName)), ("app", .string(UIApplication.shared.applicationState.logName)),
        ])
    }

    static var thermalName: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }
}

struct CompassViewSpikeView: View {
    @Bindable var spike: CompassViewSpike

    var body: some View {
        Form {
            SpikeHeader(check: .compassView)
            Section {
                Picker("Camera", selection: $spike.mode) {
                    ForEach(CompassViewSpike.Mode.allCases) { Text($0.label).tag($0) }
                }
                .onChange(of: spike.mode) { _, _ in spike.applyMode() }
                Stepper("Duration: \(spike.duration_min) min", value: $spike.duration_min, in: 1...30).disabled(spike.isRunning)
                LabeledContent("Distance \(Int(spike.distance_m)) m") {
                    Slider(value: $spike.distance_m, in: 100...600, step: 20)
                }
                LabeledContent("Pitch \(Int(spike.pitch_deg))°") {
                    Slider(value: $spike.pitch_deg, in: 0...60, step: 5)
                }
                if spike.usesDebugHeading {
                    LabeledContent("Debug heading \(Int(spike.debugHeading))°") {
                        Slider(value: $spike.debugHeading, in: 0...359, step: 1)
                    }
                }
                if spike.isRunning {
                    Button("Stop and save the result", role: .destructive) { spike.stop() }
                } else {
                    Button("Start") { spike.start() }
                }
            } footer: {
                Text("Walk with the phone held up, turning at junctions. Record with Instruments (Core Animation, Energy Log) at the same time.")
            }
            Section("Inner ring") {
                Map(position: $spike.position, interactionModes: []) {
                    UserAnnotation()
                }
                .mapStyle(.imagery(elevation: .realistic))
                .mapControlVisibility(.hidden)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                .frame(width: 280, height: 280)
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Live satellite view, heading up")
                SpikeStat(label: "Smoothed heading", value: String(format: "%.0f°", spike.smoothedHeading))
                SpikeStat(label: "Heading updates", value: "\(spike.headingUpdates)")
            }
        }
    }
}
