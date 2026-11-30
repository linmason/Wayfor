import Foundation

/// The two clocks on every log line: `t` is the UTC wall clock, `ms` is milliseconds since the
/// clock started, from `ContinuousClock`, which keeps counting while the phone sleeps and never
/// jumps when the wall clock is corrected.
public struct LegClock: Sendable {
    public let startInstant: ContinuousClock.Instant
    public let startDate: Date

    public init() {
        startInstant = ContinuousClock.now
        startDate = Date()
    }

    /// Picks up a leg that started at `startDate`, after the app was killed and relaunched
    /// (spec §8 Recovery). The monotonic clock restarted with the process, so the time since the
    /// start comes from the wall clock once, and counts monotonically from there.
    public init(resuming startDate: Date, now: Date = Date()) {
        let elapsed = max(now.timeIntervalSince(startDate), 0)
        startInstant = ContinuousClock.now - .milliseconds(Int64((elapsed * 1000).rounded()))
        self.startDate = startDate
    }

    /// The wall clock and monotonic milliseconds for an event happening now.
    public func stamp() -> (t: Date, ms: Int64) {
        let elapsed = ContinuousClock.now - startInstant
        return (Date(), LegClock.milliseconds(elapsed))
    }

    /// Milliseconds since the clock started, at `instant`.
    public func ms(at instant: ContinuousClock.Instant) -> Int64 {
        LegClock.milliseconds(instant - startInstant)
    }

    public static func milliseconds(_ d: Duration) -> Int64 {
        let (seconds, attoseconds) = d.components
        return seconds * 1000 + attoseconds / 1_000_000_000_000_000
    }
}
