import GeoKit
import SitePack
import SwiftUI

/// One pack: what to do with it, and its validation report (spec §8 steps 2–3).
struct PackDetailView: View {
    @Environment(StudyModel.self) private var study
    let id: String

    var body: some View {
        if let item = study.packs.installed.first(where: { $0.id == id }) {
            List {
                Section {
                    ReportBadge(report: item.report)
                    if item.isUsable {
                        if study.packs.active?.id == item.id {
                            Label("This is the active pack", systemImage: "checkmark.circle.fill")
                        } else {
                            Button("Use this pack", systemImage: "checkmark.circle") { study.packs.activate(item.id) }
                                .accessibilityIdentifier("pack.activate")
                        }
                    }
                    LabeledContent("SHA-256") { Text(item.sha256.prefix(16) + "…").monospaced() }
                }
                if item.isUsable {
                    PackPreparationSection(item: item)
                }
                ValidationReportSections(report: item.report, areas: item.areas, pack: item.pack)
            }
            .navigationTitle(item.name)
        } else {
            ContentUnavailableView("Pack removed", systemImage: "shippingbox")
        }
    }
}

/// Base map, images and preview: the steps after import (spec §8 step 3; B2, B3).
struct PackPreparationSection: View {
    @Environment(StudyModel.self) private var study
    let item: PackStore.Installed

    var body: some View {
        let specs = item.imageSpecs
        let missingTicks = item.checks.missing(specs).count
        Section {
            NavigationLink(value: ResearcherRoute.baseMap(item.id)) {
                LabeledContent("Base map", value: item.areas.map { "\($0.areas.count) areas" } ?? "Not prepared")
            }
            .accessibilityIdentifier("pack.baseMap")
            NavigationLink(value: ResearcherRoute.images(item.id)) {
                LabeledContent("Junction images", value: study.images.status(for: item))
            }
            .accessibilityIdentifier("pack.images")
            NavigationLink(value: ResearcherRoute.preview(item.id)) {
                LabeledContent("Preview", value: missingTicks == 0 ? "All \(specs.count) checked" : "\(missingTicks) of \(specs.count) to check")
            }
            .accessibilityIdentifier("pack.preview")
        } header: {
            Text("Prepare")
        } footer: {
            Text("A session can start once the base map is prepared and every junction is checked in the preview.")
        }
    }
}

/// The validation report: issues, then each leg (spec §8 step 2).
struct ValidationReportSections: View {
    let report: ValidationReport
    let areas: AreaSet?
    let pack: SitePack?

    var body: some View {
        if !report.issues.isEmpty {
            Section("Problems") {
                ForEach(Array(report.issues.enumerated()), id: \.offset) { _, issue in
                    IssueRow(issue: issue)
                }
            }
        }
        ForEach(report.legs, id: \.key) { leg in
            Section {
                LabeledContent("Length", value: "\(Int(leg.length_m.rounded())) m")
                ForEach(leg.decisionPoints, id: \.name) { dp in
                    LabeledContent(dp.name) {
                        Label("\(dp.turn.rawValue) \(Int(dp.turnAngle.rounded()))°", systemImage: Self.symbol(dp.turn))
                    }
                }
                ForEach(leg.alternatives, id: \.id) { alt in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(alt.id) (\(alt.type ?? "other")): +\(alt.extraMinutes) min")
                        if !alt.decisionPoints.isEmpty {
                            Text("Decision points: \(alt.decisionPoints.joined(separator: ", "))").font(.caption)
                        }
                        Text("Base-map areas near it: \(areasNear(alt.id, leg: leg.key))").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !leg.foils.isEmpty {
                    LabeledContent("Foils", value: leg.foils.joined(separator: ", "))
                }
            } header: {
                Text(leg.key)
            }
        }
    }

    private func areasNear(_ id: String, leg: String) -> String {
        guard let areas, let pack, let alt = pack.legs[leg]?.alternative(id) else { return "base map not prepared" }
        return AreaSet.describe(areas.near(alt.line, within: pack.settings.areaNear_m))
    }

    static func symbol(_ turn: Turn) -> String {
        switch turn {
        case .left: "arrow.turn.up.left"
        case .right: "arrow.turn.up.right"
        case .straight: "arrow.up"
        }
    }
}

struct IssueRow: View {
    let issue: ValidationIssue

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(issue.isError ? "Error \(issue.code)" : "Warning \(issue.code)").font(.caption.bold())
                Text(issue.message)
            }
        } icon: {
            Image(systemName: issue.isError ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(issue.isError ? .red : .orange)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("issue.\(issue.code)")
    }
}
