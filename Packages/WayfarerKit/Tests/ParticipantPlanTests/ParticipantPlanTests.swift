import Foundation
import GeoKit
import NavEngine
import Replay
import SitePack
import StudyLog
import Testing
import TestSupport
@testable import ParticipantPlan

/// Walks the engine to a point, so plans see a real state.
func state(on leg: RouteLeg, settings: SiteSettings, upTo along: Double) -> NavState {
    var engine = NavEngine(leg: leg, settings: settings)
    let path = Polyline(leg.main.slice(from: 0, to: along))
    for step in Replay.run(ReplayScript(path: path, speed_mps: settings.walkingSpeed_mps)) {
        if let fix = step.fix { _ = engine.handle(fix) }
    }
    return engine.state
}

struct OverviewPlanTests {
    let pack = Fixtures.load(Fixtures.pack()).pack!
    var leg: RouteLeg { pack.legs["A-out"]! }

    @Test func bubblesAtTheStart() {
        let s = state(on: leg, settings: pack.settings, upTo: 10)
        let bubbles = OverviewPlan.bubbles(leg: leg, state: s, settings: pack.settings)
        #expect(bubbles.map(\.id) == ["DP1", "DP2", "DP3", "alt-park", "place-Cafe", "destination"])
        #expect(bubbles.prefix(3).map(\.diameter) == [132, 84, 84])
        #expect(bubbles[0].imageKey == "A-out-DP1@start")
        #expect(bubbles[0].image?.fallback.key == "A-out-DP1")
        #expect(bubbles[0].kind == .decision(.right))
        // DP1 is 90 m on at 1.35 m/s: 2 minutes, rounded up.
        #expect(bubbles[0].minutes == 2)
        #expect(bubbles[3].kind == .alternative(type: "park", extraMinutes: 2))
        #expect(bubbles[3].imageKey == "A-out-alt-park-DP1@start")
        #expect(bubbles[5].minutes == s.minutes)
        // No metres, street or place names in what VoiceOver reads (V0.1).
        #expect(bubbles.map(\.accessibilityLabel) == ["Turn right in 2 minutes", "Turn left in 3 minutes", "Straight on in 4 minutes",
                                                      "Alternative through the park, 2 minutes longer", "Saved café", "Destination in 5 minutes"])
    }

    @Test func passedPointsAndTakenAlternativesDropOut() {
        let s = state(on: leg, settings: pack.settings, upTo: 230)
        let bubbles = OverviewPlan.bubbles(leg: leg, state: s, settings: pack.settings)
        #expect(bubbles.map(\.id) == ["DP3", "destination"], "past the branch: the alternative's bubble goes")
        #expect(bubbles[0].diameter == 132)
    }

    @Test func onlyTheNextFourTurnsShowImages() throws {
        let oslo = try #require(try Fixtures.sitePack("SitePacks/oslo-dev").pack)
        let a = try #require(oslo.legs["A-out"])
        let s = state(on: a, settings: oslo.settings, upTo: 5)
        let turns = OverviewPlan.bubbles(leg: a, state: s, settings: oslo.settings).filter { if case .decision = $0.kind { true } else { false } }
        #expect(turns.count == 6)
        #expect(turns.map(\.diameter) == [132, 84, 84, 64, 36, 36])
        #expect(turns.map { $0.imageKey != nil } == [true, true, true, true, false, false])
    }

    @Test func framingFacesTheDestination() {
        let s = state(on: leg, settings: pack.settings, upTo: 10)
        let framing = OverviewPlan.framing(leg: leg, state: s)
        // From the start until the first pass, then from each passed point: known in advance.
        #expect(abs(Geo.signedAngle(from: Geo.bearing(from: leg.main.start!, to: leg.destination), to: framing.bearing)) < 0.01)
        let later = state(on: leg, settings: pack.settings, upTo: leg.decisionPoints[1].along + 20)
        let dp2 = leg.decisionPoints[1].coordinate
        #expect(abs(Geo.signedAngle(from: Geo.bearing(from: dp2, to: leg.destination), to: OverviewPlan.framing(leg: leg, state: later).bearing)) < 0.01)
        #expect(framing.coordinates.contains(leg.destination))
        #expect(framing.coordinates.contains { Geo.distance($0, Fixtures.p(-80, 175)) < 1 }, "the alternative is framed too")
    }

    @Test func nextTurnsAreUpToFour() throws {
        let oslo = try #require(try Fixtures.sitePack("SitePacks/oslo-dev").pack)
        let a = try #require(oslo.legs["A-out"])
        let strips = NextTurnsPlan.strips(leg: a, state: state(on: a, settings: oslo.settings, upTo: 5), settings: oslo.settings)
        #expect(strips.map(\.id) == ["DP1", "DP2", "DP3", "DP4"])
        #expect(strips.map(\.imageKey) == ["A-out-DP1", "A-out-DP2", "A-out-DP3", "A-out-DP4"])
        #expect(zip(strips, strips.dropFirst()).allSatisfy { $0.minutes <= $1.minutes })
    }
}

struct CompassPlanTests {
    typealias F = Fixtures
    let walker = Fixtures.p(0, 0)

    func square(_ kind: AreaSet.Kind, _ e: Double, _ n: Double, _ size: Double) -> AreaSet.Area {
        AreaSet.Area(kind: kind, ring: [F.p(e, n), F.p(e + size, n), F.p(e + size, n + size), F.p(e, n + size)])
    }

    @Test func anAreaIsAnArcOfItsBearings() throws {
        // A park 100–200 m east, from 50 m south to 50 m north: about 63°–117°... seen from the walker.
        let set = AreaSet(packSHA256: "x", areas: [square(.park, 100, -50, 100)])
        let arcs = CompassPlan.arcs(areas: set, walker: walker, range: 500)
        let arc = try #require(arcs.first)
        #expect(arcs.count == 1)
        #expect(abs(arc.start - 63.4) < 1 && abs(arc.end - 116.6) < 1, "\(arc)")
    }

    @Test func arcsAcrossNorthAndInsideAndOutOfRange() throws {
        let north = AreaSet(packSHA256: "x", areas: [square(.water, -50, 100, 100)])
        let arc = try #require(CompassPlan.arcs(areas: north, walker: walker, range: 500).first)
        #expect(arc.start > 300 && arc.end < 60, "wraps through north: \(arc)")
        #expect(abs(arc.span - 53.1) < 1)
        let inside = AreaSet(packSHA256: "x", areas: [square(.park, -20, -20, 40)])
        #expect(CompassPlan.arcs(areas: inside, walker: walker, range: 500).first?.span == 360)
        let far = AreaSet(packSHA256: "x", areas: [square(.busy, 600, 600, 50)])
        #expect(CompassPlan.arcs(areas: far, walker: walker, range: 500).isEmpty)
    }

    @Test func overlappingArcsOfAKindMerge() {
        let set = AreaSet(packSHA256: "x", areas: [square(.park, 100, -50, 100), square(.park, 100, 0, 100), square(.water, 100, 0, 100)])
        let arcs = CompassPlan.arcs(areas: set, walker: walker, range: 500)
        #expect(arcs.filter { $0.kind == .park }.count == 1)
        #expect(arcs.filter { $0.kind == .water }.count == 1)
    }

    @Test func previewTurnExitAndIcons() throws {
        let pack = F.load(F.pack()).pack!
        let leg = pack.legs["A-out"]!
        let s = state(on: leg, settings: pack.settings, upTo: 50)
        // DP1 is 50 m away, inside the 60 m ring; DP2 is the first turn outside it.
        #expect(CompassPlan.nextIsInsideRing(leg: leg, state: s, settings: pack.settings))
        let preview = try #require(CompassPlan.previewTurn(leg: leg, state: s, settings: pack.settings))
        #expect(preview.point.name == "DP2")
        #expect(preview.point.turn == .left)
        // The route leaves the ring heading east after DP1, so the exit is to the north-east.
        let exit = try #require(CompassPlan.exitBearing(leg: leg, state: s, settings: pack.settings))
        #expect(exit > 0 && exit < 90, "\(exit)")
        let icons = CompassPlan.icons(leg: leg, state: s, settings: pack.settings)
        #expect(icons.contains { $0.kind == .destination })
        #expect(icons.contains { $0.kind == .place(symbol: "cafe") })
        #expect(icons.contains { $0.kind == .turn(.left) })
        #expect(abs(Polyline(CompassPlan.walked(leg: leg, state: s, settings: pack.settings)).length - 50) < 1.5)
    }
}

struct AreaLabelTests {
    typealias F = Fixtures

    @Test func largestFirstSpacedAndNearTheWalk() {
        let big = AreaSet.Area(kind: .park, ring: [F.p(-100, 0), F.p(-20, 0), F.p(-20, 80), F.p(-100, 80)])
        let small = AreaSet.Area(kind: .park, ring: [F.p(-40, 20), F.p(-30, 20), F.p(-30, 30), F.p(-40, 30)])
        let far = AreaSet.Area(kind: .water, ring: [F.p(900, 0), F.p(950, 0), F.p(950, 50), F.p(900, 50)])
        let route = Polyline([F.p(0, 0), F.p(0, 100)])
        let labels = AreaLabels.pick(AreaSet(packSHA256: "x", areas: [small, big, far]), near: [route], within: 100, spacing: 150, perKind: 3)
        #expect(labels.count == 1, "the small park is too close to the big one, the water too far from the walk")
        #expect(labels.first?.kind == .park)
        #expect(Geo.distance(labels.first!.coordinate, F.p(-60, 40)) < 1)
        // Flat-frame area: within 1% of the true 80 × 80 m, enough to rank labels.
        #expect(abs(AreaLabels.area(of: big.ring) - 6400) < 64)
    }
}

struct DragRuleTests {
    @Test func pastTwoThirdsOrAFlickCompletes() {
        #expect(DragRule.progress(translation: 200, distance: 300) == 2.0 / 3.0)
        #expect(!DragRule.completes(progress: 0.6, velocity: 100))
        #expect(DragRule.completes(progress: 0.7, velocity: 0))
        #expect(DragRule.completes(progress: 0.2, velocity: 1500))
        #expect(!DragRule.completes(progress: 0.9, velocity: -1500) == false, "a flick the other way still lets a far drag complete")
        #expect(DragRule.progress(translation: -50, distance: 300) == 0)
        #expect(DragRule.progress(translation: 500, distance: 300) == 1)
    }

    @Test func headingIsLoggedAtMostTwiceASecond() {
        var gate = HeadingLogGate()
        let allowed = stride(from: Int64(0), to: 3000, by: 100).filter { gate.allows(at: $0) }
        #expect(allowed == [0, 500, 1000, 1500, 2000, 2500])
    }
}


/// Overview bubbles are rendered at import for each stage of the walk; whatever the overview shows
/// must have been rendered.
struct StageBubbleTests {
    @Test(arguments: ["practice", "A-out", "A-back", "B-out", "B-back"])
    func everyBubbleShownOnAWalkWasRendered(legKey: String) throws {
        let oslo = try #require(try Fixtures.sitePack("SitePacks/oslo-dev").pack)
        let leg = try #require(oslo.legs[legKey])
        let planned = Dictionary(uniqueKeysWithValues: JunctionImagePlan.stageBubbles(for: leg, settings: oslo.settings).map { ($0.key, $0) })
        for line in leg.pathIDs {
            var engine = NavEngine(leg: leg, settings: oslo.settings)
            let path = try #require(leg.path(line))
            for step in Replay.run(ReplayScript(path: path, speed_mps: oslo.settings.walkingSpeed_mps, noiseSD_m: 3, seed: 2)) {
                guard let fix = step.fix else { continue }
                _ = engine.handle(fix)
                let stage = OverviewPlan.stage(leg: leg, state: engine.state)
                #expect(abs(Geo.signedAngle(from: stage.bearing, to: OverviewPlan.framing(leg: leg, state: engine.state).bearing)) < 0.01)
                for bubble in OverviewPlan.bubbles(leg: leg, state: engine.state, settings: oslo.settings) {
                    guard let image = bubble.image else { continue }
                    let spec = planned[image.stage.key]
                    #expect(spec != nil, "\(legKey) on \(line): \(image.stage.key) shown at \(step.ms) ms but not rendered")
                    // Rendered with the camera the bubble says, which is the overview's.
                    #expect(spec.map { abs(Geo.signedAngle(from: $0.heading, to: stage.bearing)) < 0.01 } ?? true)
                    #expect(spec?.pitch_deg == oslo.settings.overviewPitch_deg)
                    #expect(spec?.variants == [.bubble])
                }
            }
        }
    }

    @Test func stageBubblesAreFewerThanEveryCombination() throws {
        let oslo = try #require(try Fixtures.sitePack("SitePacks/oslo-dev").pack)
        let specs = JunctionImagePlan.stageBubbles(for: oslo)
        #expect(Set(specs.map(\.key)).count == specs.count, "one image per key")
        // A junction appears in at most five stages per path it is on.
        let perJunction = Dictionary(grouping: specs, by: \.junction).mapValues(\.count)
        #expect(perJunction.values.allSatisfy { $0 <= 10 })
    }
}

/// Pills sit outside the fused bubbles (Mason, 2 Dec).
struct PillPlacementTests {
    typealias D = PillPlacement.Disc
    let pill = (width: 90.0, height: 30.0)

    @Test func aLoneBubbleKeepsItsPillAbove() throws {
        let boxes = PillPlacement.place(discs: [D(x: 200, y: 400, r: 66)], sizes: [pill])
        let box = try #require(boxes[0])
        #expect(abs(box.x - 200) < 0.001)
        #expect(abs(box.y - (400 - 66 - PillPlacement.gap - 15)) < 0.001)
    }

    @Test func pillsInAFusedClusterStayOutsideEveryBubble() throws {
        // Three overlapping turns stacked up the screen, like a run of close junctions.
        let discs = [D(x: 200, y: 500, r: 66), D(x: 215, y: 400, r: 42), D(x: 190, y: 330, r: 42)]
        let boxes = PillPlacement.place(discs: discs, sizes: [pill, pill, pill]).map { try! #require($0) }
        for (i, box) in boxes.enumerated() {
            #expect(discs.allSatisfy { !box.overlaps($0) }, "pill \(i) is on a bubble")
            for (j, other) in boxes.enumerated() where j != i {
                #expect(!box.overlaps(other), "pills \(i) and \(j) overlap")
            }
        }
        // The nearest turn is beneath the next one, so its pill moves off the top.
        #expect(boxes[0].y > 500 - 66 - 30)
    }

    @Test func aBubbleWithoutAPillIsStillAvoided() throws {
        // A saved place sits right above the turn: the pill goes round it.
        let discs = [D(x: 200, y: 400, r: 42), D(x: 200, y: 330, r: 17)]
        let box = try #require(PillPlacement.place(discs: discs, sizes: [pill, nil])[0])
        #expect(!box.overlaps(discs[1]))
        #expect(PillPlacement.place(discs: discs, sizes: [pill, nil])[1] == nil)
    }

    @Test func pillsStayOnScreen() throws {
        // A bubble at the top edge puts its pill beside or below it.
        let screen = PillPlacement.Box(x: 201, y: 437, width: 402, height: 874)
        let box = try #require(PillPlacement.place(discs: [D(x: 200, y: 50, r: 42)], sizes: [pill], bounds: screen)[0])
        #expect(box.inside(screen))
    }
}

/// The walker's dot holds still on the route through GPS jitter (Mason, 2 Dec).
struct WalkerDotTests {
    @Test(arguments: ["A-out", "B-out"])
    func onTheRouteTheDotStaysOnItAndNeverStepsBack(legKey: String) throws {
        let oslo = try #require(try Fixtures.sitePack("SitePacks/oslo-dev").pack)
        let leg = try #require(oslo.legs[legKey])
        let s = oslo.settings
        var engine = NavEngine(leg: leg, settings: s)
        var dot = WalkerDot()
        var lastAlong = -1.0
        var worst = 0.0
        for step in Replay.run(ReplayScript(path: leg.main, speed_mps: s.walkingSpeed_mps, noiseSD_m: 5, seed: 4)) {
            guard let fix = step.fix else { continue }
            _ = engine.handle(fix)
            dot.update(leg: leg, state: engine.state, settings: s)
            // Where the walker really is: the replay walks at a steady pace. Measured near there,
            // since a route can pass close to itself.
            let truth = min(Double(step.ms) / 1000 * s.walkingSpeed_mps, leg.main.length)
            guard engine.state.phase == .onRoute, let p = dot.position,
                  let along = leg.main.project(p, within: max(truth - 40, 0) ... truth + 40)?.along else { continue }
            #expect(leg.main.distance(to: p) < 0.5, "on the route at \(step.ms) ms")
            #expect(along >= lastAlong - 0.01, "never back: \(lastAlong) → \(along) at \(step.ms) ms")
            lastAlong = along
            worst = max(worst, abs(along - truth))
        }
        #expect(worst < 12, "\(legKey): at most \(Int(worst)) m from the walker")
    }

    @Test func offTheRouteItShowsWhereTheWalkerIs() throws {
        let oslo = try #require(try Fixtures.sitePack("SitePacks/oslo-dev").pack)
        let leg = try #require(oslo.legs["A-out"])
        let plan = SimulationPlan(noiseSD_m: 0, faults: [.leave(decisionPoint: 4, distance_m: 25)])
        let script = try #require(plan.script(for: leg, settings: oslo.settings, startDate: Date()))
        var engine = NavEngine(leg: leg, settings: oslo.settings)
        var dot = WalkerDot()
        var farthest = 0.0
        for step in Replay.run(script) {
            guard let fix = step.fix else { continue }
            _ = engine.handle(fix)
            dot.update(leg: leg, state: engine.state, settings: oslo.settings)
            if engine.state.phase == .offRoute, let p = dot.position { farthest = max(farthest, leg.main.distance(to: p)) }
        }
        #expect(farthest > 12, "the detour shows: \(Int(farthest)) m off")
    }
}

/// Overlapping runs of turns become one capsule-shaped magnifier with one zoom (Mason, 3 Dec).
struct CapsulePlanTests {
    typealias P = CapsulePlan.Point
    typealias M = CapsulePlan.Member

    @Test func onlyTouchingTurnsGroup() {
        let members = [M(id: "DP1", point: P(x: 200, y: 600), diameter: 132), M(id: "DP2", point: P(x: 210, y: 500), diameter: 84),
                       M(id: "DP3", point: P(x: 300, y: 200), diameter: 84), M(id: "DP4", point: P(x: 310, y: 150), diameter: 84)]
        let groups = CapsulePlan.groups(members, ring: 4.5).map { $0.map(\.id) }
        #expect(groups == [["DP1", "DP2"], ["DP3", "DP4"]])
    }

    @Test func oneZoomSpreadsTheTurnsAroundTheCentre() throws {
        let group = [M(id: "DP1", point: P(x: 200, y: 600), diameter: 132), M(id: "DP2", point: P(x: 200, y: 560), diameter: 84)]
        // The map shows 0.5 pt per metre; a bubble shows 66 m across, so the first turn's zoom is 4×.
        let capsule = try #require(CapsulePlan.capsule(group, mapScale: { _ in 0.5 }, span_m: 66, maxLength: 1000))
        #expect(abs(capsule.magnification - 132.0 / 66 / 0.5) < 1e-9)
        #expect(capsule.centre == P(x: 200, y: 580))
        // 20 pt either side of the centre on the map, 80 pt in the capsule.
        #expect(capsule.positions["DP1"] == P(x: 200, y: 660))
        #expect(capsule.positions["DP2"] == P(x: 200, y: 500))
        #expect(capsule.radius == 66)
    }

    @Test func aLongRunZoomsLessToStayShort() throws {
        let group = [M(id: "DP1", point: P(x: 100, y: 400), diameter: 132), M(id: "DP2", point: P(x: 200, y: 400), diameter: 84)]
        let capsule = try #require(CapsulePlan.capsule(group, mapScale: { _ in 0.5 }, span_m: 66, maxLength: 330))
        #expect(abs(capsule.start.distance(to: capsule.end) + 2 * capsule.radius - 330) < 1e-6)
        let wide = try #require(CapsulePlan.capsule(group, mapScale: { _ in 0.5 }, span_m: 66, maxLength: 100))
        #expect(wide.magnification == 1, "never less than the map's own zoom")
    }

    @Test func aPictureServesTheSameCapsuleFromNearlyTheSameCamera() throws {
        let oslo = try #require(try Fixtures.sitePack("SitePacks/oslo-dev").pack)
        let leg = try #require(oslo.legs["A-out"])
        let s = state(on: leg, settings: oslo.settings, upTo: 10)
        let group = [M(id: "DP1", point: P(x: 200, y: 600), diameter: 132), M(id: "DP2", point: P(x: 200, y: 560), diameter: 84)]
        let capsule = try #require(CapsulePlan.capsule(group, mapScale: { _ in 0.5 }, span_m: 66, maxLength: 400))
        let stage = OverviewPlan.stage(leg: leg, state: s)
        let centre = leg.decisionPoints[0].coordinate
        let a = CapsulePlan.render(capsule, leg: leg, state: s, centre: centre, mapScale: 0.5, stage: stage, settings: oslo.settings)
        let b = CapsulePlan.render(capsule, leg: leg, state: s, centre: LatLon(lat: centre.lat + 1e-7, lon: centre.lon), mapScale: 0.5,
                                   stage: stage, settings: oslo.settings)
        #expect(a.key == b.key, "the same capsule")
        #expect(a.reusable(for: b), "a centimetre's difference is the same picture")
        var nearby = a
        nearby.centre = Geo.destination(from: centre, bearing: 45, distance: 4)
        nearby.scale = a.scale * 1.08
        #expect(a.reusable(for: nearby), "the walker a few steps on frames it nearly the same")
        var zoomed = a
        zoomed.scale = a.scale * 1.3
        #expect(!a.reusable(for: zoomed), "too blurry")
        var moved = a
        moved.centre = Geo.destination(from: centre, bearing: 45, distance: 120)
        #expect(!a.reusable(for: moved), "no longer covers it")
        let spec = try #require(CapsulePlan.imageSpec(a, leg: leg, settings: oslo.settings, pixelScale: 2))
        #expect(spec.variants == [.bubble])
        #expect(Polyline(spec.approach + spec.exit).length > 50, "the route across it")
        #expect(abs(Geo.signedAngle(from: spec.heading, to: stage.bearing)) < 0.01)
    }

    @Test func theNextStageIsJustPastTheNextTurn() throws {
        let oslo = try #require(try Fixtures.sitePack("SitePacks/oslo-dev").pack)
        let leg = try #require(oslo.legs["A-out"])
        let s = state(on: leg, settings: oslo.settings, upTo: 10)
        let next = try #require(CapsulePlan.nextStage(leg: leg, state: s))
        #expect(next.passed == s.passed + ["DP1"])
        #expect(OverviewPlan.stage(leg: leg, state: next).anchorName == "DP1")
        #expect(OverviewPlan.upcoming(leg: leg, state: next).first?.point.name == "DP2")
        #expect(next.alternativeMinutes.isEmpty, "the park alternative leaves at DP1")

        // Between reaching DP1 and passing it, DP1 has left the overview but the stage is the same.
        let reaching = try #require(CapsulePlan.reachingNext(leg: leg, state: s))
        #expect(reaching.passed == s.passed)
        #expect(OverviewPlan.upcoming(leg: leg, state: reaching).first?.point.name == "DP2")
        #expect(OverviewPlan.stage(leg: leg, state: reaching) == OverviewPlan.stage(leg: leg, state: s))
        #expect(CapsulePlan.reachingNext(leg: leg, state: reaching) == nil, "already reached")
        let after = try #require(CapsulePlan.nextStage(leg: leg, state: reaching))
        #expect(after.passed == s.passed + ["DP1"], "it still looks ahead to DP1's pass")
    }
}
