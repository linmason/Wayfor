import Foundation

/// The week-1 spike checks (spec §10.1, docs/build-plan.md Phase 1). Numbers match the plan.
enum SpikeCheck: Int, CaseIterable, Identifiable, Hashable {
    case vibration = 1
    case liveActivity
    case backgroundLogging
    case lockUnlock
    case flyover
    case heading
    case compassView
    case googleMapsLink
    case mapboxOffline

    var id: Int { rawValue }

    /// The `check` field in spike.jsonl.
    var logID: String { "\(rawValue)-\(launchName)" }

    /// The name used with `-WFRunSpike`.
    var launchName: String {
        switch self {
        case .vibration: "vibration"
        case .liveActivity: "live-activity"
        case .backgroundLogging: "bg-logging"
        case .lockUnlock: "lock"
        case .flyover: "flyover"
        case .heading: "heading"
        case .compassView: "compass-view"
        case .googleMapsLink: "gmaps-link"
        case .mapboxOffline: "mapbox"
        }
    }

    init?(launchName: String) {
        guard let match = SpikeCheck.allCases.first(where: { $0.launchName == launchName || String($0.rawValue) == launchName }) else {
            return nil
        }
        self = match
    }

    var title: String {
        switch self {
        case .vibration: "Locked vibration"
        case .liveActivity: "Live Activity images"
        case .backgroundLogging: "Background logging"
        case .lockUnlock: "Lock and unlock"
        case .flyover: "Flyover snapshots"
        case .heading: "Compass heading"
        case .compassView: "Live 3D compass view"
        case .googleMapsLink: "Google Maps link"
        case .mapboxOffline: "Mapbox offline"
        }
    }

    var systemImage: String {
        switch self {
        case .vibration: "iphone.radiowaves.left.and.right"
        case .liveActivity: "platter.filled.bottom.iphone"
        case .backgroundLogging: "location.fill.viewfinder"
        case .lockUnlock: "lock.rotation"
        case .flyover: "building.2"
        case .heading: "safari"
        case .compassView: "location.north.circle"
        case .googleMapsLink: "arrow.up.forward.app"
        case .mapboxOffline: "map"
        }
    }

    /// What the check answers, in a sentence.
    var question: String {
        switch self {
        case .vibration:
            "Does a turn vibration fire while the phone is locked? 20 tries from the background with location running, by system vibration or by a plain local notification with a silent sound."
        case .liveActivity:
            "Which junction-image size does the Live Activity accept, and how long does an update from the background take to show?"
        case .backgroundLogging:
            "Does location keep logging at 1 Hz for 15 minutes while Google Maps is in front? Pass: no gap over 2 s."
        case .lockUnlock:
            "Which detector logs lock and unlock within 1 s? Protected data, the Darwin lock-state notification, app state, or polling."
        case .flyover:
            "Do MapKit snapshots render Flyover 3D at 55° pitch, and does snapshot.point(for:) land where the live map view puts the same point?"
        case .heading:
            "Is the compass heading right? Point the phone along a known bearing and record the error."
        case .compassView:
            "Does a heading-up live 3D view stay smooth for 11 minutes, and what does it cost in battery?"
        case .googleMapsLink:
            "Does the walking-directions link open Google Maps in navigation, not a route preview? 10 tries."
        case .mapboxOffline:
            "Does the bundled Mapbox style load from a downloaded tile region with the network off?"
        }
    }

    /// Where the check gives a real answer.
    var place: String {
        switch self {
        case .flyover, .mapboxOffline: "Simulator and iPhone"
        case .liveActivity, .backgroundLogging: "iPhone (Simulator dry run)"
        default: "iPhone"
        }
    }

    var runsOnSimulator: Bool {
        switch self {
        case .flyover, .mapboxOffline, .liveActivity, .backgroundLogging: true
        default: false
        }
    }
}
