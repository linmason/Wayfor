import Replay
import SitePack
import StudyLog
import SwiftUI

/// Simulated walk (spec §9.1, S1–S5): a leg, the line taken, a speed and scripted faults.
/// Logged under Test runs, never in a session.
struct SimulateView: View {
    @Environment(StudyModel.self) private var study
    @State private var legKey = "A-out"
    @State private var line = "main"
    @State private var speed = 5.0
    @State private var noise = 5.0
    @State private var faults: [SimulationPlan.Fault] = []

    var body: some View {
        if let pack = study.packs.active?.pack {
            let leg = pack.legs[legKey]
            Form {
                Section {
                    Picker("Leg", selection: $legKey) {
                        ForEach(SitePack.legKeys, id: \.self) { Text($0).tag($0) }
                    }
                    .onChange(of: legKey) { line = "main"; faults = [] }
                    .accessibilityIdentifier("sim.leg")
                    Picker("Line", selection: $line) {
                        ForEach(leg?.pathIDs ?? ["main"], id: \.self) { Text($0).tag($0) }
                    }
                    .accessibilityIdentifier("sim.line")
                    Picker("Speed", selection: $speed) {
                        ForEach([1.0, 2, 5, 10], id: \.self) { Text("×\(Int($0))").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("sim.speed")
                    Stepper("GPS noise: \(Int(noise)) m", value: $noise, in: 0 ... 15)
                }
                Section {
                    ForEach(Array(faults.enumerated()), id: \.offset) { i, fault in
                        Text(describe(fault))
                            .swipeActions { Button("Remove", role: .destructive) { faults.remove(at: i) } }
                    }
                    Menu("Add a fault", systemImage: "plus") {
                        Button("Leave the route by 20 m at point 2") { faults.append(.leave(decisionPoint: 2, distance_m: 20)) }
                        Button("Stop 30 s at point 1") { faults.append(.stop(decisionPoint: 1, seconds: 30)) }
                        Button("Drop GPS 20 s at point 3") { faults.append(.dropGPS(decisionPoint: 3, seconds: 20)) }
                    }
                    .accessibilityIdentifier("sim.addFault")
                } header: {
                    Text("Faults")
                } footer: {
                    Text("Points are numbered along the chosen line: \(leg.map { $0.decisionPoints(onPath: line).map(\.point.name).joined(separator: ", ") } ?? "").")
                }
                Section {
                    Button("Start the simulated walk", systemImage: "play.circle.fill") {
                        study.startSimulation(routeLeg: legKey, plan: SimulationPlan(line: line, noiseSD_m: noise, faults: faults), speed: speed)
                    }
                    .accessibilityIdentifier("sim.start")
                } footer: {
                    Text("Live location keeps running too, so iOS keeps the app alive with the phone locked (S4). Open the leg panel from the top-left corner to end it.")
                }
            }
            .navigationTitle("Simulate")
        } else {
            ContentUnavailableView("No active site pack", systemImage: "shippingbox", description: Text("Install and choose a pack under Site packs."))
        }
    }

    private func describe(_ fault: SimulationPlan.Fault) -> String {
        switch fault {
        case let .leave(k, d): "Leave the route by \(Int(d)) m at point \(k)"
        case let .stop(k, s): "Stop \(Int(s)) s at point \(k)"
        case let .dropGPS(k, s): "Drop GPS \(Int(s)) s at point \(k)"
        }
    }
}

/// Simulated test runs: what each log holds, and sharing it (spec S5).
struct TestRunsView: View {
    @Environment(StudyModel.self) private var study

    var body: some View {
        List {
            let runs = study.sessions.testRuns()
            if runs.isEmpty { Text("No test runs yet.").foregroundStyle(.secondary) }
            ForEach(runs, id: \.self) { url in
                NavigationLink {
                    TestRunDetail(url: url)
                } label: {
                    Text(url.deletingPathExtension().lastPathComponent).monospaced()
                }
            }
        }
        .navigationTitle("Test runs")
    }
}

struct TestRunDetail: View {
    let url: URL

    var body: some View {
        let lines = ((try? String(contentsOf: url, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        let events = lines.compactMap { line -> String? in
            (try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])?["ev"] as? String
        }
        let counts = Dictionary(grouping: events, by: { $0 }).mapValues(\.count).sorted { $0.key < $1.key }
        List {
            Section("Events") {
                ForEach(counts, id: \.key) { name, count in
                    LabeledContent(name, value: "\(count)").accessibilityIdentifier("run.count.\(name)")
                }
            }
            Section("Last lines") {
                ForEach(Array(lines.suffix(30).enumerated()), id: \.offset) { _, line in
                    Text(line).font(.caption2.monospaced()).lineLimit(3)
                }
            }
        }
        .navigationTitle(url.deletingPathExtension().lastPathComponent)
        .toolbar { ShareLink(item: url) }
    }
}
