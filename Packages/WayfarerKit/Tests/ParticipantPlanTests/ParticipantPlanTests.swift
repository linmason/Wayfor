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
        // The destination comes after the turns, as the last of them (Mason, 6 Dec).
        #expect(bubbles.map(\.id) == ["DP1", "DP2", "DP3", "destination", "alt-park", "place-Cafe"])
        #expect(bubbles.prefix(4).map(\.diameter) == [132, 84, 84, 64])
        #expect(bubbles[0].window)
        #expect(bubbles[0].kind == .decision(.right))
        // DP1 is 90 m on at 1.35 m/s: 2 minutes, rounded up.
        #expect(bubbles[0].minutes == 2)
        #expect(bubbles[3].kind == .destination)
        #expect(bubbles[3].window, "the fourth turn is a window, the destination too")
        #expect(bubbles[3].minutes == s.minutes, "as the top bar has it")
        #expect(bubbles[4].kind == .alternative(type: "park", extraMinutes: 2))
        #expect(bubbles[4].window)
        #expect(!bubbles[5].window, "the café is solid")
        // Only the next turn and the alternative carry a pill (Mason, 6 Dec).
        #expect(bubbles.filter(\.pill).map(\.id) == ["DP1", "alt-park"])
        // No metres, street or place names in what VoiceOver reads (V0.1).
        #expect(bubbles.map(\.accessibilityLabel) == ["Turn right in 2 minutes", "Turn left in 3 minutes", "Straight on in 4 minutes",
                                                      "Destination in 5 minutes", "Alternative through the park, 2 minutes longer", "Saved café"])
    }

    @Test func passedPointsAndTakenAlternativesDropOut() {
        let s = state(on: leg, settings: pack.settings, upTo: 230)
        let bubbles = OverviewPlan.bubbles(leg: leg, state: s, settings: pack.settings)
        #expect(bubbles.map(\.id) == ["DP3", "destination"], "past the branch: the alternative's bubble goes")
        #expect(bubbles.map(\.diameter) == [132, 84])
        #expect(bubbles.filter(\.pill).map(\.id) == ["DP3"], "the pill moves on to the next turn")
    }

    /// Past the last turn the destination is the next turn: the big window with the pill, the one
    /// strip, then the ring's picture. Once arrived, it goes from every view.
    @Test func theDestinationIsTheLastTurn() throws {
        let settings = pack.settings
        // DP3 is at 275 m and the destination at 350 m, 70 m on: outside the 60 m ring.
        let s = state(on: leg, settings: settings, upTo: 280)
        let bubbles = OverviewPlan.bubbles(leg: leg, state: s, settings: settings)
        #expect(bubbles.map(\.id) == ["destination"])
        #expect(bubbles[0].kind == .destination && bubbles[0].window && bubbles[0].pill && bubbles[0].diameter == 132)
        #expect(bubbles[0].minutes == s.minutes)
        let strips = NextTurnsPlan.strips(leg: leg, state: s, settings: settings)
        #expect(strips.map(\.id) == ["destination"])
        #expect(strips[0].destination && strips[0].imageKey == "A-out-destination")
        #expect(strips[0].accessibilityLabel == "Destination in \(Words.minutes(s.minutes))")
        let preview = try #require(CompassPlan.previewTurn(leg: leg, state: s, settings: settings))
        #expect(preview.point.isDestination && preview.minutes == s.minutes)
        #expect(CompassPlan.ringTurn(leg: leg, state: s, settings: settings) == nil)

        // 50 m out it is inside the ring: the ring shows it, and nothing is left for the sheet.
        let near = state(on: leg, settings: settings, upTo: 300)
        #expect(CompassPlan.ringTurn(leg: leg, state: near, settings: settings)?.isDestination == true)
        #expect(CompassPlan.previewTurn(leg: leg, state: near, settings: settings) == nil)

        var arrived = near
        arrived.phase = .arrived
        #expect(OverviewPlan.bubbles(leg: leg, state: arrived, settings: settings).isEmpty)
        #expect(NextTurnsPlan.strips(leg: leg, state: arrived, settings: settings).isEmpty)
        #expect(CompassPlan.ringTurn(leg: leg, state: arrived, settings: settings) == nil)
    }

    /// On an alternative the destination is as far as that path is long.
    @Test func theDestinationIsAtTheEndOfTheActivePath() throws {
        let alt = try #require(leg.alternative("alt-park"))
        let end = leg.destination(onPath: alt.id)
        #expect(end.point.isDestination && end.along == alt.path.length)
        #expect(leg.destination(onPath: "main").along == leg.main.length)
        #expect(Geo.distance(end.point.coordinate, leg.destination) < 0.01)
        #expect(end.point.turn == .straight && abs(Geo.signedAngle(from: 0, to: end.point.approachBearing)) < 1, "arriving northbound")
    }

    @Test func onlyTheNextFourTurnsShowImages() throws {
        let oslo = try #require(try Fixtures.sitePack("SitePacks/oslo-dev").pack)
        let a = try #require(oslo.legs["A-out"])
        let s = state(on: a, settings: oslo.settings, upTo: 5)
        let turns = OverviewPlan.bubbles(leg: a, state: s, settings: oslo.settings).filter { if case .decision = $0.kind { true } else { false } }
        #expect(turns.count == 6)
        #expect(turns.map(\.diameter) == [132, 84, 84, 64, 36, 36])
        #expect(turns.map(\.window) == [true, true, true, true, false, false])
        let destination = try #require(OverviewPlan.bubbles(leg: a, state: s, settings: oslo.settings).first { $0.kind == .destination })
        #expect(!destination.window && destination.diameter == OverviewPlan.solidSize, "beyond the next four, the destination is as small as the turns")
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

    /// The walker at the origin, heading for a destination 400 m north, with 400 m to spare: an
    /// ellipse from 200 m behind the walker to 200 m past the destination.
    var reach: CompassPlan.Reach { CompassPlan.Reach(walker: walker, destination: F.p(0, 400), total: 800) }

    /// Whether an arc covers a bearing.
    func covers(_ arc: CompassPlan.Arc, _ bearing: Double) -> Bool {
        Geo.normalizedDegrees(bearing - arc.start) <= arc.span
    }

    @Test func anAreaIsAnArcOfItsBearings() throws {
        // A park 100–200 m east, from 50 m south to 50 m north: about 63°–117° seen from the walker.
        let set = AreaSet(packSHA256: "x", areas: [square(.park, 100, -50, 100)])
        let arcs = CompassPlan.arcs(areas: set, reach: reach)
        let arc = try #require(arcs.first)
        #expect(arcs.count == 1)
        #expect(abs(arc.start - 63.4) < 1 && abs(arc.end - 116.6) < 1, "\(arc)")
    }

    @Test func arcsAcrossNorthAndInsideAndOutOfReach() throws {
        let north = AreaSet(packSHA256: "x", areas: [square(.water, -50, 100, 100)])
        let arc = try #require(CompassPlan.arcs(areas: north, reach: reach).first)
        #expect(arc.start > 300 && arc.end < 60, "wraps through north: \(arc)")
        #expect(abs(arc.span - 53.1) < 1)
        let inside = AreaSet(packSHA256: "x", areas: [square(.park, -20, -20, 40)])
        #expect(CompassPlan.arcs(areas: inside, reach: reach).first?.span == 360)
        let far = AreaSet(packSHA256: "x", areas: [square(.busy, 600, 600, 50)])
        #expect(CompassPlan.arcs(areas: far, reach: reach).isEmpty)
    }

    @Test func overlappingArcsOfAKindMerge() {
        let set = AreaSet(packSHA256: "x", areas: [square(.park, 100, -50, 100), square(.park, 100, 0, 100)])
        let arcs = CompassPlan.arcs(areas: set, reach: reach)
        #expect(arcs.count == 1 && arcs[0].kind == .park, "\(arcs)")
    }

    /// A park 300 m behind is a 600 m detour, so it is out; one 540 m ahead is on the way, so it is in.
    @Test func theReachLooksAheadNotBehind() {
        let behind = AreaSet(packSHA256: "x", areas: [square(.park, -25, -330, 50)])
        #expect(CompassPlan.arcs(areas: behind, reach: reach).isEmpty)
        let ahead = AreaSet(packSHA256: "x", areas: [square(.park, -25, 540, 50)])
        #expect(CompassPlan.arcs(areas: ahead, reach: reach).count == 1)
        #expect(!reach.contains(F.p(0, -330)) && reach.contains(F.p(0, 540)))
    }

    /// Only the part of an outline within reach counts: a U-shaped lake whose arms reach the walker
    /// on both sides, joined 3 km away, leaves the way between its arms clear.
    @Test func onlyThePartWithinReachCounts() {
        let lake = AreaSet.Area(kind: .water, ring: [F.p(100, -50), F.p(150, -50), F.p(150, 3000), F.p(-150, 3000),
                                                    F.p(-150, -50), F.p(-100, -50), F.p(-100, 2900), F.p(100, 2900)])
        let arcs = CompassPlan.arcs(areas: AreaSet(packSHA256: "x", areas: [lake]), reach: reach)
        #expect(arcs.count == 2, "\(arcs)")
        #expect(!arcs.contains { covers($0, 0) }, "north, between the arms, is clear")
        #expect(arcs.contains { covers($0, 90) } && arcs.contains { covers($0, 270) })
    }

    /// Where kinds lie the same way, one kind shows: park before water before busy. The arcs come
    /// lowest rank first and never overlap.
    @Test func oneKindInEachDirectionByRank() throws {
        let set = AreaSet(packSHA256: "x", areas: [square(.busy, 50, -150, 300), square(.water, 100, -150, 200), square(.park, 60, -20, 40)])
        let arcs = CompassPlan.arcs(areas: set, reach: reach)
        let park = try #require(arcs.first { $0.kind == .park })
        #expect(abs(park.start - 71.6) < 1 && abs(park.end - 108.4) < 1, "the park keeps its own directions: \(park)")
        #expect(!arcs.contains { $0.kind != .park && covers($0, 90) })
        #expect(arcs.contains { $0.kind == .water } && arcs.contains { $0.kind == .busy })
        for (i, a) in arcs.enumerated() {
            for b in arcs[(i + 1)...] {
                let overlap = covers(a, b.start + 0.01) || covers(b, a.start + 0.01)
                #expect(!overlap, "\(a) and \(b)")
            }
        }
        let order = arcs.map { CompassPlan.areaRank.firstIndex(of: $0.kind)! }
        #expect(order == order.sorted(by: >), "drawn lowest rank first: \(arcs.map(\.kind))")
    }

    /// The area the walker stands in fills the directions no other area takes.
    @Test func theAreaYouStandInFillsWhatIsLeft() throws {
        let set = AreaSet(packSHA256: "x", areas: [square(.busy, -20, -20, 40), square(.park, 60, -20, 40)])
        let arcs = CompassPlan.arcs(areas: set, reach: reach)
        let park = try #require(arcs.first { $0.kind == .park })
        #expect(abs(park.span - 36.9) < 1)
        let busy = arcs.filter { $0.kind == .busy }
        #expect(abs(busy.map(\.span).reduce(0, +) + park.span - 360) < 0.01)
        #expect(!busy.contains { covers($0, 90) })
        #expect(arcs.first?.kind == .busy, "drawn first")
    }

    /// From oslo-dev A-out's start, the whole route ahead lies within reach, however it winds.
    @Test func theRouteAheadIsAlwaysWithinReach() throws {
        let oslo = try #require(try Fixtures.sitePack("SitePacks/oslo-dev").pack)
        let a = try #require(oslo.legs["A-out"])
        let start = state(on: a, settings: oslo.settings, upTo: 5)
        let reach = CompassPlan.reach(leg: a, state: start, settings: oslo.settings)
        let extra = reach.total - (a.main.length - start.along_m)
        #expect(abs(extra - 5 * 60 * oslo.settings.walkingSpeed_mps) < 0.01, "five minutes of walking: \(extra)")
        for along in stride(from: start.along_m, through: a.main.length, by: 10) {
            #expect(reach.contains(a.main.point(at: along)), "\(along)")
        }
    }

    /// Each turn's picture is a disc fixed on the ground, listed while it reaches into the ring,
    /// turns already passed included (Mason, 11 Dec). Ring and disc are 60 m: a 120 m reach.
    @Test func sectionsAreTheTurnsWhoseDiscReachesTheRing() {
        let pack = F.load(F.pack()).pack!
        let leg = pack.legs["A-out"]!
        func names(_ along: Double) -> [String] {
            CompassPlan.sections(leg: leg, state: state(on: leg, settings: pack.settings, upTo: along), settings: pack.settings).map(\.name)
        }
        // DP1 is 90 m off; DP2 135 m.
        #expect(names(10) == ["DP1"])
        // Between DP1 and DP2: DP1, passed, 40 m behind; DP2 60 m and DP3 96 m ahead.
        #expect(names(140) == ["DP1", "DP2", "DP3"])
        // Just past DP3: DP1, 117 m off, still reaches into the ring; the destination is 90 m off.
        #expect(names(260) == ["DP3", "DP2", DecisionPoint.destinationName, "DP1"])
        // Further on, DP1's disc has left the ring.
        #expect(names(290) == ["DP3", DecisionPoint.destinationName, "DP2"])
    }

    @Test func previewTurnExitAndIcons() throws {
        let pack = F.load(F.pack()).pack!
        let leg = pack.legs["A-out"]!
        let s = state(on: leg, settings: pack.settings, upTo: 50)
        // DP1 is 50 m away, inside the 60 m ring; DP2 is the first turn outside it.
        #expect(CompassPlan.nextIsInsideRing(leg: leg, state: s, settings: pack.settings))
        #expect(CompassPlan.ringTurn(leg: leg, state: s, settings: pack.settings)?.name == "DP1")
        // 10 m in, DP1 is 90 m away, outside the ring: no ring turn.
        #expect(CompassPlan.ringTurn(leg: leg, state: state(on: leg, settings: pack.settings, upTo: 10), settings: pack.settings) == nil)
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

    /// The anchors, the destination and saved places, are on the ring however far they are (Mason, 9 Dec).
    @Test func theAnchorsAreAlwaysOnTheRing() throws {
        let oslo = try #require(try Fixtures.sitePack("SitePacks/oslo-dev").pack)
        let a = try #require(oslo.legs["A-out"])
        let start = state(on: a, settings: oslo.settings, upTo: 5)
        let walker = OverviewPlan.walkerPosition(leg: a, state: start)
        #expect(Geo.distance(walker, a.destination) > 500, "farther than the old 500 m")
        let icon = try #require(CompassPlan.icons(leg: a, state: start, settings: oslo.settings).first { $0.kind == .destination })
        #expect(abs(Geo.signedAngle(from: Geo.bearing(from: walker, to: a.destination), to: icon.bearing)) < 0.01)
        // 3 km away, both anchors are still there.
        let far = Geo.destination(from: a.destination, bearing: 0, distance: 3000)
        let kinds = CompassPlan.icons(leg: a, state: start, settings: oslo.settings, walker: far).map(\.kind)
        #expect(kinds.contains(.destination) && kinds.contains(.place(symbol: "cafe")), "\(kinds)")
        // Where icons overlap, the turn icon is on top, then the destination, then saved places.
        let layers = [CompassPlan.RingIcon.Kind.place(symbol: "cafe"), .destination, .turn(.left)]
            .map { CompassPlan.RingIcon(kind: $0, bearing: 0).layer }
        #expect(layers == layers.sorted() && Set(layers).count == 3)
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


/// The overview frames each stage the same way however the walk goes (Mason, 4 Dec), so its
/// imagery, fetched ahead, is the imagery it shows.
struct StageCameraTests {
    @Test(arguments: ["practice", "A-out", "A-back", "B-out", "B-back"])
    func eachStageIsFramedTheSameWayThroughout(legKey: String) throws {
        let oslo = try #require(try Fixtures.sitePack("SitePacks/oslo-dev").pack)
        let leg = try #require(oslo.legs[legKey])
        for line in leg.pathIDs {
            for seed in [UInt64(2), 7] {
                var engine = NavEngine(leg: leg, settings: oslo.settings)
                let path = try #require(leg.path(line))
                var framed: [String: [LatLon]] = [:]
                var predicted: [LatLon]?
                var lastPassed = 0
                for step in Replay.run(ReplayScript(path: path, speed_mps: oslo.settings.walkingSpeed_mps, noiseSD_m: 3, seed: seed)) {
                    guard let fix = step.fix else { continue }
                    let before = engine.state
                    _ = engine.handle(fix)
                    let s = engine.state
                    guard s.phase == .onRoute else { continue }
                    let framing = OverviewPlan.framing(leg: leg, state: s)
                    #expect(abs(Geo.signedAngle(from: OverviewPlan.stage(leg: leg, state: s).bearing, to: framing.bearing)) < 0.01)
                    let stage = "\(s.activePath)|\(s.passed.count)"
                    if let first = framed[stage] {
                        #expect(first == framing.coordinates, "\(legKey) on \(line): stage \(stage) framed differently at \(step.ms) ms")
                    } else {
                        framed[stage] = framing.coordinates
                    }
                    // Fetched ahead at the last pass: the same framing.
                    if s.passed.count > lastPassed, s.activePath == before.activePath, let predicted {
                        #expect(predicted == framing.coordinates, "\(legKey) on \(line): stage \(stage) not as predicted")
                    }
                    lastPassed = s.passed.count
                    predicted = CapsulePlan.nextStage(leg: leg, state: s).map { OverviewPlan.framing(leg: leg, state: $0).coordinates }
                }
            }
        }
    }
}

/// The imagery is placed on the overview by one perspective mapping (Mason, 4 Dec).
struct HomographyTests {
    @Test func fourPointsFixIt() throws {
        let from = [(x: 0.0, y: 0.0), (x: 100.0, y: 0.0), (x: 0.0, y: 100.0), (x: 100.0, y: 100.0)]
        #expect(Homography(from: from, to: from) == .identity || Homography(from: from, to: from)!.m.enumerated().allSatisfy { abs($1 - Homography.identity.m[$0]) < 1e-12 })
        // A tilted view: the far edge shrinks.
        let to = [(x: 30.0, y: 10.0), (x: 70.0, y: 10.0), (x: 0.0, y: 100.0), (x: 100.0, y: 100.0)]
        let h = try #require(Homography(from: from, to: to))
        for (p, q) in zip(from, to) {
            let r = try #require(h.apply(p.x, p.y))
            #expect(abs(r.x - q.x) < 1e-9 && abs(r.y - q.y) < 1e-9)
        }
        // Straight lines stay straight: the middle of the near edge stays on it.
        let mid = try #require(h.apply(50, 100))
        #expect(abs(mid.y - 100) < 1e-9 && abs(mid.x - 50) < 1e-9)
        // The middle of the square lands nearer the far edge than halfway, as perspective does.
        let centre = try #require(h.apply(50, 50))
        #expect(centre.y < 55)
    }

    @Test func threeInALineHaveNone() {
        let from = [(x: 0.0, y: 0.0), (x: 50.0, y: 0.0), (x: 100.0, y: 0.0), (x: 0.0, y: 100.0)]
        #expect(Homography(from: from, to: from) == nil)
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

    @Test func aWindowTheCapsuleReachesJoinsIt() {
        // DP3 is clear of both circles but not of the capsule between them.
        let members = [M(id: "DP1", point: P(x: 0, y: 0), diameter: 84), M(id: "DP2", point: P(x: 0, y: 90), diameter: 84),
                       M(id: "DP3", point: P(x: 92, y: 45), diameter: 84)]
        #expect(members[2].point.distance(to: members[0].point) > 93 && members[2].point.distance(to: members[1].point) > 93)
        #expect(CapsulePlan.groups(members, ring: 4.5).map { $0.map(\.id) } == [["DP1", "DP2", "DP3"]])
    }

    @Test func aCapsuleRunsFromTheFirstTurnToTheLast() throws {
        let group = [M(id: "DP1", point: P(x: 200, y: 600), diameter: 132), M(id: "DP2", point: P(x: 205, y: 540), diameter: 84),
                     M(id: "DP3", point: P(x: 200, y: 480), diameter: 84)]
        let capsule = try #require(CapsulePlan.capsule(group))
        #expect(capsule.members == ["DP1", "DP2", "DP3"])
        #expect(capsule.start == P(x: 200, y: 600) && capsule.end == P(x: 200, y: 480), "at 1×, the turns stay where they are")
        #expect(capsule.radius == 66, "as wide as the first turn's window")
        let bent = try #require(CapsulePlan.capsule([group[0], M(id: "DP2", point: P(x: 260, y: 540), diameter: 84), group[2]]))
        #expect(bent.radius > 66 + 20, "wide enough for a turn off the axis")
        let discs = CapsulePlan.discs(capsule)
        #expect(discs.first.map { P(x: $0.x, y: $0.y) } == capsule.start && discs.last.map { P(x: $0.x, y: $0.y) } == capsule.end)
        #expect(zip(discs, discs.dropFirst()).allSatisfy { hypot($1.x - $0.x, $1.y - $0.y) <= capsule.radius / 2 + 1e-9 })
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

        // Between reaching DP1 (it has left the overview) and the engine counting it as passed,
        // the next stage is still the one after DP1's pass.
        var reaching = s
        reaching.along_m = try #require(leg.decisionPoints(onPath: "main").first?.along) + 2
        #expect(OverviewPlan.upcoming(leg: leg, state: reaching).first?.point.name == "DP2")
        let after = try #require(CapsulePlan.nextStage(leg: leg, state: reaching))
        #expect(after.passed == s.passed + ["DP1"], "it still looks ahead to DP1's pass")
    }
}
