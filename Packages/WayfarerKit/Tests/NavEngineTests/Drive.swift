import Foundation
import GeoKit
import NavEngine
import Replay
import SitePack
import StudyLog
import TestSupport

/// Runs a replayed walk through the engine and keeps everything it produced.
struct Drive {
    var events: [(ms: Int64, event: NavEvent)] = []
    var states: [(ms: Int64, state: NavState)] = []
    var engine: NavEngine

    init(leg: RouteLeg, settings: SiteSettings) {
        engine = NavEngine(leg: leg, settings: settings)
    }

    mutating func run(_ steps: [ReplayStep]) {
        for step in steps {
            let produced: [NavEvent]
            switch step {
            case .fix(let fix): produced = engine.handle(fix)
            case .noFix(let ms): produced = engine.tick(at: ms)
            }
            events += produced.map { (step.ms, $0) }
            states.append((step.ms, engine.state))
        }
    }

    mutating func apply(_ action: WozAction, at ms: Int64) -> [NavEvent] {
        let produced = engine.apply(action)
        events += produced.map { (ms, $0) }
        return produced
    }

    var passes: [String] {
        events.compactMap { if case let .dpPass(dp, _, _) = $0.event { dp } else { nil } }
    }

    func firstMs(where match: (NavEvent) -> Bool) -> Int64? {
        events.first { match($0.event) }?.ms
    }

    func count(where match: (NavEvent) -> Bool) -> Int {
        events.filter { match($0.event) }.count
    }
}

enum Oslo {
    /// The committed dev pack.
    static let pack: SitePack = {
        let (pack, report) = try! Fixtures.sitePack("SitePacks/oslo-dev")
        precondition(pack != nil, "oslo-dev must load: \(report.errors)")
        return pack!
    }()
}

enum Grid {
    static let pack: SitePack = Fixtures.load(Fixtures.pack()).pack!
}
