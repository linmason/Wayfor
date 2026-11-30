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
    ],
    targets: [
        // Geometry: projection, distance, bearing, smoothing.
        .target(name: "GeoKit"),
        // Site pack: GPX, site.json settings, validation, derived values.
        .target(name: "SitePack", dependencies: ["GeoKit"]),
        // Logging: ordered JSONL lines, clocks, writer. Depends on nothing, so ControlLeg stays apart.
        .target(name: "StudyLog"),
        // Navigation state machine (Phase 2).
        .target(name: "NavEngine", dependencies: ["GeoKit", "SitePack", "StudyLog"]),
        // Simulated walks (Phase 2).
        .target(name: "Replay", dependencies: ["GeoKit", "StudyLog"]),
        // Google Maps control legs. Spec G3: depends on StudyLog ONLY, never on NavEngine.
        .target(name: "ControlLeg", dependencies: ["StudyLog"]),

        .testTarget(name: "GeoKitTests", dependencies: ["GeoKit"]),
        .testTarget(name: "SitePackTests", dependencies: ["SitePack"]),
        .testTarget(name: "StudyLogTests", dependencies: ["StudyLog"]),
    ]
)
