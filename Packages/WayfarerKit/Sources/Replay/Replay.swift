import Foundation
import GeoKit
import StudyLog

/// A simulated walk (spec §9.1): fixes along a path at walking speed, one per `interval_ms` of
/// simulated time, with seeded GPS noise and scripted faults.
///
/// Time here is the walk's own time: a fix every second of walking. Speed-ups (×2, ×5, ×10) are
/// the app's job, which delivers the same fixes faster; the engine then sees an ordinary walk.
public struct ReplayScript: Sendable {
    public var path: Polyline
    public var speed_mps: Double
    public var interval_ms: Int64
    /// Standard deviation of the GPS noise, in metres (spec S3: default 5).
    public var noiseSD_m: Double
    public var seed: UInt64
    /// The accuracy each fix reports.
    public var accuracy_m: Double
    public var faults: [Fault]
    /// The wall clock at simulated time 0.
    public var startDate: Date

    public init(path: Polyline, speed_mps: Double, interval_ms: Int64 = 1000, noiseSD_m: Double = 0, seed: UInt64 = 1,
                accuracy_m: Double = 5, faults: [Fault] = [], startDate: Date = Date(timeIntervalSince1970: 1_796_119_924)) {
        self.path = path
        self.speed_mps = speed_mps
        self.interval_ms = interval_ms
        self.noiseSD_m = noiseSD_m
        self.seed = seed
        self.accuracy_m = accuracy_m
        self.faults = faults
        self.startDate = startDate
    }

    /// Scripted faults (spec S3). Each happens when the walker reaches `atAlong` on the path.
    public enum Fault: Sendable, Equatable {
        /// Leave the route sideways by `distance_m` and walk straight back.
        case detour(atAlong: Double, distance_m: Double, side: Side)
        /// Stand still for `seconds`.
        case stop(atAlong: Double, seconds: Double)
        /// No fixes for `seconds` while the walker keeps walking.
        case gpsDrop(atAlong: Double, seconds: Double)
        /// Fixes with accuracy `accuracy_m` for `seconds`.
        case badAccuracy(atAlong: Double, seconds: Double, accuracy_m: Double)

        public var along: Double {
            switch self {
            case let .detour(a, _, _), let .stop(a, _), let .gpsDrop(a, _), let .badAccuracy(a, _, _): a
            }
        }
    }

    /// How far back the walker's course is measured: at a corner it's the way they came in, not
    /// the street they turn into.
    public static let courseLookback_m = 10.0

    /// The walker's course on arriving at `along`.
    public static func course(on path: Polyline, at along: Double) -> Double {
        path.bearing(at: max(0, along - courseLookback_m))
    }

    /// Which way a detour leaves the walker's course: `ahead` is walking straight on past a turn.
    public enum Side: Sendable, Equatable, CaseIterable {
        case left, right, ahead

        var turn: Double {
            switch self {
            case .left: -90
            case .right: 90
            case .ahead: 0
            }
        }
    }
}

/// One second of a simulated walk: a fix, or none (GPS dropped).
public enum ReplayStep: Sendable, Equatable {
    case fix(Fix)
    case noFix(ms: Int64)

    public var ms: Int64 {
        switch self {
        case .fix(let f): f.ms
        case .noFix(let ms): ms
        }
    }

    public var fix: Fix? {
        if case .fix(let f) = self { return f }
        return nil
    }
}

public enum Replay {
    /// The walker's true position over time, then sampled into steps.
    public static func run(_ script: ReplayScript) -> [ReplayStep] {
        let moves = plan(script)
        var rng = SplitMix64(seed: script.seed)
        var steps: [ReplayStep] = []
        let total = moves.last.map { $0.end_s } ?? 0
        var ms: Int64 = 0
        while Double(ms) / 1000 <= total + 1e-9 {
            let t = Double(ms) / 1000
            let move = moves.last { $0.start_s <= t + 1e-9 } ?? moves[0]
            let (truth, course, speed) = move.state(at: t)
            if move.noFix {
                steps.append(.noFix(ms: ms))
            } else {
                var p = truth
                if script.noiseSD_m > 0 {
                    let east = rng.gaussian() * script.noiseSD_m, north = rng.gaussian() * script.noiseSD_m
                    p = Geo.destination(from: Geo.destination(from: p, bearing: 90, distance: east), bearing: 0, distance: north)
                }
                steps.append(.fix(Fix(t: script.startDate.addingTimeInterval(t), ms: ms, lat: p.lat, lon: p.lon,
                                      acc: move.accuracy ?? script.accuracy_m, spd: speed, crs: course)))
            }
            ms += script.interval_ms
        }
        return steps
    }

    /// A stretch of the walk.
    struct Move {
        var start_s: Double
        var end_s: Double
        var kind: Kind
        var noFix = false
        var accuracy: Double?

        enum Kind {
            /// Along the path from one position to another.
            case along(Polyline, from: Double, speed: Double)
            /// In a straight line between two points.
            case straight(LatLon, LatLon)
            case still(LatLon, course: Double)
        }

        func state(at t: Double) -> (LatLon, Double, Double) {
            let dt = max(0, min(t, end_s) - start_s)
            switch kind {
            case let .along(path, from, speed):
                let a = from + speed * dt
                return (path.point(at: a), path.bearing(at: a), speed)
            case let .straight(a, b):
                let duration = end_s - start_s
                let f = duration > 0 ? dt / duration : 1
                let p = LatLon(lat: a.lat + (b.lat - a.lat) * f, lon: a.lon + (b.lon - a.lon) * f)
                return (p, Geo.bearing(from: a, to: b), duration > 0 ? Geo.distance(a, b) / duration : 0)
            case let .still(p, course):
                return (p, course, 0)
            }
        }
    }

    static func plan(_ script: ReplayScript) -> [Move] {
        let path = script.path, v = script.speed_mps
        var moves: [Move] = []
        var t = 0.0, along = 0.0
        // Faults that change the walk itself, and windows that only change what GPS reports.
        var windows: [(start: Double, end: Double, noFix: Bool, accuracy: Double?)] = []

        func walk(to target: Double) {
            guard target > along else { return }
            let duration = (target - along) / v
            moves.append(Move(start_s: t, end_s: t + duration, kind: .along(path, from: along, speed: v)))
            t += duration
            along = target
        }

        for fault in script.faults.sorted(by: { $0.along < $1.along }) {
            walk(to: min(fault.along, path.length))
            let here = path.point(at: along), course = ReplayScript.course(on: path, at: along)
            switch fault {
            case let .detour(_, distance, side):
                let out = Geo.destination(from: here, bearing: course + side.turn, distance: distance)
                let duration = distance / v
                moves.append(Move(start_s: t, end_s: t + duration, kind: .straight(here, out)))
                moves.append(Move(start_s: t + duration, end_s: t + 2 * duration, kind: .straight(out, here)))
                t += 2 * duration
            case let .stop(_, seconds):
                moves.append(Move(start_s: t, end_s: t + seconds, kind: .still(here, course: course)))
                t += seconds
            case let .gpsDrop(_, seconds):
                windows.append((t, t + seconds, true, nil))
            case let .badAccuracy(_, seconds, accuracy):
                windows.append((t, t + seconds, false, accuracy))
            }
        }
        walk(to: path.length)
        if moves.isEmpty {
            moves.append(Move(start_s: 0, end_s: 0, kind: .still(path.start ?? LatLon(lat: 0, lon: 0), course: 0)))
        }

        // Split moves at window edges so each piece is wholly inside or outside a window.
        guard !windows.isEmpty else { return moves }
        var cuts = Set<Double>()
        for w in windows { cuts.insert(w.start); cuts.insert(w.end) }
        var pieces: [Move] = []
        for move in moves {
            let inner = cuts.filter { $0 > move.start_s && $0 < move.end_s }.sorted()
            var start = move.start_s
            for edge in inner + [move.end_s] {
                var piece = move
                piece.start_s = start
                piece.end_s = edge
                // Keep the piece's own geometry: walking pieces restart where the walker has got to.
                if case let .along(p, from, speed) = move.kind {
                    piece.kind = .along(p, from: from + speed * (start - move.start_s), speed: speed)
                } else if case let .straight(a, b) = move.kind {
                    let f0 = (start - move.start_s) / (move.end_s - move.start_s)
                    let f1 = (edge - move.start_s) / (move.end_s - move.start_s)
                    piece.kind = .straight(LatLon(lat: a.lat + (b.lat - a.lat) * f0, lon: a.lon + (b.lon - a.lon) * f0),
                                           LatLon(lat: a.lat + (b.lat - a.lat) * f1, lon: a.lon + (b.lon - a.lon) * f1))
                }
                let mid = (start + edge) / 2
                if let w = windows.first(where: { mid >= $0.start && mid < $0.end }) {
                    piece.noFix = w.noFix
                    piece.accuracy = w.accuracy
                }
                pieces.append(piece)
                start = edge
            }
        }
        return pieces
    }
}

/// A small seeded generator, so a replay with the same seed gives the same fixes everywhere.
public struct SplitMix64: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Standard normal, by Box–Muller.
    public mutating func gaussian() -> Double {
        let u1 = max(Double(next() >> 11) / Double(1 << 53), .leastNonzeroMagnitude)
        let u2 = Double(next() >> 11) / Double(1 << 53)
        return (-2 * log(u1)).squareRoot() * cos(2 * .pi * u2)
    }
}
