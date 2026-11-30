import Foundation

/// One location fix, live or replayed (spec S1: the engine, views and logger can't tell which).
///
/// It lives in StudyLog, not GeoKit, because control legs log fixes too and ControlLeg may depend
/// on StudyLog only (spec G3).
public struct Fix: Sendable, Equatable {
    /// UTC wall clock of the fix.
    public var t: Date
    /// Milliseconds since leg start, on the monotonic leg clock. The engine's timers use this.
    public var ms: Int64
    public var lat: Double
    public var lon: Double
    /// Horizontal accuracy in metres; negative when unknown (and then never usable).
    public var acc: Double
    /// Speed in m/s; negative when unknown.
    public var spd: Double
    /// Course in degrees clockwise from north; negative when unknown.
    public var crs: Double

    public init(t: Date, ms: Int64, lat: Double, lon: Double, acc: Double, spd: Double = -1, crs: Double = -1) {
        self.t = t
        self.ms = ms
        self.lat = lat
        self.lon = lon
        self.acc = acc
        self.spd = spd
        self.crs = crs
    }

    /// Usable for navigation: accuracy known and no worse than `accuracyMax_m` (spec §5).
    public func isUsable(accuracyMax_m: Double) -> Bool {
        acc >= 0 && acc <= accuracyMax_m
    }
}

/// Where fixes come from: Core Location in the app, or a replayed walk (spec S1).
public protocol LocationSource: AnyObject, Sendable {
    var fixes: AsyncStream<Fix> { get }
    func start()
    func stop()
}

/// "No usable fix for `gpsLoss_s`" (spec §5), shared by both conditions so a Wayfarer leg and a
/// Google Maps leg report GPS loss the same way.
public struct GPSWatchdog: Sendable, Equatable {
    public enum Transition: String, Sendable, Equatable {
        case lost = "gps_lost"
        case back = "gps_back"
    }

    public let loss_ms: Int64
    public private(set) var lastUsable_ms: Int64
    public private(set) var isLost = false

    /// The leg starts the clock, so a leg with no fix at all is lost after `loss_s` too.
    public init(loss_s: Double, start_ms: Int64 = 0) {
        loss_ms = Int64((loss_s * 1000).rounded())
        lastUsable_ms = start_ms
    }

    /// A usable fix arrived.
    public mutating func usableFix(at ms: Int64) -> Transition? {
        lastUsable_ms = max(lastUsable_ms, ms)
        guard isLost else { return nil }
        isLost = false
        return .back
    }

    /// Time passed (a tick, or an unusable fix).
    public mutating func check(at ms: Int64) -> Transition? {
        guard !isLost, ms - lastUsable_ms >= loss_ms else { return nil }
        isLost = true
        return .lost
    }
}
