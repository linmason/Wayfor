import SwiftUI

/// The researcher-only Diagnostics screen: one runner per week-1 spike risk. Results go to
/// spike.jsonl, which is shared from here.
struct DiagnosticsView: View {
    @Environment(DiagnosticsModel.self) private var diagnostics
    @State private var showNote = false
    @State private var noteText = ""

    var body: some View {
        let log = diagnostics.log
        List {
            Section {
                LabeledContent("spike.jsonl", value: "\(log.lineCount) lines")
                ShareLink(items: log.shareableFiles()) {
                    Label("Share spike files", systemImage: "square.and.arrow.up")
                }
                Button {
                    noteText = ""
                    showNote = true
                } label: {
                    Label("Add a note", systemImage: "square.and.pencil")
                }
                if let error = log.openError {
                    Text("The log could not be opened: \(error)").foregroundStyle(.red)
                }
            } footer: {
                Text("Run each check, then share the files back. Simulator: \(DeviceInfo.isSimulator ? "yes" : "no").")
            }

            Section("Checks") {
                ForEach(SpikeCheck.allCases) { check in
                    NavigationLink(value: ResearcherRoute.spike(check)) {
                        SpikeRow(check: check, result: log.lastResults[check])
                    }
                    .accessibilityIdentifier("spike.\(check.launchName)")
                }
            }
        }
        .navigationTitle("Diagnostics")
        .alert("Note for spike.jsonl", isPresented: $showNote) {
            TextField("What you saw", text: $noteText, axis: .vertical)
            Button("Save") {
                if !noteText.isEmpty { log.note(noteText) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

private struct SpikeRow: View {
    let check: SpikeCheck
    let result: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("#\(check.rawValue)")
                .font(.callout.monospacedDigit().weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 28, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(check.title)
                Text(result ?? check.place)
                    .font(.caption)
                    .foregroundStyle(result == nil ? .secondary : .primary)
                    .lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Opens the runner for one check.
struct SpikeRunnerView: View {
    let check: SpikeCheck
    @Environment(DiagnosticsModel.self) private var diagnostics

    var body: some View {
        Group {
            switch check {
            case .vibration: VibrationSpikeView(spike: diagnostics.vibration)
            case .liveActivity: LiveActivitySpikeView(spike: diagnostics.liveActivity)
            case .backgroundLogging: BackgroundLoggingSpikeView(spike: diagnostics.backgroundLogging)
            case .lockUnlock: LockSpikeView(spike: diagnostics.lockUnlock)
            case .flyover: FlyoverSpikeView(spike: diagnostics.flyover)
            case .heading: HeadingSpikeView(spike: diagnostics.heading)
            case .compassView: CompassViewSpikeView(spike: diagnostics.compassView)
            case .googleMapsLink: GoogleMapsLinkSpikeView(spike: diagnostics.googleMapsLink)
            case .mapboxOffline: MapboxOfflineSpikeView(spike: diagnostics.mapboxOffline)
            }
        }
        .navigationTitle("#\(check.rawValue) \(check.title)")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The header every runner shows: what it checks and where it gives a real answer.
struct SpikeHeader: View {
    let check: SpikeCheck

    var body: some View {
        Section {
            Text(check.question)
            LabeledContent("Runs on", value: check.place)
            if DeviceInfo.isSimulator && !check.runsOnSimulator {
                Label("This check needs the iPhone. On the Simulator it only shows the controls.", systemImage: "iphone")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
        }
    }
}

/// A large, readable live number for a runner.
struct SpikeStat: View {
    let label: String
    let value: String

    var body: some View {
        LabeledContent(label) {
            Text(value).monospacedDigit()
        }
    }
}
