import SwiftUI

enum ResearcherRoute: Hashable {
    case diagnostics
    case spike(SpikeCheck)
}

/// Researcher mode's home (spec §8). Import, session set-up and simulation arrive in Phase 3.
struct ResearcherHome: View {
    @Environment(AppModel.self) private var model
    @State private var path: [ResearcherRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    upcoming("Site packs", systemImage: "shippingbox")
                    upcoming("Session and run sheet", systemImage: "list.number")
                    upcoming("Simulate a walk", systemImage: "figure.walk.motion")
                } header: {
                    Text("Study")
                } footer: {
                    Text("Import, validation, rendering, sessions and simulated walks arrive in Phase 3.")
                }

                Section("Week-1 spike") {
                    NavigationLink(value: ResearcherRoute.diagnostics) {
                        Label("Diagnostics", systemImage: "stethoscope")
                    }
                    .accessibilityIdentifier("researcher.diagnostics")
                }

                Section("This build") {
                    LabeledContent("App", value: DeviceInfo.appVersion)
                    LabeledContent("System", value: DeviceInfo.systemVersion)
                    LabeledContent("Device", value: DeviceInfo.model)
                    LabeledContent("Mapbox token", value: DeviceInfo.hasMapboxToken ? "Present" : "Missing")
                    LabeledContent("App Group", value: AppGroup.isAvailable ? AppGroup.identifier : "Not available")
                    LabeledContent("Dev pack", value: BundledDevPack.status)
                        .accessibilityIdentifier("researcher.devpack")
                }
            }
            .navigationTitle("Researcher")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Lock") { model.lockResearcher() }
                        .accessibilityLabel("Leave researcher mode")
                        .accessibilityIdentifier("researcher.lock")
                }
            }
            .navigationDestination(for: ResearcherRoute.self) { route in
                switch route {
                case .diagnostics: DiagnosticsView()
                case .spike(let check): SpikeRunnerView(check: check)
                }
            }
        }
        .onAppear {
            if let check = model.takePendingSpike() {
                path = [.diagnostics, .spike(check)]
            }
        }
    }

    private func upcoming(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .foregroundStyle(.secondary)
            .accessibilityHint("Not built yet")
    }
}
