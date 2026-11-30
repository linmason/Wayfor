import Foundation

/// Smooths a compass heading over time without the 359° → 0° jump.
///
/// It averages unit vectors with an exponential filter whose time constant is `timeConstant_s`
/// (the site setting `headingSmoothing_s`, 0.3 s by default), so the result doesn't depend on
/// how often samples arrive.
public struct HeadingSmoother: Sendable {
    public var timeConstant_s: Double
    private var x = 0.0
    private var y = 0.0
    private var hasValue = false

    public init(timeConstant_s: Double) {
        self.timeConstant_s = timeConstant_s
    }

    /// The smoothed heading in [0, 360), or nil before the first sample.
    public var value: Double? {
        guard hasValue else { return nil }
        return Geo.normalizedDegrees(atan2(y, x) * 180 / .pi)
    }

    /// Feeds one heading sample taken `dt_s` seconds after the previous one, and returns the smoothed heading.
    @discardableResult
    public mutating func update(heading degrees: Double, dt_s: Double) -> Double {
        let θ = degrees * .pi / 180
        if !hasValue || timeConstant_s <= 0 {
            x = cos(θ); y = sin(θ); hasValue = true
        } else {
            let α = 1 - exp(-max(0, dt_s) / timeConstant_s)
            x += α * (cos(θ) - x)
            y += α * (sin(θ) - y)
        }
        return value ?? degrees
    }

    public mutating func reset() {
        hasValue = false
    }
}
