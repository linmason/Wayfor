import NavEngine
import SitePack
import StudyLog
import SwiftUI
import UIKit

/// Participant mode during a leg: the participant views (spec §4) for a Wayfarer leg. The way out: a 3 s two-finger long-press in the top-left corner, then the passcode,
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
                if runner.app == .wayfarer, let participant = study.participant {
                    ParticipantShell(model: participant)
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
///
/// The participant views have their own buttons in that corner (the next turns' back button), so
/// the gate doesn't take touches itself: its recognisers sit on the window, listen only inside
/// the corner, and let every touch through until the 3 s press is recognised.
struct CornerGate: UIViewRepresentable {
    let allowOneFinger: Bool
    let action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(action: action) }

    func makeUIView(context: Context) -> GateView {
        let view = GateView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        let coordinator = context.coordinator
        coordinator.gate = view
        let two = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.fired(_:)))
        two.numberOfTouchesRequired = 2
        view.recognizers.append(two)
        if allowOneFinger {
            view.recognizers.append(UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.fired(_:))))
        }
        for recognizer in view.recognizers {
            recognizer.minimumPressDuration = 3
            recognizer.delegate = coordinator
        }
        return view
    }

    func updateUIView(_ uiView: GateView, context: Context) {
        context.coordinator.action = action
    }

    /// Moves its recognisers onto whichever window it is in.
    final class GateView: UIView {
        var recognizers: [UILongPressGestureRecognizer] = []

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            for recognizer in recognizers {
                recognizer.view?.removeGestureRecognizer(recognizer)
                newWindow?.addGestureRecognizer(recognizer)
            }
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var action: () -> Void
        weak var gate: GateView?
        init(action: @escaping () -> Void) { self.action = action }

        @objc func fired(_ recognizer: UILongPressGestureRecognizer) {
            if recognizer.state == .began { action() }
        }

        /// Only touches in the corner, and only while nothing (the passcode, the panel) covers the walk.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let gate, let window = gate.window, window.rootViewController?.presentedViewController == nil else { return false }
            return gate.bounds.contains(touch.location(in: gate))
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}
