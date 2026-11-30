import ActivityKit
import Foundation

/// The Live Activity for a Wayfarer leg (spec §4.4). Phase 5 builds the real layout; the week-1
/// spike uses the same attributes to test image sizes and update latency.
nonisolated struct WayfarerActivityAttributes: ActivityAttributes {
    nonisolated struct ContentState: Codable, Hashable, Sendable {
        /// The next decision point, e.g. `DP2`.
        var dpId: String
        /// A path relative to the App Group container, e.g. `Images/<packSHA>/A-out-DP2-lock.png`, or nil.
        var imageName: String?
        var minToTurn: Int
        var minLeft: Int
        var arrival: Date
        /// Progress since the last turn, 0...1.
        var progress: Double
        /// An SF Symbol for the turn, e.g. `arrow.turn.up.right`.
        var glyph: String
        /// Extra minutes of an alternative leaving at this turn, if any.
        var altExtraMin: Int?
        var arrived: Bool
        /// Increases with every update, so a render can be matched to the update that caused it.
        var seq: Int
    }

    /// The session leg, e.g. `B1-out`.
    var leg: String
}
