import Foundation
import GeoKit
import SitePack

/// The five broken packs of AT1, each made from a good pack with one thing wrong.
enum BrokenPacks {
    struct Breakage: Sendable {
        var name: String
        var file: String
        /// The error the validator must report.
        var expected: String
        var change: @Sendable (inout GPXDocument, SiteSettings) throws -> Void
    }

    static let all: [Breakage] = [
        Breakage(name: "no-main", file: "route-A.gpx", expected: "E-NO-MAIN") { doc, _ in
            guard let i = doc.tracks.firstIndex(where: { $0.name == "main" }) else { throw DevpackError("no main track") }
            doc.tracks[i].name = "route"
        },
        Breakage(name: "no-rejoin", file: "route-A.gpx", expected: "E-NO-REJOIN") { doc, settings in
            guard let main = doc.tracks.first(where: { $0.name == "main" }).map({ Polyline($0.points) }),
                  let i = doc.tracks.firstIndex(where: { $0.name.hasPrefix("alt-") }) else { throw DevpackError("no alternative") }
            // Cut the alternative at its point farthest from the main route.
            let points = doc.tracks[i].points
            let far = points.indices.max { main.distance(to: points[$0]) < main.distance(to: points[$1]) }!
            guard main.distance(to: points[far]) > settings.snap_m else { throw DevpackError("alternative never leaves snap_m") }
            doc.tracks[i].points = Array(points[...far])
        },
        Breakage(name: "dp-beyond-snap", file: "route-B.gpx", expected: "E-DP-FAR") { doc, settings in
            let lines = doc.tracks.map { Polyline($0.points) }
            guard let i = doc.waypoints.firstIndex(where: { $0.type == "decision" && $0.name == "DP3" }) else { throw DevpackError("no DP3") }
            // Move it sideways until it is clearly beyond snap_m from every line.
            let start = doc.waypoints[i].coordinate
            for bearing in stride(from: 0.0, to: 360, by: 45) {
                let moved = Geo.destination(from: start, bearing: bearing, distance: settings.snap_m * 2)
                if lines.allSatisfy({ $0.distance(to: moved) > settings.snap_m + 10 }) {
                    doc.waypoints[i].coordinate = moved
                    return
                }
            }
            throw DevpackError("no direction takes DP3 beyond snap_m")
        },
        Breakage(name: "dest-far", file: "route-A.gpx", expected: "E-DEST-FAR") { doc, settings in
            guard let i = doc.waypoints.firstIndex(where: { $0.type == "destination" }),
                  let main = doc.tracks.first(where: { $0.name == "main" }).map({ Polyline($0.points) }), let end = main.end else {
                throw DevpackError("no destination")
            }
            let away = main.bearing(at: main.length) + 90
            doc.waypoints[i].coordinate = Geo.destination(from: end, bearing: away, distance: settings.arrival_m + 10)
        },
        Breakage(name: "no-decision", file: "route-B.gpx", expected: "E-NO-DECISION") { doc, _ in
            doc.waypoints.removeAll { $0.type == "decision" }
        },
    ]

    static func write(from pack: URL, to root: URL) throws {
        let files = try SitePackLoader.readFiles(in: pack)
        let settings = try JSONDecoder().decode(SiteConfig.self, from: files["site.json"]!).settings
        for breakage in all {
            var doc = try GPXDocument.parse(files[breakage.file]!)
            try breakage.change(&doc, settings)
            var broken = files
            broken[breakage.file] = Data(doc.xml(creator: "wayfarer-devpack").utf8)
            var config = try JSONSerialization.jsonObject(with: files["site.json"]!) as! [String: Any]
            config["id"] = "broken-\(breakage.name)"
            config["name"] = "Broken pack: \(breakage.name) (expects \(breakage.expected))"
            broken["site.json"] = try JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys]) + Data("\n".utf8)

            let folder = root.appending(path: breakage.name)
            try? FileManager.default.removeItem(at: folder)
            for (path, data) in broken {
                let url = folder.appending(path: path)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url)
            }

            let report = SitePackLoader.load(files: broken).report
            let codes = Set(report.errors.map(\.code))
            let ok = codes == [breakage.expected]
            print("\(ok ? "OK  " : "FAIL") \(breakage.name): \(report.errors.map(\.description).joined(separator: "; "))")
            if !ok { throw DevpackError("\(breakage.name) should fail with \(breakage.expected) only, got \(codes.sorted())") }
        }
    }
}
