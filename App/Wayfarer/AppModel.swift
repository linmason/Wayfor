import Foundation
import Observation
import os
import Replay

/// App-wide state: which top-level screen shows, and the launch options.
@Observable
final class AppModel {
    enum Screen: Equatable {
        /// The start screen with the logo. The only screen reachable without the passcode.
        case start
        /// Researcher mode, behind the passcode (spec §8).
        case researcher
    }

    private(set) var screen: Screen = .start
    let launch: LaunchOptions
    let passcodes = PasscodeStore()
    let diagnostics = DiagnosticsModel()
    let study = StudyModel()
    /// A spike check to open straight away (`-WFRunSpike`, Debug only).
    private var pendingSpike: SpikeCheck?

    private let logger = Logger(subsystem: "wayfarer", category: "launch")

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        #if DEBUG
        launch = LaunchOptions.parse(arguments)
        #else
        launch = LaunchOptions()
        #endif
        applyLaunchOptions()
        // A leg the app was killed during carries on (spec §8 Recovery).
        study.resumeInterruptedLeg()
    }

    func unlockResearcher() {
        screen = .researcher
    }

    func lockResearcher() {
        screen = .start
    }

    /// Returns the launch-argument spike check once, then nil.
    func takePendingSpike() -> SpikeCheck? {
        defer { pendingSpike = nil }
        return pendingSpike
    }

    private func applyLaunchOptions() {
        for problem in launch.problems {
            logger.error("Launch argument ignored: \(problem, privacy: .public)")
        }
        if let code = launch.passcode {
            do {
                try passcodes.set(code)
            } catch {
                logger.error("-WFPasscode could not be stored: \(String(describing: error), privacy: .public)")
            }
        }
        switch launch.renderer {
        case .plain:
            study.images.renderer = PlainBackdropRenderer(reason: "-WFRenderer plain")
            study.stageImagery.mode = .none
        case .mapbox:
            study.images.renderer = MapboxBackdropRenderer(reason: "-WFRenderer mapbox")
            study.stageImagery.mode = .satellite
        case nil: break
        }
        if let pack = launch.installPack {
            do {
                let item = try study.packs.installBundled(pack)
                study.packs.activate(item.id)
            } catch {
                logger.error("-WFInstallPack \(pack, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        if launch.renderImages, let item = study.packs.active {
            Task { await study.images.render(item) }
        }
        if let sim = launch.autoSim {
            let faults = launch.simLeave.map { [SimulationPlan.Fault.leave(decisionPoint: $0.decisionPoint, distance_m: $0.distance_m)] }
            study.startSimulation(routeLeg: sim.routeLeg, plan: SimulationPlan(line: launch.simLine ?? "main", faults: faults ?? []),
                                  speed: sim.speed)
            if let error = study.lastError { logger.error("-WFAutoSim: \(error, privacy: .public)") }
        }
        if let name = launch.runSpike {
            if let check = SpikeCheck(launchName: name) {
                pendingSpike = check
                screen = .researcher
            } else {
                logger.error("-WFRunSpike \(name, privacy: .public): unknown check")
            }
        }
    }
}
