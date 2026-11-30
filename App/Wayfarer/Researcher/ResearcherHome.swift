import SwiftUI

enum ResearcherRoute: Hashable {
    case diagnostics
    case spike(SpikeCheck)
    case packs
    case pack(String)
    case baseMap(String)
    case images(String)
    case preview(String)
    case session
    case simulate
    case testRuns
}

/// Researcher mode's home (spec §8).
struct ResearcherHome: View {
    @Environment(AppModel.self) private var model
    @Environment(StudyModel.self) private var study
    @State private var path: [ResearcherRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section("Study") {
                    NavigationLink(value: ResearcherRoute.packs) {
                        LabeledContent {
                            Text(study.packs.active?.name ?? "None active")
                        } label: {
                            Label("Site packs", systemImage: "shippingbox")
                        }
                    }
                    .accessibilityIdentifier("researcher.packs")
                    NavigationLink(value: ResearcherRoute.session) {
                        Label("Session and run sheet", systemImage: "list.number")
                    }
                    .accessibilityIdentifier("researcher.session")
                    NavigationLink(value: ResearcherRoute.simulate) {
                        Label("Simulate a walk", systemImage: "figure.walk.motion")
                    }
                    .accessibilityIdentifier("researcher.simulate")
                    NavigationLink(value: ResearcherRoute.testRuns) {
                        Label("Test runs", systemImage: "doc.text.magnifyingglass")
                    }
                    .accessibilityIdentifier("researcher.testRuns")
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
                case .packs: PacksView()
                case .pack(let id): PackDetailView(id: id)
                case .baseMap(let id): BaseMapView(id: id)
                case .images(let id): JunctionImagesView(id: id)
                case .preview(let id): RenderPreviewView(id: id)
                case .session: SessionView()
                case .simulate: SimulateView()
                case .testRuns: TestRunsView()
                }
            }
        }
        .onAppear {
            if let check = model.takePendingSpike() {
                path = [.diagnostics, .spike(check)]
            }
        }
    }
}
