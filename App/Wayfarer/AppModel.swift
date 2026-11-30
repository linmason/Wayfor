import Foundation
import Observation
import os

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
        if let pack = launch.installPack {
            logger.notice("-WFInstallPack \(pack, privacy: .public): pack import arrives in Phase 3")
        }
        if let sim = launch.autoSim {
            logger.notice("-WFAutoSim \(sim.routeLeg, privacy: .public) ×\(sim.speed): simulated walks arrive in Phase 3")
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
