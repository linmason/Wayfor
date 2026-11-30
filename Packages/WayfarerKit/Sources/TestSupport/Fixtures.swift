import Foundation
import GeoKit
import SitePack

/// Shared by the test targets: a small synthetic site pack on a grid, and the repo's real packs.
public enum Fixtures {
    /// The grid's origin, in central Oslo.
    public static let origin = LatLon(lat: 59.91, lon: 10.73)

    /// A point `east` and `north` metres from the origin.
    public static func p(_ east: Double, _ north: Double) -> LatLon {
        let e = Geo.destination(from: origin, bearing: 90, distance: abs(east))
        let x = east < 0 ? Geo.destination(from: origin, bearing: 270, distance: -east) : e
        return north >= 0 ? Geo.destination(from: x, bearing: 0, distance: north)
                          : Geo.destination(from: x, bearing: 180, distance: -north)
    }

    /// Route A on the grid, base at (0, 0):
    ///
    ///     main: (0,0) → (0,100) right → (100,100) left → (100,250); DP3 straight at (100,175)
    ///     alt-park: leaves at DP1 (0,100), west to (-80,100), north to (-80,175) [its DP, right
    ///               turn], east to rejoin at DP3 (100,175). 335 m against 175 m of main: 2 extra minutes.
    ///
    /// Route B is route A mirrored north–south, so lengths and counts match and nothing warns.
    public static func routeA(mirror: Bool = false) -> GPXDocument {
        func q(_ e: Double, _ n: Double) -> LatLon { p(e, mirror ? -n : n) }
        return GPXDocument(
            tracks: [
                .init(name: "main", points: [q(0, 0), q(0, 100), q(100, 100), q(100, 250)]),
                .init(name: "alt-park", type: "park", points: [q(0, 100), q(-80, 100), q(-80, 175), q(100, 175)]),
            ],
            waypoints: [
                .init(coordinate: q(0, 100), name: "DP1", type: "decision"),
                .init(coordinate: q(100, 100), name: "DP2", type: "decision"),
                .init(coordinate: q(100, 175), name: "DP3", type: "decision"),
                .init(coordinate: q(-80, 175), name: "P1", type: "decision"),
                .init(coordinate: q(100, 250), name: "End", type: "destination"),
                .init(coordinate: q(50, 30), name: "F1", type: "foil"),
                .init(coordinate: q(160, 120), name: "F2", type: "foil"),
                .init(coordinate: q(-70, 100), name: "Cafe", type: "place", sym: "cafe"),
            ])
    }

    /// A 120 m square loop from the base, turning right three times.
    public static func practice() -> GPXDocument {
        GPXDocument(
            tracks: [.init(name: "main", points: [p(0, 0), p(0, 30), p(30, 30), p(30, 0), p(0, 0)])],
            waypoints: [
                .init(coordinate: p(0, 30), name: "DP1", type: "decision"),
                .init(coordinate: p(30, 30), name: "DP2", type: "decision"),
                .init(coordinate: p(30, 0), name: "DP3", type: "decision"),
                .init(coordinate: p(0, 0), name: "Base", type: "destination"),
            ])
    }

    public static let siteJSON = #"{"format": 1, "id": "grid", "name": "Grid test site", "base": {"lat": 59.91, "lon": 10.73}}"#

    /// A valid pack, as files by path. Change one file to break one rule.
    public static func pack() -> [String: Data] {
        [
            "site.json": Data(siteJSON.utf8),
            "practice.gpx": Data(practice().xml().utf8),
            "route-A.gpx": Data(routeA().xml().utf8),
            "route-B.gpx": Data(routeA(mirror: true).xml().utf8),
        ]
    }

    public static func load(_ files: [String: Data]) -> (pack: SitePack?, report: ValidationReport) {
        SitePackLoader.load(files: files)
    }

    // MARK: Repo packs

    /// The repository root, found from this file's location.
    public static var repoRoot: URL {
        URL(filePath: #filePath).deletingLastPathComponent()  // TestSupport
            .deletingLastPathComponent()  // Sources
            .deletingLastPathComponent()  // WayfarerKit
            .deletingLastPathComponent()  // Packages
            .deletingLastPathComponent()  // repo
    }

    public static func sitePack(_ relativePath: String) throws -> (pack: SitePack?, report: ValidationReport) {
        try SitePackLoader.load(folder: repoRoot.appending(path: relativePath))
    }
}
