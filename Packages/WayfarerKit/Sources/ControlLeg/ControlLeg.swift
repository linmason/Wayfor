import Foundation
import StudyLog

/// Google Maps control legs (spec §7.1). A skeleton until Phase 5.
///
/// Spec G3: this module depends on StudyLog only. Wayfarer's navigation code never imports it,
/// and it never sees NavEngine, so taking it out leaves Wayfarer unchanged. Coordinates are
/// plain numbers here for the same reason (no GeoKit).
public enum ControlLeg {
    /// The walking-navigation link of spec §7.1.
    public static func navigationURL(lat: Double, lon: Double) -> URL {
        var components = URLComponents(string: "https://www.google.com/maps/dir/")!
        components.queryItems = [
            URLQueryItem(name: "api", value: "1"),
            URLQueryItem(name: "destination", value: String(format: "%.6f,%.6f", lat, lon)),
            URLQueryItem(name: "travelmode", value: "walking"),
            URLQueryItem(name: "dir_action", value: "navigate"),
        ]
        return components.url!
    }

    /// The hand-off event (spec G1): logged whether or not Google Maps opened.
    public static func handOff(url: URL, opened: Bool) -> LegEvent {
        .gmapsOpen(url: url.absoluteString, ok: opened)
    }
}
