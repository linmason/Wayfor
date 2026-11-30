import Foundation

/// Launch arguments for Simulator automation. They take effect in Debug builds only (CLAUDE.md).
///
/// - `-WFPasscode 000000`: sets the researcher passcode.
/// - `-WFInstallPack oslo-dev`: installs a bundled dev pack (Phase 3).
/// - `-WFAutoSim <routeLeg> <speed>`: starts a simulated walk at once, e.g. `-WFAutoSim A-out 5` (Phase 3).
/// - `-WFRunSpike <check>`: opens Diagnostics and runs one spike check, e.g. `-WFRunSpike flyover`.
nonisolated struct LaunchOptions: Equatable, Sendable {
    nonisolated struct AutoSim: Equatable, Sendable {
        var routeLeg: String
        var speed: Double
    }

    var passcode: String?
    var installPack: String?
    var autoSim: AutoSim?
    var runSpike: String?
    /// Arguments that were recognised but had a bad value, for the console.
    var problems: [String] = []

    static let allowedSpeeds: Set<Double> = [1, 2, 5, 10]

    static func parse(_ arguments: [String]) -> LaunchOptions {
        var options = LaunchOptions()
        var i = 0
        func value(at index: Int) -> String? {
            guard index < arguments.count, !arguments[index].hasPrefix("-WF") else { return nil }
            return arguments[index]
        }
        while i < arguments.count {
            switch arguments[i] {
            case "-WFPasscode":
                if let code = value(at: i + 1), code.count == 6, code.allSatisfy({ $0.isASCII && $0.isNumber }) {
                    options.passcode = code
                    i += 1
                } else {
                    options.problems.append("-WFPasscode needs 6 digits")
                }
            case "-WFInstallPack":
                if let id = value(at: i + 1) {
                    options.installPack = id
                    i += 1
                } else {
                    options.problems.append("-WFInstallPack needs a pack id")
                }
            case "-WFAutoSim":
                if let leg = value(at: i + 1), let speedText = value(at: i + 2),
                   let speed = Double(speedText), allowedSpeeds.contains(speed) {
                    options.autoSim = AutoSim(routeLeg: leg, speed: speed)
                    i += 2
                } else {
                    options.problems.append("-WFAutoSim needs a route leg and a speed of 1, 2, 5 or 10")
                }
            case "-WFRunSpike":
                if let check = value(at: i + 1) {
                    options.runSpike = check
                    i += 1
                } else {
                    options.problems.append("-WFRunSpike needs a check name")
                }
            default:
                break
            }
            i += 1
        }
        return options
    }
}
