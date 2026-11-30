import Foundation

/// Records one leg, the same way for both conditions (spec §7): `loc` for every fix, GPS loss
/// and recovery, and whatever else the caller logs (lock, app state, battery, Wayfarer's events).
///
/// A Wayfarer leg passes an `enrich` closure that adds `line`, `along_m` and `off_m` to each
/// `loc`; a control leg passes none, so it never touches navigation code (spec G3).
public final class LegRecorder {
    public let leg: String
    public let url: URL
    public private(set) var clock: LegClock
    public private(set) var wozCount = 0
    public private(set) var isClosed = false

    private let writer: JSONLWriter
    private var watchdog: GPSWatchdog
    private let accuracyMax_m: Double
    private let enrich: ((Fix) -> LegEvent.LocNav?)?
    /// Time source; tests replace it.
    private let now: (LegClock) -> (t: Date, ms: Int64)

    public init(leg: String, url: URL, clock: LegClock = LegClock(), gpsLoss_s: Double, accuracyMax_m: Double,
                enrich: ((Fix) -> LegEvent.LocNav?)? = nil, now: @escaping (LegClock) -> (t: Date, ms: Int64) = { $0.stamp() }) throws {
        self.leg = leg
        self.url = url
        self.clock = clock
        self.accuracyMax_m = accuracyMax_m
        self.enrich = enrich
        self.now = now
        writer = try JSONLWriter(url: url)
        watchdog = GPSWatchdog(loss_s: gpsLoss_s, start_ms: now(clock).ms)
    }

    /// The wall clock and leg milliseconds for something happening now.
    public func stamp() -> (t: Date, ms: Int64) { now(clock) }

    /// Writes an event now, or at a given stamp.
    public func log(_ event: LegEvent, at stamp: (t: Date, ms: Int64)? = nil) {
        guard !isClosed else { return }
        let s = stamp ?? now(clock)
        if case .woz = event { wozCount += 1 }
        writer.append(event.line(t: s.t, ms: s.ms, leg: leg))
    }

    /// A fix: its `loc` line, then `gps_back` if it ends a loss. The fix's own `ms` is used.
    public func record(_ fix: Fix) {
        log(.loc(fix, nav: enrich?(fix)), at: (fix.t, fix.ms))
        if fix.isUsable(accuracyMax_m: accuracyMax_m), watchdog.usableFix(at: fix.ms) == .back {
            log(.gpsBack, at: (fix.t, fix.ms))
        }
    }

    /// Once a second: logs `gps_lost` after `gpsLoss_s` without a usable fix.
    public func tick() {
        let s = now(clock)
        if watchdog.check(at: s.ms) == .lost { log(.gpsLost, at: s) }
    }

    public var gpsLost: Bool { watchdog.isLost }

    /// Ends the leg: `leg_end`, then the file is flushed and closed.
    public func end(reason: String, assisted: Bool) {
        log(.legEnd(reason: reason, assisted: assisted))
        close()
    }

    public func close() {
        guard !isClosed else { return }
        writer.close()
        isClosed = true
    }

    public var stats: (lines: Int, failures: Int, lastError: String?) { writer.stats }
}
