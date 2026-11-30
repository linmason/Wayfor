// swift-tools-version: 6.0
// devpack: builds development site packs (SitePacks/oslo-dev, SitePacks/broken/*).
// Run from the repo root:  swift run --package-path tools/devpack devpack build tools/devpack/oslo-dev.json SitePacks/oslo-dev

import PackageDescription

let package = Package(
    name: "devpack",
    platforms: [.macOS(.v15)],
    dependencies: [.package(path: "../../Packages/WayfarerKit")],
    targets: [
        .executableTarget(name: "devpack", dependencies: [
            .product(name: "GeoKit", package: "WayfarerKit"),
            .product(name: "SitePack", package: "WayfarerKit"),
        ]),
    ]
)
