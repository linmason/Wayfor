import NavEngine
import SitePack
import StudyLog
import SwiftUI
import UIKit

/// Participant mode during a leg. Phase 4 replaces the Wayfarer content with the four views; the
/// way out stays the same: a 3 s two-finger long-press in the top-left corner, then the passcode,
/// opens the leg panel (spec §8). Nothing else here leads to researcher mode (AT13).
struct LegScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(StudyModel.self) private var study
    let runner: LegRunner
    @State private var askPasscode = false
    @State private var unlocked = false
    @State private var showPanel = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Group {
                if runner.app == .wayfarer {
                    WayfarerLegPlaceholder(runner: runner)
                } else {
                    ControlLegPlaceholder()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            CornerGate(allowOneFinger: model.launch.uiTestGate) { askPasscode = true }
                .frame(width: 110, height: 110)
                .accessibilityElement()
                .accessibilityIdentifier("leg.gate")
                .accessibilityHidden(!model.launch.uiTestGate)

            if runner.isFlashing {
                Color.white.ignoresSafeArea().accessibilityHidden(true)
            }
        }
        // The panel opens once the passcode screen has gone: a sheet presented while a cover is
        // still dismissing is dropped.
        .fullScreenCover(isPresented: $askPasscode, onDismiss: {
            if unlocked { showPanel = true }
            unlocked = false
        }) {
            PasscodeView(mode: .verify) { ok in
                unlocked = ok
                askPasscode = false
            }
        }
        .sheet(isPresented: $showPanel) {
            LegPanelView(runner: runner) { reason in
                showPanel = false
                study.endLeg(reason: reason)
                model.unlockResearcher()
            }
        }
    }
}

/// Stand-in for the participant views until Phase 4: the next junction's bubble, the minutes and
/// the turn. No metres, street or place names (V0.1); the turn has a word as well as an arrow (V0.2).
struct WayfarerLegPlaceholder: View {
    @Environment(StudyModel.self) private var study
    let runner: LegRunner

    var body: some View {
        let nav = runner.nav
        VStack(spacing: 20) {
            Spacer()
            if nav?.phase == .arrived {
                Label("Arrived", systemImage: "flag.checkered").font(.largeTitle.bold())
            } else if let dp = nav?.nextDecisionPoint {
                if let spec = JunctionImagePlan.specs(for: runner.routeLeg, settings: study.packs.active?.pack?.settings ?? .defaults)
                    .first(where: { $0.decisionPoint.name == dp.name }) {
                    JunctionImage(sha: runner.packSHA, spec: spec, variant: .bubble)
                        .frame(width: 240, height: 240)
                        .accessibilityLabel("The next junction")
                }
                Label(turnWord(dp.turn), systemImage: ValidationReportSections.symbol(dp.turn))
                    .font(.title2.bold())
                    .accessibilityIdentifier("leg.turn")
            }
            if let minutes = nav?.minutes, nav?.phase != .arrived {
                Text("\(minutes) min").font(.system(size: 56, weight: .bold, design: .rounded)).monospacedDigit()
                    .accessibilityLabel("\(minutes) minutes to go")
                    .accessibilityIdentifier("leg.minutes")
            }
            if (runner.gpsLost || nav?.gpsLost == true) && nav?.phase != .arrived {
                Label("Finding position", systemImage: "location.slash").foregroundStyle(.secondary)
            }
            if nav?.phase == .waitingForFix {
                Label("Waiting for position", systemImage: "location").foregroundStyle(.secondary)
            }
            Spacer()
            if runner.isSimulated {
                Text("Simulated walk ×\(Int(runner.speed))").font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("leg.simulated")
            }
        }
        .padding()
    }

    private func turnWord(_ turn: Turn) -> String {
        switch turn {
        case .left: "Turn left"
        case .right: "Turn right"
        case .straight: "Straight on"
        }
    }
}

/// A Google Maps leg logs in the background; the hand-off to Google Maps arrives in Phase 5.
struct ControlLegPlaceholder: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "map").font(.largeTitle).accessibilityHidden(true)
            Text("Google Maps leg").font(.title2.bold())
            Text("Logging in the background. The hand-off to Google Maps arrives in Phase 5.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
        }
        .padding()
    }
}

/// The leg panel (spec §8, W1–W2): end the leg, the Wizard-of-Oz actions, the assisted flag.
struct LegPanelView: View {
    let runner: LegRunner
    let onEnd: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Leg") {
                    LabeledContent("Leg", value: runner.name)
                    if let nav = runner.nav {
                        LabeledContent("State", value: nav.phase.rawValue)
                        LabeledContent("Next point", value: nav.nextDecisionPoint?.name ?? "–")
                        LabeledContent("Line", value: nav.line)
                    }
                    LabeledContent("Fallback actions", value: "\(runner.wozCount)")
                        .accessibilityIdentifier("panel.wozCount")
                    LabeledContent("Assisted", value: runner.assisted ? "Yes" : "No")
                        .accessibilityIdentifier("panel.assisted")
                }
                if runner.app == .wayfarer, let nav = runner.nav {
                    Section {
                        Button("Advance to the next decision point", systemImage: "forward.end") { runner.apply(.advance) }
                            .accessibilityIdentifier("panel.advance")
                        ForEach(runner.routeLeg.pathIDs, id: \.self) { id in
                            Button("Set the line to \(id)", systemImage: "arrow.triangle.branch") { runner.apply(.setLine(id)) }
                                .disabled(nav.activePath == id)
                                .accessibilityIdentifier("panel.line.\(id)")
                        }
                        Button("Fire the turn vibration now", systemImage: "iphone.radiowaves.left.and.right") { runner.apply(.fireCue) }
                            .accessibilityIdentifier("panel.cue")
                        if nav.held {
                            Button("Release the hold", systemImage: "play") { runner.apply(.release) }
                                .accessibilityIdentifier("panel.release")
                        } else {
                            Button("Hold the current state", systemImage: "pause") { runner.apply(.hold) }
                                .accessibilityIdentifier("panel.hold")
                        }
                    } header: {
                        Text("Fallback")
                    } footer: {
                        Text("For GPS failures only. Each action is logged and flags the leg as assisted.")
                    }
                }
                Section {
                    Button("Flag the leg as assisted", systemImage: "hand.raised") { runner.apply(.flagAssisted) }
                        .disabled(runner.assisted)
                        .accessibilityIdentifier("panel.assist")
                }
                Section {
                    Button("End the leg: arrived", systemImage: "flag.checkered") { onEnd("arrived") }
                        .accessibilityIdentifier("panel.endArrived")
                    Button("End the leg: stopped early", systemImage: "stop.circle", role: .destructive) { onEnd("stopped") }
                        .accessibilityIdentifier("panel.endStopped")
                }
            }
            .navigationTitle("Leg panel")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Back to the walk") { dismiss() }.accessibilityIdentifier("panel.close")
                }
            }
        }
    }
}

/// The hidden corner: a 3 s two-finger long-press. With `-WFUITestGate` (Debug), a one-finger
/// press works too, because UI tests can't press with two fingers.
struct CornerGate: UIViewRepresentable {
    let allowOneFinger: Bool
    let action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let two = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.fired(_:)))
        two.numberOfTouchesRequired = 2
        two.minimumPressDuration = 3
        view.addGestureRecognizer(two)
        if allowOneFinger {
            let one = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.fired(_:)))
            one.minimumPressDuration = 3
            view.addGestureRecognizer(one)
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.action = action
    }

    final class Coordinator: NSObject {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
        @objc func fired(_ recognizer: UILongPressGestureRecognizer) {
            if recognizer.state == .began { action() }
        }
    }
}
