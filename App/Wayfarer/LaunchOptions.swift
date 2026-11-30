import Foundation

/// Launch arguments for Simulator automation. They take effect in Debug builds only (CLAUDE.md).
///
/// - `-WFPasscode 000000`: sets the researcher passcode.
/// - `-WFInstallPack oslo-dev`: installs a bundled pack and makes it active (`broken/no-main` etc. too).
/// - `-WFAutoSim <routeLeg> <speed>`: starts a simulated walk at once, e.g. `-WFAutoSim A-out 5`.
/// - `-WFRunSpike <check>`: opens Diagnostics and runs one spike check, e.g. `-WFRunSpike flyover`.
/// - `-WFRenderer plain`: renders junction images on the plain backdrop, without MapKit (fast; for tests).
/// - `-WFAcceptPlainImages`: lets images without imagery be ticked in the preview (for Simulator tests).
/// - `-WFUITestGate`: the leg panel's corner also opens with one finger, since UI tests can't use two.
nonisolated struct LaunchOptions: Equatable, Sendable {
    nonisolated struct AutoSim: Equatable, Sendable {
        var routeLeg: String
        var speed: Double
    }

    var passcode: String?
    var installPack: String?
    var autoSim: AutoSim?
    var runSpike: String?
    var plainRenderer = false
    var acceptPlainImages = false
    var uiTestGate = false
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
            case "-WFRenderer":
                if value(at: i + 1) == "plain" {
                    options.plainRenderer = true
                    i += 1
                } else {
                    options.problems.append("-WFRenderer takes plain")
                }
            case "-WFAcceptPlainImages":
                options.acceptPlainImages = true
            case "-WFUITestGate":
                options.uiTestGate = true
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
