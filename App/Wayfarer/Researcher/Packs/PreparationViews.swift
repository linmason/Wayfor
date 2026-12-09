import GeoKit
import MapKit
import SitePack
import SwiftUI

/// Base map: the offline region and the areas read from it (spec B2, B3).
struct BaseMapView: View {
    @Environment(StudyModel.self) private var study
    let id: String

    var body: some View {
        let item = study.packs.installed.first { $0.id == id }
        let prep = study.baseMap
        VStack(spacing: 0) {
            MapboxContainerView(container: prep.container)
                .frame(height: 280)
                .accessibilityLabel("Base map of the site")
            Form {
                Section {
                    if let progress = prep.progress {
                        ProgressView(value: progress) { Text(prep.status) }
                    } else {
                        Button("Prepare the base map", systemImage: "map") {
                            if let item { Task { await prep.prepare(item, packs: study.packs) } }
                        }
                        .disabled(item?.pack == nil)
                        .accessibilityIdentifier("baseMap.prepare")
                    }
                    if !prep.status.isEmpty { Text(prep.status).font(.callout) }
                    if let error = prep.lastError { Label(error, systemImage: "xmark.octagon.fill").foregroundStyle(.red) }
                } footer: {
                    Text("Downloads the site plus the pack's offlineMargin_m for offline use, then reads parks, water and busy areas from the map once.")
                }
                if let areas = item?.areas {
                    Section("Areas") {
                        ForEach(AreaSet.Kind.allCases, id: \.self) { kind in
                            LabeledContent(kind.rawValue.capitalized, value: "\(areas.areas.filter { $0.kind == kind }.count)")
                        }
                    }
                    .accessibilityIdentifier("baseMap.areas")
                }
            }
        }
        .navigationTitle("Base map")
    }
}

/// Renders every junction's three images, with progress (spec §6.3).
struct JunctionImagesView: View {
    @Environment(StudyModel.self) private var study
    let id: String

    var body: some View {
        let images = study.images
        if let item = study.packs.installed.first(where: { $0.id == id }) {
            let manifest = images.manifest(sha: item.sha256)
            List {
                Section {
                    if let progress = images.progress {
                        ProgressView(value: progress) { Text("Rendering \(images.current?.split(separator: "/").last ?? "")") }
                    } else {
                        Button("Render all images", systemImage: "photo.stack") { Task { await images.render(item) } }
                            .accessibilityIdentifier("images.render")
                    }
                    LabeledContent("Rendered", value: images.status(for: item))
                        .accessibilityIdentifier("images.status")
                    if let error = images.lastError { Label(error, systemImage: "xmark.octagon.fill").foregroundStyle(.red) }
                } footer: {
                    Text("Each junction is taken from the approach, from the same sources in the same order as the overview's windows: Apple Flyover (satellite with realistic elevation), then Mapbox Satellite. Without either, the base map or a plain backdrop marked \"No imagery\" stands in, so the overlay can be checked; those must be re-rendered or overridden before the field.")
                }
                Section("Junctions") {
                    ForEach(item.imageSpecs, id: \.key) { spec in
                        HStack {
                            JunctionImage(sha: item.sha256, spec: spec, variant: .bubble).frame(width: 56, height: 56)
                            VStack(alignment: .leading) {
                                Text(spec.key)
                                if let entry = manifest[spec.key] {
                                    Text(entry.override ? "Override" : entry.source?.label ?? "Render again")
                                        .font(.caption).foregroundStyle(entry.imagery ? Color.secondary : Color.orange)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Junction images")
        }
    }
}

/// One cached image, reloaded after each render.
struct JunctionImage: View {
    @Environment(StudyModel.self) private var study
    let sha: String
    let spec: JunctionImageSpec
    let variant: ImageVariant

    var body: some View {
        let _ = study.images.generation
        if let image = study.images.image(for: spec, variant: variant, sha: sha) {
            Image(uiImage: image).resizable().scaledToFit()
                .accessibilityLabel("\(variant.rawValue) image of \(spec.key)")
        } else {
            RoundedRectangle(cornerRadius: 6).fill(.quaternary)
                .overlay { Image(systemName: "photo").foregroundStyle(.secondary) }
                .accessibilityLabel("\(variant.rawValue) image of \(spec.key) not rendered")
        }
    }
}

/// Steps through every junction's bubble, strip and lock image beside a plain map with numbered
/// decision points; each junction is ticked when checked (spec §8 step 3).
struct RenderPreviewView: View {
    @Environment(StudyModel.self) private var study
    @Environment(AppModel.self) private var model
    let id: String
    @State private var index = 0

    var body: some View {
        if let item = study.packs.installed.first(where: { $0.id == id }), let pack = item.pack {
            let specs = item.imageSpecs
            if specs.isEmpty {
                ContentUnavailableView("No junctions", systemImage: "photo")
            } else {
                let spec = specs[min(index, specs.count - 1)]
                let checked = item.checks.checked.contains(spec.key)
                let entry = study.images.manifest(sha: item.sha256)[spec.key]
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("\(index + 1) of \(specs.count): \(spec.key)").font(.headline)
                            .accessibilityIdentifier("preview.title")
                        if spec.isDestination {
                            Label { Text("Destination") } icon: { DestinationDot(size: 18) }
                        } else {
                            Label("\(spec.decisionPoint.turn.rawValue) \(Int(spec.decisionPoint.turnAngle.rounded()))°",
                                  systemImage: ValidationReportSections.symbol(spec.decisionPoint.turn))
                        }
                        if let entry {
                            if !entry.imagery {
                                Label("\(entry.source?.label ?? "Old render"): this image can't be used in the field", systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                            } else if !entry.override, let source = entry.source {
                                Label(source.label, systemImage: source == .flyover ? "view.3d" : "photo")
                                    .foregroundStyle(.secondary)
                            }
                            if let note = entry.note {
                                Text(note).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        HStack(alignment: .top, spacing: 12) {
                            JunctionImage(sha: item.sha256, spec: spec, variant: .bubble).frame(width: 150, height: 150)
                            JunctionImage(sha: item.sha256, spec: spec, variant: .lock).frame(width: 110, height: 110)
                        }
                        JunctionImage(sha: item.sha256, spec: spec, variant: .strip).frame(maxWidth: .infinity)
                        // What compass mode's preview sheet uncovers as it is pulled down.
                        JunctionImage(sha: item.sha256, spec: spec, variant: .sheet).frame(maxWidth: .infinity)
                        PlainLegMap(leg: pack.legs[spec.routeLeg], highlight: spec.key, routeLeg: spec.routeLeg)
                            .frame(height: 260)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        Toggle(isOn: Binding(get: { checked }, set: { on in
                            var checks = item.checks
                            if on { checks.checked.insert(spec.key) } else { checks.checked.remove(spec.key) }
                            study.packs.saveChecks(checks, for: item.id)
                        })) {
                            Text("Checked: the junction reads clearly, shows no names, and the arrow is on the right exit")
                        }
                        .disabled(entry == nil || (entry?.imagery == false && !model.launch.acceptPlainImages))
                        .accessibilityIdentifier("preview.checked")
                        if model.launch.acceptPlainImages {
                            Button("Check every junction (test builds only)") {
                                study.packs.saveChecks(ImageChecks(packSHA256: item.sha256, checked: Set(specs.map(\.key))), for: item.id)
                            }
                            .accessibilityIdentifier("preview.checkAll")
                        }
                        HStack {
                            Button("Previous", systemImage: "chevron.left") { index = max(index - 1, 0) }.disabled(index == 0)
                            Spacer()
                            Button("Next", systemImage: "chevron.right") { index = min(index + 1, specs.count - 1) }
                                .disabled(index >= specs.count - 1)
                                .accessibilityIdentifier("preview.next")
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding()
                }
                .navigationTitle("Preview")
            }
        }
    }
}

/// A plain map of a leg: its line, alternatives and numbered decision points.
struct PlainLegMap: View {
    let leg: RouteLeg?
    let highlight: String
    let routeLeg: String

    var body: some View {
        Map(initialPosition: .automatic) {
            if let leg {
                MapPolyline(coordinates: leg.main.points.map(\.coordinate)).stroke(.blue, lineWidth: 4)
                ForEach(leg.alternatives, id: \.id) { alt in
                    MapPolyline(coordinates: alt.line.points.map(\.coordinate))
                        .stroke(.cyan, style: StrokeStyle(lineWidth: 3, dash: [6, 4]))
                }
                ForEach(Array((leg.decisionPoints + leg.alternatives.flatMap(\.decisionPoints)).enumerated()), id: \.offset) { i, dp in
                    Annotation(dp.name, coordinate: dp.coordinate.coordinate) {
                        Text("\(i + 1)")
                            .font(.caption.bold()).foregroundStyle(.white)
                            .padding(6)
                            .background(Circle().fill("\(routeLeg)-\(dp.name)" == highlight ? Color.orange : Color.blue))
                    }
                }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .accessibilityLabel("Map of \(routeLeg) with numbered decision points")
    }
}
