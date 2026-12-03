import Foundation
import GeoKit
import NavEngine
import Replay
import SitePack
import StudyLog
import Testing

/// AT3, AT4 and AT5 at logic level, on simulated walks of the Oslo dev pack.
struct AcceptanceScenarioTests {
    let settings = Oslo.pack.settings
    let speed = Oslo.pack.settings.walkingSpeed_mps

    // MARK: AT3 decision points in order

    @Test(arguments: SitePack.legKeys)
    func everyDecisionPointIsPassedOnceInOrder(legKey: String) throws {
        let leg = try #require(Oslo.pack.legs[legKey])
        var drive = Drive(leg: leg, settings: settings)
        drive.run(Replay.run(ReplayScript(path: leg.main, speed_mps: speed)))

        #expect(drive.passes == leg.decisionPoints.map(\.name))
        // Views reframe on dp_pass: within 2 s of the walker reaching the pass point.
        for dp in leg.decisionPoints {
            let reached = (dp.along + settings.turn_m) / speed * 1000
            let passed = try #require(drive.firstMs { if case let .dpPass(name, _, _) = $0 { name == dp.name } else { false } })
            #expect(Double(passed) - reached <= 2000, "\(legKey) \(dp.name) passed \(Int(Double(passed) - reached)) ms late")
            #expect(Double(passed) - reached >= -500, "\(legKey) \(dp.name) passed early")
        }
        #expect(drive.count { $0 == .arrive } == 1)
        #expect(drive.engine.state.phase == .arrived)
        #expect(drive.count { if case .offRoute = $0 { true } else { false } } == 0)
        #expect(drive.count { if case .routeSwitch = $0 { true } else { false } } == 0)
    }

    @Test(arguments: SitePack.legKeys)
    func passesStayInOrderWithGPSNoise(legKey: String) throws {
        let leg = try #require(Oslo.pack.legs[legKey])
        for seed in [1, 2, 3] as [UInt64] {
            var drive = Drive(leg: leg, settings: settings)
            drive.run(Replay.run(ReplayScript(path: leg.main, speed_mps: speed, noiseSD_m: 5, seed: seed)))
            #expect(drive.passes == leg.decisionPoints.map(\.name), "\(legKey) seed \(seed)")
            #expect(drive.count { $0 == .arrive } == 1, "\(legKey) seed \(seed)")
        }
    }

    // MARK: AT4 route switch

    @Test(arguments: ["A-out", "A-back", "B-out", "B-back"])
    func takingTheAlternativeSwitchesWithoutAPrompt(legKey: String) throws {
        let leg = try #require(Oslo.pack.legs[legKey])
        let alt = try #require(leg.alternatives.first)
        var drive = Drive(leg: leg, settings: settings)
        let steps = Replay.run(ReplayScript(path: alt.path, speed_mps: speed))
        drive.run(steps)

        let switchMs = try #require(drive.firstMs { $0 == .routeSwitch(from: "main", to: alt.id, via: "switch") })
        // Within branch_m + 5 m of the branch, measured along the walk.
        let along = Double(switchMs) / 1000 * speed
        #expect(along - alt.branchAlong <= settings.branch_m + 5, "\(legKey) switched \(Int(along - alt.branchAlong)) m past the branch")
        #expect(along - alt.branchAlong > settings.branch_m - 1)

        // Minutes follow the alternative from the switch on.
        let after = try #require(drive.states.first { $0.ms == switchMs }?.state)
        let expected = max(1, Int(((alt.path.length - after.along_m) / speed / 60).rounded(.up)))
        #expect(after.activePath == alt.id)
        #expect(after.minutes == expected)
        // Before the branch, the bubble shows its own minutes (if the leg has a "before").
        if let (ms, before) = drive.states.last(where: { $0.state.along_m < alt.branchAlong - settings.branch_m && $0.state.activePath == "main" }) {
            let ownMinutes = max(1, Int(((alt.path.length - before.along_m) / speed / 60).rounded(.up)))
            #expect(before.alternativeMinutes[alt.id] == ownMinutes, "\(legKey) at \(ms) ms, along \(before.along_m): \(before.alternativeMinutes)")
        }
        #expect(after.alternativeMinutes[alt.id] == nil)

        // Decision points along the alternative's path, in order; back on main at the rejoin.
        #expect(drive.passes == leg.decisionPoints(onPath: alt.id).map(\.point.name))
        #expect(drive.count { $0 == .routeSwitch(from: alt.id, to: "main", via: "rejoin") } == (alt.sectionEnd < alt.path.length - 1 ? 1 : 0))
        #expect(drive.count { $0 == .arrive } == 1)
    }

    /// An alternative is offered only until the walker passes its branch on the main route; then
    /// its bubble and line go. Found on B, whose alternative leaves at the last decision point.
    @Test(arguments: ["A-out", "A-back", "B-out", "B-back"])
    func alternativesGoOnceTheirBranchIsPassed(legKey: String) throws {
        let leg = try #require(Oslo.pack.legs[legKey])
        let alt = try #require(leg.alternatives.first)
        var drive = Drive(leg: leg, settings: settings)
        drive.run(Replay.run(ReplayScript(path: leg.main, speed_mps: speed, noiseSD_m: 5, seed: 1)))
        let walking = drive.states.filter { $0.state.phase == .onRoute }
        let before = walking.filter { $0.state.along_m < alt.branchAlong - settings.branch_m }
        let after = walking.filter { $0.state.along_m > alt.branchAlong + 1 }
        // On a back leg the alternative can leave right at the start, with no "before".
        #expect(!after.isEmpty)
        #expect(before.allSatisfy { $0.state.alternativeMinutes[alt.id] != nil }, "\(legKey) offered before its branch")
        #expect(after.allSatisfy { $0.state.alternativeMinutes[alt.id] == nil }, "\(legKey) gone after its branch")
    }

    /// GPS noise at the rejoin must not flip the line back and forth: each `route_switch` is a
    /// study measure. Found on a ×10 simulated walk in the app (Phase 4).
    @Test(arguments: ["A-out", "A-back", "B-out", "B-back"])
    func noiseAtTheRejoinLogsOneSwitchEachWay(legKey: String) throws {
        let leg = try #require(Oslo.pack.legs[legKey])
        let alt = try #require(leg.alternatives.first)
        for seed in 1 ... 20 as ClosedRange<UInt64> {
            var drive = Drive(leg: leg, settings: settings)
            drive.run(Replay.run(ReplayScript(path: alt.path, speed_mps: speed, noiseSD_m: 5, seed: seed)))
            let switches = drive.events.compactMap { e -> String? in
                if case .routeSwitch(let from, let to, let via) = e.event { return "\(from)>\(to):\(via)" }
                return nil
            }
            let rejoins = alt.sectionEnd < alt.path.length - 1 ? ["\(alt.id)>main:rejoin"] : []
            #expect(switches == ["main>\(alt.id):switch"] + rejoins, "\(legKey) seed \(seed)")
        }
    }

    @Test func turningBackOntoTheMainRouteSwitchesBack() throws {
        let leg = try #require(Oslo.pack.legs["A-out"])
        let alt = try #require(leg.alternatives.first)
        // Walk 40 m into the alternative, then back to the branch and on along main.
        let into = alt.path.slice(from: 0, to: alt.sectionStart + 40)
        let back = Array(alt.path.slice(from: alt.sectionStart, to: alt.sectionStart + 40).reversed())
        let rest = leg.main.slice(from: alt.branchAlong, to: leg.main.length)
        var drive = Drive(leg: leg, settings: settings)
        drive.run(Replay.run(ReplayScript(path: Polyline(into + back + rest), speed_mps: speed)))
        #expect(drive.count { $0 == .routeSwitch(from: "main", to: alt.id, via: "switch") } == 1)
        #expect(drive.count { $0 == .routeSwitch(from: alt.id, to: "main", via: "switch") } == 1)
        #expect(drive.passes == leg.decisionPoints.map(\.name))
        #expect(drive.engine.state.activePath == "main")
    }

    // MARK: AT5 off route

    /// The Simulate screen's "leave at a decision point" really leaves: decision points are turns,
    /// and stepping to one fixed side can walk down the next street or onto an alternative. Found
    /// on a simulated walk in the app (Phase 4).
    @Test(arguments: SitePack.legKeys)
    func leavingAtAnyDecisionPointGoesOffRouteAndBack(legKey: String) throws {
        let leg = try #require(Oslo.pack.legs[legKey])
        for k in 1 ... leg.decisionPoints.count {
            let plan = SimulationPlan(noiseSD_m: 0, faults: [.leave(decisionPoint: k, distance_m: 20)])
            let script = try #require(plan.script(for: leg, settings: settings, startDate: Date()))
            var drive = Drive(leg: leg, settings: settings)
            drive.run(Replay.run(script))
            #expect(drive.count { if case .offRoute = $0 { true } else { false } } == 1, "\(legKey) leaving at DP\(k)")
            #expect(drive.count { if case .onRoute = $0 { true } else { false } } == 1, "\(legKey) back from DP\(k)")
        }
    }

    @Test(arguments: ["A-out", "B-out", "A-back"])
    func aTwentyMetreDetourIsOffRouteThenBack(legKey: String) throws {
        let leg = try #require(Oslo.pack.legs[legKey])
        let at = try #require(straightSpot(on: leg))
        let script = ReplayScript(path: leg.main, speed_mps: speed, faults: [.detour(atAlong: at, distance_m: 20, side: .right)])
        let steps = Replay.run(script)
        var drive = Drive(leg: leg, settings: settings)
        drive.run(steps)

        // off_route within 7 s of the first fix more than offRoute_m from every line.
        let paths = leg.pathIDs.compactMap { leg.path($0) }
        let firstOut = try #require(steps.compactMap(\.fix).first { fix in
            paths.allSatisfy { $0.distance(to: LatLon(lat: fix.lat, lon: fix.lon)) > settings.offRoute_m }
        })
        let offMs = try #require(drive.firstMs { if case .offRoute = $0 { true } else { false } })
        #expect(offMs - firstOut.ms <= 7000, "off_route \(offMs - firstOut.ms) ms after leaving")
        #expect(offMs - firstOut.ms >= Int64(settings.offRouteHold_s * 1000))

        // While off route, the arrow points back to where the walker left (within ±15°).
        let rejoin = leg.main.point(at: at)
        let offStates = drive.states.filter { $0.state.phase == .offRoute }
        #expect(!offStates.isEmpty)
        for (_, state) in offStates {
            let fix = try #require(state.lastFix)
            let expected = Geo.bearing(from: LatLon(lat: fix.lat, lon: fix.lon), to: rejoin)
            let arrow = try #require(state.arrowBearing)
            #expect(abs(Geo.signedAngle(from: expected, to: arrow)) <= 15)
        }

        // on_route follows the return, and the walk still passes everything in order.
        let onMs = try #require(drive.firstMs { if case .onRoute = $0 { true } else { false } })
        #expect(onMs > offMs)
        #expect(drive.count { if case .offRoute = $0 { true } else { false } } == 1)
        #expect(drive.passes == leg.decisionPoints.map(\.name))
    }

    /// A position at least 40 m from any decision point where the route runs straight for 20 m each way.
    func straightSpot(on leg: RouteLeg) -> Double? {
        stride(from: 60.0, to: leg.main.length - 60, by: 5).first { a in
            leg.decisionPoints.allSatisfy { abs($0.along - a) >= 40 }
                && abs(Geo.signedAngle(from: leg.main.bearing(arrivingAt: a, over: 20), to: leg.main.bearing(leaving: a, over: 20))) < 5
        }
    }
}

/// On the route the engine's position stays with the walker through GPS noise, including where a
/// route doubles back close to itself (route B's hairpin near its end). Found on a simulated walk
/// in the app (Phase 4).
struct SnapContinuityTests {
    let settings = Oslo.pack.settings

    @Test(arguments: SitePack.legKeys)
    func theEngineStaysWithTheWalker(legKey: String) throws {
        let leg = try #require(Oslo.pack.legs[legKey])
        var worst = (error: 0.0, seed: UInt64(0), ms: Int64(0))
        var longest = (fixes: 0, seed: UInt64(0), ms: Int64(0))
        var strays = 0, total = 0
        for seed in 1 ... 10 as ClosedRange<UInt64> {
            var drive = Drive(leg: leg, settings: settings)
            drive.run(Replay.run(ReplayScript(path: leg.main, speed_mps: settings.walkingSpeed_mps, noiseSD_m: 5, seed: seed)))
            var run = 0
            for (ms, state) in drive.states where state.phase == .onRoute && state.activePath == "main" {
                let truth = min(Double(ms) / 1000 * settings.walkingSpeed_mps, leg.main.length)
                let error = abs(state.along_m - truth)
                if error > worst.error { worst = (error, seed, ms) }
                total += 1
                if error > 15 { strays += 1 }
                run = error > 15 ? run + 1 : 0
                if run > longest.fixes { longest = (run, seed, ms) }
            }
        }
        // One noisy fix can sit 15–20 m along from the truth, and on route B's zigzag a fix can
        // land squarely on the stretch alongside. The old nearest-point snapping reached 63 m off,
        // with 3% of B's fixes more than 15 m off and strays lasting 11 fixes.
        let share = Double(strays) / Double(max(total, 1))
        #expect(worst.error < 40, "\(legKey): \(Int(worst.error)) m off with seed \(worst.seed) at \(worst.ms / 1000) s")
        #expect(share < 0.015, "\(legKey): \(strays) of \(total) fixes more than 15 m off")
        #expect(longest.fixes < 9, "\(legKey): more than 15 m off for \(longest.fixes) fixes in a row (seed \(longest.seed))")
    }
}
