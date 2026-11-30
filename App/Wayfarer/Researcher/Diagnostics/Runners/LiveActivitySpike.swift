import ActivityKit
import Observation
import StudyLog
import SwiftUI
import UIKit

/// Spike #2. Writes a ladder of test images of growing size to the App Group, steps a Live
/// Activity through them, then runs timed updates from the background. The widget records when
/// it renders each update (`LiveActivityProbe`), which gives the update latency.
@Observable
final class LiveActivitySpike {
    static let ladder_px = [120, 180, 240, 300, 360, 480, 600]
    static let holder = "2-live-activity"

    var step_s = 15
    var latencyUpdates = 10
    var largestShown_px = 0
    private(set) var isRunning = false
    private(set) var status = "Not run yet"
    private(set) var imageSizes: [Int: Int] = [:]
    private(set) var latencies_ms: [Int: Int64] = [:]
    private(set) var loadedSizes: [Int] = []
    private(set) var failedSizes: [Int] = []

    var activitiesEnabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    private let log: SpikeLog
    private let location: SpikeLocation
    /// Only the ID is kept here: `Activity` isn't `Sendable`, so the main actor can't hand its copy
    /// to `update`/`end`. `push` looks the activity up again in a nonisolated context instead.
    @ObservationIgnored private var activityID: String?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var updateTimes: [Int: Date] = [:]
    @ObservationIgnored private var seq = 0

    init(log: SpikeLog, location: SpikeLocation) {
        self.log = log
        self.location = location
    }

    func writeLadder() {
        guard let folder = AppGroup.spikeURL else {
            status = "The App Group isn't available, so the widget can't read images."
            return
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var sizes: [Int: Int] = [:]
        for px in Self.ladder_px {
            let data = Self.testImage(px: px).pngData() ?? Data()
            try? data.write(to: folder.appending(path: Self.imageName(px)), options: .atomic)
            sizes[px] = data.count
        }
        imageSizes = sizes
        status = "Wrote \(sizes.count) images to the App Group"
        log.log(.liveActivity, "ladder_written", Self.ladder_px.map { ("\($0)px_bytes", JSONValue.int(Int64(sizes[$0] ?? 0))) })
    }

    func start() {
        guard !isRunning else { return }
        guard activitiesEnabled else {
            status = "Live Activities are off for this app in Settings."
            return
        }
        if imageSizes.isEmpty { writeLadder() }
        LiveActivityProbe.clear()
        latencies_ms = [:]
        updateTimes = [:]
        loadedSizes = []
        failedSizes = []
        seq = 0
        isRunning = true
        location.start(for: Self.holder)
        log.log(.liveActivity, "start", [("step_s", .int(Int64(step_s))), ("latency_updates", .int(Int64(latencyUpdates)))])

        do {
            let state = makeState(px: Self.ladder_px[0])
            activityID = try Activity.request(attributes: WayfarerActivityAttributes(leg: "spike"),
                                              content: ActivityContent(state: state, staleDate: nil)).id
            updateTimes[state.seq] = Date()
        } catch {
            status = "Could not start: \(error)"
            log.log(.liveActivity, "error", [("text", .string(String(describing: error)))])
            stopLocation()
            return
        }

        let step = step_s, updates = latencyUpdates
        task = Task { [weak self] in
            guard let self else { return }
            // Ladder: one size per step.
            for px in Self.ladder_px.dropFirst() {
                try? await Task.sleep(for: .seconds(step))
                guard !Task.isCancelled else { return }
                await self.update(px: px)
            }
            // Latency: repeated updates at the largest size that loaded so far, or the smallest.
            for _ in 0..<updates {
                try? await Task.sleep(for: .seconds(step))
                guard !Task.isCancelled else { return }
                let px = self.largestLoaded() ?? Self.ladder_px[0]
                await self.update(px: px)
            }
            try? await Task.sleep(for: .seconds(3))
            await self.finish()
        }
        status = "Running: lock the phone and watch the lock screen"
    }

    func cancel() {
        task?.cancel()
        task = nil
        Task { await finish() }
    }

    func saveVisualResult() {
        log.result(.liveActivity, summary: summary(), [
            ("largest_shown_px", .int(Int64(largestShown_px))),
            ("loaded_px", .array(loadedSizes.map { .int(Int64($0)) })),
            ("failed_px", .array(failedSizes.map { .int(Int64($0)) })),
            ("max_latency_ms", latencies_ms.values.max().map { .int($0) } ?? .null),
            ("median_latency_ms", median(Array(latencies_ms.values)).map { .int($0) } ?? .null),
        ])
    }

    private func summary() -> String {
        let maxLatency = latencies_ms.values.max().map { "\($0) ms" } ?? "–"
        return "Largest shown \(largestShown_px) px; widget loaded \(loadedSizes.map(String.init).joined(separator: ", ")) px; worst latency \(maxLatency)"
    }

    private func update(px: Int) async {
        guard let activityID else { return }
        let state = makeState(px: px)
        updateTimes[state.seq] = Date()
        await Self.push(state, to: activityID, end: false)
        log.log(.liveActivity, "la_update", [("seq", .int(Int64(state.seq))), ("px", .int(Int64(px))),
                                             ("app", .string(UIApplication.shared.applicationState.logName))])
        readProbe()
    }

    private func finish() async {
        guard isRunning else { return }
        if let activityID {
            var final = makeState(px: largestLoaded() ?? Self.ladder_px[0])
            final.arrived = true
            await Self.push(final, to: activityID, end: true)
        }
        activityID = nil
        stopLocation()
        readProbe()
        isRunning = false
        status = summary()
        log.log(.liveActivity, "done", [("updates", .int(Int64(seq))), ("probe_records", .int(Int64(latencies_ms.count)))])
    }

    private func stopLocation() {
        location.stop(for: Self.holder)
        isRunning = false
    }

    /// Matches widget render records to updates: latency is the first render after each update.
    private func readProbe() {
        var loaded = Set<Int>(), failed = Set<Int>()
        for record in LiveActivityProbe.readAll() {
            if let px = record.imagePixels {
                if record.imageLoaded { loaded.insert(px) } else { failed.insert(px) }
            }
            if let sent = updateTimes[record.seq], latencies_ms[record.seq] == nil {
                latencies_ms[record.seq] = Int64(record.renderedAt.timeIntervalSince(sent) * 1000)
            }
        }
        loadedSizes = loaded.sorted()
        failedSizes = failed.subtracting(loaded).sorted()
    }

    private func largestLoaded() -> Int? { loadedSizes.max() }

    private nonisolated static func push(_ state: WayfarerActivityAttributes.ContentState, to id: String, end: Bool) async {
        guard let activity = Activity<WayfarerActivityAttributes>.activities.first(where: { $0.id == id }) else { return }
        let content = ActivityContent(state: state, staleDate: nil)
        if end {
            await activity.end(content, dismissalPolicy: .immediate)
        } else {
            await activity.update(content)
        }
    }

    private func makeState(px: Int) -> WayfarerActivityAttributes.ContentState {
        seq += 1
        return WayfarerActivityAttributes.ContentState(
            dpId: "DP\(seq % 6 + 1)", imageName: "Spike/\(Self.imageName(px))", minToTurn: seq % 5 + 1,
            minLeft: 12 - min(seq, 11), arrival: Date().addingTimeInterval(600), progress: Double(seq % 10) / 10,
            glyph: seq.isMultiple(of: 2) ? "arrow.turn.up.right" : "arrow.turn.up.left", altExtraMin: 3,
            arrived: false, seq: seq)
    }

    private func median(_ values: [Int64]) -> Int64? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }

    static func imageName(_ px: Int) -> String { "la-\(px).png" }

    /// A square test card: a gradient, a grid and its size in pixels, so it is easy to tell apart.
    static func testImage(px: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: px, height: px)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let colors = [UIColor.systemBlue.cgColor, UIColor.systemTeal.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.4).cgColor)
            cg.setLineWidth(1)
            for i in stride(from: 0, through: px, by: max(px / 8, 1)) {
                cg.move(to: CGPoint(x: i, y: 0)); cg.addLine(to: CGPoint(x: i, y: px))
                cg.move(to: CGPoint(x: 0, y: i)); cg.addLine(to: CGPoint(x: px, y: i))
            }
            cg.strokePath()
            let text = "\(px)" as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: CGFloat(px) / 4, weight: .bold), .foregroundColor: UIColor.white,
            ]
            let textSize = text.size(withAttributes: attributes)
            text.draw(at: CGPoint(x: (size.width - textSize.width) / 2, y: (size.height - textSize.height) / 2), withAttributes: attributes)
        }
    }
}

struct LiveActivitySpikeView: View {
    @Bindable var spike: LiveActivitySpike

    var body: some View {
        Form {
            SpikeHeader(check: .liveActivity)
            Section {
                LabeledContent("Live Activities", value: spike.activitiesEnabled ? "Enabled" : "Off in Settings")
                LabeledContent("App Group", value: AppGroup.isAvailable ? "OK" : "Not available")
                Stepper("Step every \(spike.step_s) s", value: $spike.step_s, in: 5...60).disabled(spike.isRunning)
                Stepper("Latency updates: \(spike.latencyUpdates)", value: $spike.latencyUpdates, in: 1...30).disabled(spike.isRunning)
                Button("Write the image ladder") { spike.writeLadder() }.disabled(spike.isRunning)
                if spike.isRunning {
                    Button("Stop", role: .destructive) { spike.cancel() }
                } else {
                    Button("Start the Live Activity") { spike.start() }
                }
                Text(spike.status).font(.callout).foregroundStyle(.secondary)
            } footer: {
                Text("Sizes: \(LiveActivitySpike.ladder_px.map(String.init).joined(separator: ", ")) px. Each test card shows its size. On the Simulator, lock with Device → Lock to see the layout.")
            }
            Section("Result") {
                SpikeStat(label: "Widget loaded", value: spike.loadedSizes.isEmpty ? "–" : spike.loadedSizes.map(String.init).joined(separator: ", "))
                SpikeStat(label: "Widget failed", value: spike.failedSizes.isEmpty ? "–" : spike.failedSizes.map(String.init).joined(separator: ", "))
                SpikeStat(label: "Worst latency", value: spike.latencies_ms.values.max().map { "\($0) ms" } ?? "–")
                Picker("Largest size you saw", selection: $spike.largestShown_px) {
                    Text("None").tag(0)
                    ForEach(LiveActivitySpike.ladder_px, id: \.self) { Text("\($0) px").tag($0) }
                }
                Button("Save the result") { spike.saveVisualResult() }
            }
        }
    }
}
