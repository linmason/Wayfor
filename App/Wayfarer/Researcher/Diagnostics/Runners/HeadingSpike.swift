@preconcurrency import CoreLocation
import GeoKit
import Observation
import StudyLog
import SwiftUI

/// Spike #6. Shows the live compass heading; Mason points the phone along a street whose bearing
/// he knows (read off a map) and records a sample. The result is the error per sample.
@Observable
final class HeadingSpike {
    struct Sample: Identifiable {
        let id = UUID()
        let expected: Double
        let trueHeading: Double
        let accuracy: Double
        var error: Double { Geo.signedAngle(from: expected, to: trueHeading) }
    }

    var expected_deg = 0
    private(set) var isRunning = false
    private(set) var samples: [Sample] = []

    private let log: SpikeLog
    private let location: SpikeLocation
    static let holder = "6-heading"

    var heading: CLHeading? { location.lastHeading }

    init(log: SpikeLog, location: SpikeLocation) {
        self.log = log
        self.location = location
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        // True heading needs a location fix.
        location.start(for: Self.holder)
        location.startHeading(for: Self.holder) { _ in }
        log.log(.heading, "start", [("available", .bool(SpikeLocation.headingAvailable))])
    }

    func stop() {
        guard isRunning else { return }
        location.stopHeading(for: Self.holder)
        location.stop(for: Self.holder)
        isRunning = false
        guard !samples.isEmpty else { return }
        let errors = samples.map { abs($0.error) }
        let mean = errors.reduce(0, +) / Double(errors.count)
        let worst = errors.max() ?? 0
        let summary = String(format: "%ld samples: mean error %.1f°, worst %.1f°", samples.count, mean, worst)
        log.result(.heading, summary: summary, [
            ("samples", .int(Int64(samples.count))), ("mean_abs_err_deg", .rounded(mean, places: 1)),
            ("max_abs_err_deg", .rounded(worst, places: 1)),
        ])
    }

    func recordSample() {
        guard let h = heading, h.trueHeading >= 0 else { return }
        let sample = Sample(expected: Double(expected_deg), trueHeading: h.trueHeading, accuracy: h.headingAccuracy)
        samples.append(sample)
        log.log(.heading, "sample", [
            ("expected_deg", .int(Int64(expected_deg))), ("true_deg", .rounded(h.trueHeading, places: 1)),
            ("mag_deg", .rounded(h.magneticHeading, places: 1)), ("acc", .rounded(h.headingAccuracy, places: 1)),
            ("err_deg", .rounded(sample.error, places: 1)),
        ])
    }
}

struct HeadingSpikeView: View {
    @Bindable var spike: HeadingSpike

    var body: some View {
        Form {
            SpikeHeader(check: .heading)
            if !SpikeLocation.headingAvailable {
                Section {
                    Label("This device has no compass.", systemImage: "exclamationmark.triangle")
                }
            }
            Section {
                if spike.isRunning {
                    Button("Stop and save the result", role: .destructive) { spike.stop() }
                } else {
                    Button("Start the compass") { spike.start() }
                }
            } footer: {
                Text("Hold the phone flat, top edge pointing along the street. Use 5 junctions with known street bearings.")
            }
            Section("Live") {
                SpikeStat(label: "True heading", value: spike.heading.map { $0.trueHeading >= 0 ? String(format: "%.1f°", $0.trueHeading) : "no fix yet" } ?? "–")
                SpikeStat(label: "Magnetic", value: spike.heading.map { String(format: "%.1f°", $0.magneticHeading) } ?? "–")
                SpikeStat(label: "Accuracy", value: spike.heading.map { String(format: "±%.0f°", $0.headingAccuracy) } ?? "–")
            }
            Section("Sample") {
                Stepper("Known bearing: \(spike.expected_deg)°", value: $spike.expected_deg, in: 0...359)
                Button("Record a sample") { spike.recordSample() }
                    .disabled(!spike.isRunning || (spike.heading?.trueHeading ?? -1) < 0)
                ForEach(spike.samples) { sample in
                    SpikeStat(label: "\(Int(sample.expected))°", value: String(format: "%+.1f° (±%.0f)", sample.error, sample.accuracy))
                }
            }
        }
    }
}
