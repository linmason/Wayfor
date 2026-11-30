import SitePack
import SwiftUI
import UniformTypeIdentifiers

/// Installed site packs and import (spec §8 step 1).
struct PacksView: View {
    @Environment(StudyModel.self) private var study
    @State private var importing = false
    @State private var problem: String?

    var body: some View {
        List {
            Section {
                ForEach(study.packs.installed) { item in
                    NavigationLink(value: ResearcherRoute.pack(item.id)) {
                        PackRow(item: item, isActive: item.id == study.packs.active?.id)
                    }
                    .accessibilityIdentifier("pack.\(item.id)")
                }
                .onDelete { offsets in
                    for i in offsets { study.packs.remove(study.packs.installed[i].id) }
                }
                if study.packs.installed.isEmpty {
                    Text("No site packs yet.").foregroundStyle(.secondary)
                }
            } header: {
                Text("Installed")
            } footer: {
                Text("A pack is a folder or a zip with site.json and the route GPX files (docs/site-pack-format.md). Packs with errors are kept so their report can be read, but can't be used.")
            }

            Section {
                Button("Import a pack from Files…", systemImage: "square.and.arrow.down") { importing = true }
                    .accessibilityIdentifier("packs.import")
                Button("Install the Oslo dev pack", systemImage: "shippingbox") { install("oslo-dev") }
                    .accessibilityIdentifier("packs.installDev")
            } footer: {
                Text("A zip sent with AirDrop opens the app and installs too.")
            }
        }
        .navigationTitle("Site packs")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.zip, .folder]) { result in
            switch result {
            case .success(let url):
                do { try study.packs.install(from: url) } catch { problem = error.localizedDescription }
            case .failure(let error):
                problem = error.localizedDescription
            }
        }
        .alert("Import failed", isPresented: .constant(problem != nil), presenting: problem) { _ in
            Button("OK") { problem = nil }
        } message: { Text($0) }
    }

    private func install(_ name: String) {
        do { try study.packs.installBundled(name) } catch { problem = error.localizedDescription }
    }
}

struct PackRow: View {
    let item: PackStore.Installed
    let isActive: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(item.name).font(.headline)
                if isActive {
                    Label("Active", systemImage: "checkmark.circle.fill")
                        .labelStyle(.titleAndIcon).font(.caption).foregroundStyle(.tint)
                }
            }
            ReportBadge(report: item.report)
            Text("\(item.siteID) · \(item.sha256.prefix(8))").font(.caption).foregroundStyle(.secondary).monospaced()
        }
        .accessibilityElement(children: .combine)
    }
}

/// Errors and warnings at a glance, with an icon and words as well as colour (V0.2).
struct ReportBadge: View {
    let report: ValidationReport

    var body: some View {
        if !report.errors.isEmpty {
            Label("Blocked: \(report.errors.count) \(report.errors.count == 1 ? "error" : "errors")", systemImage: "xmark.octagon.fill")
                .foregroundStyle(.red).font(.subheadline)
        } else if !report.warnings.isEmpty {
            Label("Usable: \(report.warnings.count) \(report.warnings.count == 1 ? "warning" : "warnings")", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange).font(.subheadline)
        } else {
            Label("Valid: no errors or warnings", systemImage: "checkmark.seal.fill")
                .foregroundStyle(.green).font(.subheadline)
        }
    }
}
