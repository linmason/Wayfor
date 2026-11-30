import Foundation
import GeoKit
import Testing
import TestSupport
import SitePack
@testable import Replay

struct SimulationPlanTests {
    let pack = Fixtures.load(Fixtures.pack()).pack!
    var leg: RouteLeg { pack.legs["A-out"]! }

    @Test func followsTheChosenLine() throws {
        let main = try #require(SimulationPlan(noiseSD_m: 0).script(for: leg, settings: pack.settings, startDate: Date()))
        #expect(abs(main.path.length - 350) < 0.5)
        let alt = try #require(SimulationPlan(line: "alt-park", noiseSD_m: 0).script(for: leg, settings: pack.settings, startDate: Date()))
        #expect(abs(alt.path.length - 510) < 1)
        #expect(alt.speed_mps == pack.settings.walkingSpeed_mps)
        #expect(SimulationPlan(line: "alt-nope").script(for: leg, settings: pack.settings, startDate: Date()) == nil)
    }

    @Test func faultsAreAtTheirDecisionPoints() throws {
        let plan = SimulationPlan(noiseSD_m: 5, faults: [.leave(decisionPoint: 2, distance_m: 20), .stop(decisionPoint: 1, seconds: 10),
                                                         .dropGPS(decisionPoint: 3, seconds: 20)])
        let script = try #require(plan.script(for: leg, settings: pack.settings, startDate: Date()))
        // At DP2 (200 m), DP1 (100 m) and DP3 (275 m) along the main route.
        #expect(zip(script.faults, [200.0, 100, 275]).allSatisfy { abs($0.0.along - $0.1) < 0.1 })
        guard case .detour(_, 20, .right) = script.faults[0], case .stop(_, 10) = script.faults[1],
              case .gpsDrop(_, 20) = script.faults[2] else {
            Issue.record("faults \(script.faults)")
            return
        }
        #expect(script.noiseSD_m == 5)
        #expect(SimulationPlan(faults: [.stop(decisionPoint: 9, seconds: 1)]).script(for: leg, settings: pack.settings, startDate: Date()) == nil)
    }
}
