// swift-tools-version: 6.0
// WayfarerKit: the app's pure Swift logic. No UIKit, MapKit, CoreLocation or ActivityKit,
// so `swift test --package-path Packages/WayfarerKit` runs in seconds without a Simulator.

import PackageDescription

let package = Package(
    name: "WayfarerKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "GeoKit", targets: ["GeoKit"]),
        .library(name: "SitePack", targets: ["SitePack"]),
        .library(name: "StudyLog", targets: ["StudyLog"]),
        .library(name: "NavEngine", targets: ["NavEngine"]),
        .library(name: "Replay", targets: ["Replay"]),
        .library(name: "ControlLeg", targets: ["ControlLeg"]),
        .library(name: "ParticipantPlan", targets: ["ParticipantPlan"]),
    ],
    targets: [
        // Geometry: projection, distance, bearing, smoothing.
        .target(name: "GeoKit"),
        // Site pack: GPX, site.json settings, validation, derived values.
        .target(name: "SitePack", dependencies: ["GeoKit"]),
        // Logging: ordered JSONL lines, clocks, writer. Depends on nothing, so ControlLeg stays apart.
        .target(name: "StudyLog"),
        // Navigation state machine.
        .target(name: "NavEngine", dependencies: ["GeoKit", "SitePack", "StudyLog"]),
        // Simulated walks.
        .target(name: "Replay", dependencies: ["GeoKit", "StudyLog", "SitePack"]),
        // What the participant views show: bubbles, strips, compass ring, drag rule (spec §4).
        .target(name: "ParticipantPlan", dependencies: ["GeoKit", "SitePack", "NavEngine"]),
        // Google Maps control legs. Spec G3: depends on StudyLog ONLY, never on NavEngine.
        .target(name: "ControlLeg", dependencies: ["StudyLog"]),

        // Fixtures shared by the tests: a synthetic grid pack and the repo's SitePacks/.
        .target(name: "TestSupport", dependencies: ["GeoKit", "SitePack"]),

        .testTarget(name: "GeoKitTests", dependencies: ["GeoKit"]),
        .testTarget(name: "SitePackTests", dependencies: ["SitePack", "TestSupport"]),
        .testTarget(name: "StudyLogTests", dependencies: ["StudyLog"]),
        .testTarget(name: "ReplayTests", dependencies: ["Replay", "GeoKit", "SitePack", "TestSupport"]),
        .testTarget(name: "NavEngineTests", dependencies: ["NavEngine", "SitePack", "Replay", "StudyLog", "TestSupport"]),
        .testTarget(name: "ControlLegTests", dependencies: ["ControlLeg", "StudyLog"]),
        .testTarget(name: "ParticipantPlanTests", dependencies: ["ParticipantPlan", "NavEngine", "SitePack", "Replay", "StudyLog", "TestSupport"]),
    ]
)
