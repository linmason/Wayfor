import StudyLog
import SwiftUI

/// Session set-up, then the run sheet and export (spec §8 steps 5–7).
struct SessionView: View {
    @Environment(StudyModel.self) private var study

    var body: some View {
        Group {
            if let session = study.session {
                RunSheetView(session: session)
            } else {
                SessionSetupView()
            }
        }
        .alert("Can't do that", isPresented: .constant(study.lastError != nil)) {
            Button("OK") { study.clearError() }
        } message: { Text(study.lastError ?? "") }
    }
}

struct SessionSetupView: View {
    @Environment(StudyModel.self) private var study
    @State private var participant = "P01"
    @State private var sequence: StudySequence = .s1

    static let participants = (1 ... 12).map { String(format: "P%02d", $0) }

    var body: some View {
        let blockers = study.blockers(for: study.packs.active)
        Form {
            Section {
                Picker("Participant", selection: $participant) {
                    ForEach(Self.participants, id: \.self) { Text($0).tag($0) }
                }
                .accessibilityIdentifier("setup.participant")
                .onChange(of: participant) { _, p in sequence = StudySequence.forParticipant(p) ?? sequence }
                Picker("Sequence", selection: $sequence) {
                    ForEach(StudySequence.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .accessibilityIdentifier("setup.sequence")
                LabeledContent("Blocks", value: sequence.blocks.map { "\($0.app == .wayfarer ? "Wayfarer" : "Google Maps") · Route \($0.route)" }.joined(separator: ", "))
            } header: {
                Text("New session")
            } footer: {
                Text("The sequence follows the study plan's schedule for the participant; change it only if the schedule says so.")
            }
            Section {
                LabeledContent("Site pack", value: study.packs.active?.name ?? "None")
                if blockers.isEmpty {
                    Label("Ready", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                } else {
                    ForEach(blockers, id: \.self) { Label($0, systemImage: "xmark.circle").foregroundStyle(.orange) }
                }
                Button("Create the session", systemImage: "plus.circle") { study.createSession(participant: participant, sequence: sequence) }
                    .disabled(!blockers.isEmpty)
                    .accessibilityIdentifier("setup.create")
            }
            let past = study.sessions.all()
            if !past.isEmpty {
                Section("Earlier sessions") {
                    ForEach(past, id: \.id) { s in
                        Button { study.openSession(s.id) } label: {
                            LabeledContent(s.id, value: s.isComplete ? "Complete" : "\(s.legs.filter(\.isDone).count) of \(s.legs.count) legs")
                        }
                    }
                }
            }
        }
        .navigationTitle("Session")
    }
}

struct RunSheetView: View {
    @Environment(StudyModel.self) private var study
    let session: SessionRecord
    @State private var exportURL: URL?
    @State private var check: SessionExporter.Check?
    @State private var exportError: String?

    var body: some View {
        List {
            Section {
                LabeledContent("Participant", value: session.participant)
                LabeledContent("Sequence", value: session.sequence.rawValue)
                LabeledContent("Site", value: session.site)
            }
            Section("Run sheet") {
                ForEach(session.legs, id: \.name) { leg in
                    LegRow(leg: leg, isNext: session.nextLeg?.name == leg.name) { study.startLeg(leg.name) }
                }
            }
            Section {
                Button("Export the session", systemImage: "square.and.arrow.up") { export() }
                    .accessibilityIdentifier("session.export")
                if let check {
                    Label("Export check: \(check.summary)", systemImage: check.ok ? "checkmark.seal.fill" : "xmark.octagon.fill")
                        .foregroundStyle(check.ok ? .green : .red)
                        .accessibilityIdentifier("session.exportCheck")
                }
                if let exportURL {
                    ShareLink(item: exportURL) { Label("Share \(exportURL.lastPathComponent)", systemImage: "square.and.arrow.up.on.square") }
                        .accessibilityIdentifier("session.share")
                }
                if let exportError { Label(exportError, systemImage: "xmark.octagon.fill").foregroundStyle(.red) }
            } header: {
                Text("Export")
            } footer: {
                Text(session.isComplete ? "All legs are done." : "Legs not walked yet are left out of the export.")
            }
            Section {
                Button("Close the session", systemImage: "xmark.circle") { study.closeSession() }
                    .accessibilityIdentifier("session.close")
            } footer: {
                Text("It stays on the phone and can be opened again from Session.")
            }
        }
        .navigationTitle(session.id)
    }

    private func export() {
        let folder = study.sessions.folder(for: session.id)
        check = SessionExporter.check(folder: folder, packSHA: study.packs.installed.first { $0.sha256 == session.packSHA256 }?.sha256 ?? "")
        do {
            exportURL = try SessionExporter.zip(folder: folder)
            exportError = nil
        } catch {
            exportError = "Zip failed: \(error.localizedDescription)"
        }
    }
}

struct LegRow: View {
    let leg: LegRecord
    let isNext: Bool
    let start: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(leg.name).font(.headline)
                Text("\(leg.app == .wayfarer ? "Wayfarer" : "Google Maps") · \(leg.routeLeg)").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if leg.isDone {
                VStack(alignment: .trailing) {
                    Label("Done", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    if leg.assisted { Text("Assisted · \(leg.fallbackCount) fallback").font(.caption).foregroundStyle(.orange) }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("leg.\(leg.name).done")
            } else if isNext {
                Button("Start leg", action: start)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("leg.\(leg.name).start")
            }
        }
    }
}
