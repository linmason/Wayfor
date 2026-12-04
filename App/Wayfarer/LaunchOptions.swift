import Foundation

/// Launch arguments for Simulator automation. They take effect in Debug builds only (CLAUDE.md).
///
/// - `-WFPasscode 000000`: sets the researcher passcode.
/// - `-WFInstallPack oslo-dev`: installs a bundled pack and makes it active (`broken/no-main` etc. too).
/// - `-WFAutoSim <routeLeg> <speed>`: starts a simulated walk at once, e.g. `-WFAutoSim A-out 5`.
/// - `-WFSimLine <line>`: the auto-sim walker takes this line instead of `main`, e.g. `alt-park` (AT4).
/// - `-WFSimLeave <dp> <metres>`: the auto-sim walker leaves the route at that decision point (AT5).
/// - `-WFRunSpike <check>`: opens Diagnostics and runs one spike check, e.g. `-WFRunSpike flyover`.
/// - `-WFRenderer satellite|basemap|plain`: where pictures of the ground start, for the overview and
///   the junction images alike (`SnapshotChain`): Mapbox Satellite without trying Flyover first, the
///   base map, or the plain backdrop (fast; for tests). `mapbox` is the old name for `satellite`.
/// - `-WFRenderImages`: renders the active pack's junction images at launch.
/// - `-WFAcceptPlainImages`: lets images without imagery be ticked in the preview (for Simulator tests).
/// - `-WFUITestGate`: the leg panel's corner also opens with one finger, since UI tests can't use two.
/// - `-WFUITestLog`: shows the last `view` events on screen, so UI tests can read them (AT17).
nonisolated struct LaunchOptions: Equatable, Sendable {
    nonisolated struct AutoSim: Equatable, Sendable {
        var routeLeg: String
        var speed: Double
    }

    nonisolated struct SimLeave: Equatable, Sendable {
        var decisionPoint: Int
        var distance_m: Double
    }

    var passcode: String?
    var installPack: String?
    var autoSim: AutoSim?
    var simLine: String?
    var simLeave: SimLeave?
    var runSpike: String?
    /// The snapshot chain's first source, in place of Flyover.
    var renderer: SnapshotSource?
    var renderImages = false
    var acceptPlainImages = false
    var uiTestGate = false
    var uiTestLog = false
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
            case "-WFSimLine":
                if let line = value(at: i + 1) {
                    options.simLine = line
                    i += 1
                } else {
                    options.problems.append("-WFSimLine needs a line id")
                }
            case "-WFSimLeave":
                if let dpText = value(at: i + 1), let dp = Int(dpText), dp > 0,
                   let metresText = value(at: i + 2), let metres = Double(metresText), metres > 0 {
                    options.simLeave = SimLeave(decisionPoint: dp, distance_m: metres)
                    i += 2
                } else {
                    options.problems.append("-WFSimLeave needs a decision point number and metres")
                }
            case "-WFRenderer":
                if let renderer = value(at: i + 1).flatMap({ SnapshotSource(rawValue: $0 == "mapbox" ? "satellite" : $0) }) {
                    options.renderer = renderer
                    i += 1
                } else {
                    options.problems.append("-WFRenderer takes satellite, basemap or plain")
                }
            case "-WFRenderImages":
                options.renderImages = true
            case "-WFAcceptPlainImages":
                options.acceptPlainImages = true
            case "-WFUITestGate":
                options.uiTestGate = true
            case "-WFUITestLog":
                options.uiTestLog = true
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
