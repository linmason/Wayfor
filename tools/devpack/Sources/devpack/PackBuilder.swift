import Foundation
import GeoKit
import SitePack

/// The input file: via-points per track, plus the waypoints to place (see oslo-dev.json).
struct PackSpec: Decodable {
    var id: String
    var name: String
    var base: LatLon
    var routes: [RouteSpec]

    struct RouteSpec: Decodable {
        var file: String
        var via: [[Double]]
        /// Junctions to use as decision points. Left out: the suggested turns are used (dev aid only).
        var decisions: [[Double]]?
        /// Defaults to the end of the main route.
        var destination: NamedPoint?
        var foils: [NamedPoint]?
        var places: [PlaceSpec]?
        var alternatives: [AltSpec]?
    }

    struct AltSpec: Decodable {
        /// The track name, `alt-<id>`.
        var id: String
        var type: String?
        /// From the junction where it leaves the main route to the one where it rejoins.
        var via: [[Double]]
        var decisions: [[Double]]?
    }

    struct NamedPoint: Decodable {
        var name: String
        var at: [Double]
    }

    struct PlaceSpec: Decodable {
        var name: String
        var sym: String
        var at: [Double]
    }
}

extension Array where Element == Double {
    var latLon: LatLon { LatLon(lat: self[0], lon: self[1]) }
}

enum PackBuilder {
    /// Extra cost per metre for an alternative to reuse the main route, so it takes its own way.
    static let mainReusePenalty = 4.0
    /// Margin around a route's points when downloading OSM data, in degrees (about 250 m).
    static let marginLat = 0.0025, marginLon = 0.0045

    static func build(specURL: URL, out: URL, cache: URL) async throws {
        let specData = try Data(contentsOf: specURL)
        let spec = try JSONDecoder().decode(PackSpec.self, from: specData)
        let rawSettings = (try JSONSerialization.jsonObject(with: specData) as? [String: Any])?["settings"] ?? [String: Any]()
        let settings = try JSONDecoder().decode(SiteSettings.self, from: JSONSerialization.data(withJSONObject: rawSettings))

        var graph = OSMGraph()
        for route in spec.routes {
            let points = route.via + (route.alternatives ?? []).flatMap(\.via) + (route.foils ?? []).map(\.at)
            let lats = points.map { $0[0] }, lons = points.map { $0[1] }
            let data = try await OSMGraph.fetch(south: lats.min()! - marginLat, west: lons.min()! - marginLon,
                                                north: lats.max()! + marginLat, east: lons.max()! + marginLon, cache: cache)
            try graph.add(osmXML: data)
        }

        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for route in spec.routes {
            print("\n== \(route.file)")
            let main = try routeThrough(route.via.map(\.latLon), graph: graph, label: "main")
            let mainEdges = Set(zip(main, main.dropFirst()).map { OSMGraph.Edge($0, $1) })
            let mainPoints = main.map { graph.nodes[$0]!.coordinate }
            printSuggestions(main, graph: graph, settings: settings, label: "main")

            var doc = GPXDocument()
            doc.tracks.append(GPXDocument.Track(name: "main", points: mainPoints))

            let decisions = route.decisions.map { $0.map(\.latLon) } ?? suggestedTurns(main, graph: graph, settings: settings).map(\.1)
            for (i, at) in snap(decisions, to: main, graph: graph).enumerated() {
                doc.waypoints.append(.init(coordinate: at.coordinate, name: "DP\(i + 1)", type: "decision"))
                print("  DP\(i + 1): \(graph.name(of: at.id))\(at.distance > 1 ? String(format: " (moved %.0f m)", at.distance) : "")")
            }

            for alt in route.alternatives ?? [] {
                let nodes = try routeThrough(alt.via.map(\.latLon), graph: graph, label: alt.id, penalised: mainEdges)
                doc.tracks.append(GPXDocument.Track(name: alt.id, type: alt.type, points: nodes.map { graph.nodes[$0]!.coordinate }))
                printSuggestions(nodes, graph: graph, settings: settings, label: alt.id)
                for (i, at) in snap((alt.decisions ?? []).map(\.latLon), to: nodes, graph: graph).enumerated() {
                    doc.waypoints.append(.init(coordinate: at.coordinate, name: "\(alt.id)-DP\(i + 1)", type: "decision"))
                }
            }

            let destination = route.destination ?? PackSpec.NamedPoint(name: "Destination", at: [mainPoints.last!.lat, mainPoints.last!.lon])
            doc.waypoints.append(.init(coordinate: destination.at.latLon, name: destination.name, type: "destination"))
            for foil in route.foils ?? [] {
                doc.waypoints.append(.init(coordinate: foil.at.latLon, name: foil.name, type: "foil"))
            }
            for place in route.places ?? [] {
                doc.waypoints.append(.init(coordinate: place.at.latLon, name: place.name, type: "place", sym: place.sym))
            }
            try doc.xml(creator: "wayfarer-devpack").write(to: out.appending(path: route.file), atomically: true, encoding: .utf8)
        }

        var site: [String: Any] = ["format": 1, "id": spec.id, "name": spec.name,
                                   "base": ["lat": spec.base.lat, "lon": spec.base.lon], "settings": rawSettings]
        site["attribution"] = "Routes derived from OpenStreetMap data, © OpenStreetMap contributors, ODbL"
        let json = try JSONSerialization.data(withJSONObject: site, options: [.prettyPrinted, .sortedKeys])
        try (String(decoding: json, as: UTF8.self) + "\n").write(to: out.appending(path: "site.json"), atomically: true, encoding: .utf8)

        try check(out)
    }

    /// Validates a pack and prints the report.
    static func check(_ folder: URL) throws {
        let (pack, report) = try SitePackLoader.load(folder: folder)
        print("\n== Validation: \(pack == nil ? "BLOCKED" : "OK")")
        for leg in report.legs {
            let turns = leg.decisionPoints.map { "\($0.name) \($0.turn.rawValue) \(Int($0.turnAngle.rounded()))°" }
            print("  \(leg.key.padding(toLength: 8, withPad: " ", startingAt: 0)) \(String(format: "%4.0f", leg.length_m)) m  \(turns.joined(separator: ", "))")
            for alt in leg.alternatives {
                print("           \(alt.id) (\(alt.type ?? "other")): +\(alt.extraMinutes) min, DPs \(alt.decisionPoints.joined(separator: ", "))")
            }
            if !leg.foils.isEmpty { print("           foils: \(leg.foils.joined(separator: ", "))") }
        }
        for issue in report.issues { print("  \(issue)") }
        if let pack { print("  sha256 \(pack.sha256)") }
    }

    // MARK: Routing

    static func routeThrough(_ via: [LatLon], graph: OSMGraph, label: String, penalised: Set<OSMGraph.Edge> = []) throws -> [Int64] {
        var nodes: [Int64] = []
        let snapped = try via.map { p in
            guard let n = graph.nearestNode(to: p) else { throw DevpackError("\(label): no OSM data near \(p)") }
            if n.distance > 25 { print(String(format: "  ! %@: via point %.6f,%.6f is %.0f m from a walkable way", label, p.lat, p.lon, n.distance)) }
            return n.id
        }
        for (a, b) in zip(snapped, snapped.dropFirst()) {
            guard let part = graph.shortestPath(from: a, to: b, penalised: penalised, penalty: mainReusePenalty) else {
                let (pa, pb) = (graph.nodes[a]!.coordinate, graph.nodes[b]!.coordinate)
                throw DevpackError(String(format: "%@: no walkable path from %.6f,%.6f to %.6f,%.6f", label, pa.lat, pa.lon, pb.lat, pb.lon))
            }
            nodes += nodes.last == part.first ? Array(part.dropFirst()) : part
        }
        return nodes
    }

    /// Each point moved to the nearest vertex of the route, in walking order.
    static func snap(_ points: [LatLon], to route: [Int64], graph: OSMGraph) -> [(id: Int64, coordinate: LatLon, distance: Double)] {
        points.compactMap { p in
            route.enumerated().map { i, id in (i, id, Geo.distance(p, graph.nodes[id]!.coordinate)) }.min { $0.2 < $1.2 }
        }
        .sorted { $0.0 < $1.0 }
        .map { ($0.1, graph.nodes[$0.1]!.coordinate, $0.2) }
    }

    /// Junctions where the route turns by more than `turnAngle_deg`. A dev aid: the app never
    /// detects decision points itself (spec §3).
    static func suggestedTurns(_ route: [Int64], graph: OSMGraph, settings: SiteSettings) -> [(Int64, LatLon, Double)] {
        let line = Polyline(route.map { graph.nodes[$0]!.coordinate })
        var result: [(Int64, LatLon, Double)] = []
        var along = 0.0
        for (i, id) in route.enumerated() {
            if i > 0 { along += Geo.distance(graph.nodes[route[i - 1]]!.coordinate, graph.nodes[id]!.coordinate) }
            guard i > 0, i < route.count - 1, graph.degree(of: id) >= 3 else { continue }
            let angle = Geo.signedAngle(from: line.bearing(arrivingAt: along, over: settings.exitLookahead_m),
                                        to: line.bearing(leaving: along, over: settings.exitLookahead_m))
            guard abs(angle) > settings.turnAngle_deg else { continue }
            // Keep the sharper of two suggestions closer than a zone apart.
            if let last = result.last, Geo.distance(last.1, graph.nodes[id]!.coordinate) < settings.zone_m {
                if abs(angle) > abs(last.2) { result[result.count - 1] = (id, graph.nodes[id]!.coordinate, angle) }
                continue
            }
            result.append((id, graph.nodes[id]!.coordinate, angle))
        }
        return result
    }

    /// The named streets a route walks along, in order, with metres on each.
    static func streets(_ route: [Int64], graph: OSMGraph) -> String {
        var parts: [(String, Double)] = []
        for (a, b) in zip(route, route.dropFirst()) {
            let shared = graph.nodes[a]!.names.intersection(graph.nodes[b]!.names).sorted().first ?? "·"
            let d = Geo.distance(graph.nodes[a]!.coordinate, graph.nodes[b]!.coordinate)
            if parts.last?.0 == shared { parts[parts.count - 1].1 += d } else { parts.append((shared, d)) }
        }
        return parts.map { "\($0.0) \(Int($0.1.rounded()))" }.joined(separator: " → ")
    }

    static func printSuggestions(_ route: [Int64], graph: OSMGraph, settings: SiteSettings, label: String) {
        let length = Polyline(route.map { graph.nodes[$0]!.coordinate }).length
        print(String(format: "  %@: %.0f m; streets: %@", label, length, streets(route, graph: graph)))
        print(String(format: "  turns over %.0f°:", settings.turnAngle_deg))
        for (id, c, angle) in suggestedTurns(route, graph: graph, settings: settings) {
            print(String(format: "    %.6f,%.6f  %+4.0f°  %@", c.lat, c.lon, angle, graph.name(of: id)))
        }
    }
}

extension PackBuilder {
    /// Prints the walking path through some points, node by node. An aid for writing via-points.
    static func explore(_ points: [LatLon], cache: URL) async throws {
        let lats = points.map(\.lat), lons = points.map(\.lon)
        var graph = OSMGraph()
        try graph.add(osmXML: try await OSMGraph.fetch(south: lats.min()! - marginLat, west: lons.min()! - marginLon,
                                                       north: lats.max()! + marginLat, east: lons.max()! + marginLon, cache: cache))
        let route = try routeThrough(points, graph: graph, label: "route")
        print(String(format: "%.0f m; %@", Polyline(route.map { graph.nodes[$0]!.coordinate }).length, streets(route, graph: graph)))
        var along = 0.0
        for (i, id) in route.enumerated() {
            if i > 0 { along += Geo.distance(graph.nodes[route[i - 1]]!.coordinate, graph.nodes[id]!.coordinate) }
            let c = graph.nodes[id]!.coordinate
            print(String(format: "  %5.0f m  %.6f,%.6f  deg %d  %@", along, c.lat, c.lon, graph.degree(of: id), graph.name(of: id)))
        }
    }
}
