import Foundation
import GeoKit
import Testing
@testable import Replay

struct ReplayTests {
    static let start = LatLon(lat: 59.91, lon: 10.73)
    /// 270 m due north.
    let line = Polyline([start, Geo.destination(from: start, bearing: 0, distance: 270)])

    @Test func walksAtSpeedWithOneFixASecond() {
        let steps = Replay.run(ReplayScript(path: line, speed_mps: 1.35))
        let fixes = steps.compactMap(\.fix)
        #expect(fixes.count == 201, "270 m at 1.35 m/s is 200 s, fixes at 0…200 s")
        #expect(fixes.map(\.ms) == (0 ... 200).map { Int64($0) * 1000 })
        #expect(abs(Geo.distance(Self.start, LatLon(lat: fixes[100].lat, lon: fixes[100].lon)) - 135) < 0.1)
        #expect(fixes.allSatisfy { abs($0.spd - 1.35) < 1e-9 && abs(Geo.signedAngle(from: 0, to: $0.crs)) < 0.01 })
        #expect(fixes[1].t.timeIntervalSince(fixes[0].t) == 1)
    }

    @Test func noiseIsSeededAndAboutTheRightSize() {
        let a = Replay.run(ReplayScript(path: line, speed_mps: 1.35, noiseSD_m: 5, seed: 7)).compactMap(\.fix)
        let b = Replay.run(ReplayScript(path: line, speed_mps: 1.35, noiseSD_m: 5, seed: 7)).compactMap(\.fix)
        let c = Replay.run(ReplayScript(path: line, speed_mps: 1.35, noiseSD_m: 5, seed: 8)).compactMap(\.fix)
        #expect(a == b)
        #expect(a != c)
        let errors = a.map { line.distance(to: LatLon(lat: $0.lat, lon: $0.lon)) }
        let rms = (errors.map { $0 * $0 }.reduce(0, +) / Double(errors.count)).squareRoot()
        // Distance to the line is one axis of the noise: RMS about 5 m.
        #expect((3.5 ... 6.5).contains(rms), "rms \(rms)")
    }

    @Test func detourLeavesAndComesBack() {
        let steps = Replay.run(ReplayScript(path: line, speed_mps: 1, faults: [.detour(atAlong: 100, distance_m: 20, side: .right)]))
        let offsets = steps.compactMap(\.fix).map { line.distance(to: LatLon(lat: $0.lat, lon: $0.lon)) }
        #expect(abs((offsets.max() ?? 0) - 20) < 0.5)
        #expect(offsets.count == 311, "40 s of detour added to 270 s")
        #expect(offsets.last! < 0.01)
        // The detour goes east, to the right of a walker heading north.
        let far = steps.compactMap(\.fix)[120]
        #expect(far.lon > Self.start.lon)
    }

    @Test func stopHoldsPosition() {
        let fixes = Replay.run(ReplayScript(path: line, speed_mps: 1, faults: [.stop(atAlong: 50, seconds: 10)])).compactMap(\.fix)
        let still = fixes.filter { $0.spd == 0 }
        #expect(still.count >= 10)
        #expect(Set(still.map { "\($0.lat),\($0.lon)" }).count == 1)
    }

    @Test func gpsDropGivesNoFixes() {
        let steps = Replay.run(ReplayScript(path: line, speed_mps: 1, faults: [.gpsDrop(atAlong: 50, seconds: 20)]))
        let missing = steps.filter { $0.fix == nil }
        #expect(missing.count == 20)
        #expect(missing.first?.ms == 50_000)
        // The walker kept walking: no extra time.
        #expect(steps.count == 271)
    }

    @Test func badAccuracyWindow() {
        let fixes = Replay.run(ReplayScript(path: line, speed_mps: 1, faults: [.badAccuracy(atAlong: 10, seconds: 5, accuracy_m: 40)])).compactMap(\.fix)
        #expect(fixes.filter { $0.acc == 40 }.count == 5)
    }
}
