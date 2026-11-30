import Foundation
import GeoKit

/// Walkable street centrelines from OpenStreetMap, for routing dev packs.
///
/// Why not a foot-routing service: in Oslo, sidewalks are mapped as their own ways, so a foot
/// router zigzags across the street at every junction. Google Maps draws a walking route along
/// the street, so dev routes follow centrelines. Sidewalks cost `sidewalkFactor` times their
/// length, so they are used only to connect squares and parks that touch no street.
///
/// Data © OpenStreetMap contributors, ODbL.
struct OSMGraph {
    struct Node {
        var coordinate: LatLon
        var neighbours: [Int64] = []
        /// Cost per metre to each neighbour, in the same order.
        var factors: [Double] = []
        /// Names of the streets meeting here.
        var names: Set<String> = []
    }

    private(set) var nodes: [Int64: Node] = [:]

    /// Highways a walking route may use. Footways count only when they aren't sidewalks or crossings.
    /// Sidewalks are walkable but discouraged.
    static let sidewalkFactor = 3.0

    static let walkable: Set<String> = [
        "trunk", "primary", "secondary", "tertiary", "residential", "unclassified", "living_street",
        "pedestrian", "footway", "path", "steps", "service",
    ]

    /// Walking is allowed unless the way says otherwise; `foot=yes` overrides a general `access=no`.
    static func allowsWalking(_ tags: [String: String]) -> Bool {
        if let foot = tags["foot"] { return ["yes", "designated", "permissive", "use_sidepath"].contains(foot) }
        return !["no", "private"].contains(tags["access"] ?? "yes")
    }

    mutating func add(osmXML data: Data) throws {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse() else {
            throw DevpackError("OSM data unreadable: \(parser.parserError.map { "\($0)" } ?? "unknown")")
        }
        for (id, c) in reader.coordinates where nodes[id] == nil {
            nodes[id] = Node(coordinate: c)
        }
        for way in reader.ways {
            let tags = way.tags
            guard let highway = tags["highway"], Self.walkable.contains(highway),
                  tags["tunnel"] == nil || tags["tunnel"] == "no", Self.allowsWalking(tags) else { continue }
            let factor = highway == "footway" && tags["footway"] == "sidewalk" ? Self.sidewalkFactor : 1
            for (a, b) in zip(way.nodes, way.nodes.dropFirst()) where nodes[a] != nil && nodes[b] != nil {
                nodes[a]!.neighbours.append(b)
                nodes[a]!.factors.append(factor)
                nodes[b]!.neighbours.append(a)
                nodes[b]!.factors.append(factor)
            }
            if let name = tags["name"] {
                for n in way.nodes where nodes[n] != nil { nodes[n]!.names.insert(name) }
            }
        }
    }

    /// The graph node nearest to `p` that has at least one walkable edge.
    func nearestNode(to p: LatLon) -> (id: Int64, distance: Double)? {
        var best: (Int64, Double)?
        for (id, node) in nodes where !node.neighbours.isEmpty {
            let d = Geo.distance(p, node.coordinate)
            if best == nil || d < best!.1 { best = (id, d) }
        }
        return best
    }

    /// Shortest walk from `start` to `goal`. Edges in `penalised` cost `penalty` times their length,
    /// so an alternative avoids the main route where it can.
    func shortestPath(from start: Int64, to goal: Int64, penalised: Set<Edge> = [], penalty: Double = 1) -> [Int64]? {
        var dist: [Int64: Double] = [start: 0]
        var previous: [Int64: Int64] = [:]
        var queue = MinHeap()
        queue.push(start, 0)
        var done = Set<Int64>()
        while let (u, du) = queue.pop() {
            if u == goal { break }
            guard done.insert(u).inserted, let node = nodes[u] else { continue }
            for (v, factor) in zip(node.neighbours, node.factors) {
                guard let other = nodes[v] else { continue }
                var w = Geo.distance(node.coordinate, other.coordinate) * factor
                if penalised.contains(Edge(u, v)) { w *= penalty }
                if du + w < dist[v] ?? .infinity {
                    dist[v] = du + w
                    previous[v] = u
                    queue.push(v, du + w)
                }
            }
        }
        guard dist[goal] != nil else { return nil }
        var path = [goal]
        while let p = previous[path.last!] { path.append(p) }
        return path.reversed()
    }

    func degree(of id: Int64) -> Int { Set(nodes[id]?.neighbours ?? []).count }

    func name(of id: Int64) -> String {
        let names = nodes[id]?.names.sorted() ?? []
        return names.isEmpty ? "(unnamed)" : names.joined(separator: " × ")
    }

    /// An undirected edge.
    struct Edge: Hashable {
        let a: Int64, b: Int64
        init(_ x: Int64, _ y: Int64) { (a, b) = x < y ? (x, y) : (y, x) }
    }

    // MARK: Download

    /// Downloads (or reads from the cache) the OSM map data for a box. The API allows 50,000
    /// nodes per call, which is plenty for one route at street scale.
    static func fetch(south: Double, west: Double, north: Double, east: Double, cache: URL) async throws -> Data {
        let bbox = String(format: "%.4f,%.4f,%.4f,%.4f", west, south, east, north)
        let file = cache.appending(path: "osm-\(bbox).osm")
        if let data = try? Data(contentsOf: file) { return data }
        var request = URLRequest(url: URL(string: "https://api.openstreetmap.org/api/0.6/map?bbox=\(bbox)")!)
        request.setValue("wayfarer-devpack/1.0 (development data tool)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 120
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw DevpackError("OSM download failed for \(bbox): HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")
        }
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try data.write(to: file)
        return data
    }

    // MARK: Parsing

    private final class Reader: NSObject, XMLParserDelegate {
        struct Way { var nodes: [Int64] = []; var tags: [String: String] = [:] }
        var coordinates: [Int64: LatLon] = [:]
        var ways: [Way] = []
        private var way: Way?

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            switch name {
            case "node":
                if let id = attributes["id"].flatMap(Int64.init), let lat = attributes["lat"].flatMap(Double.init),
                   let lon = attributes["lon"].flatMap(Double.init) {
                    coordinates[id] = LatLon(lat: lat, lon: lon)
                }
            case "way":
                way = Way()
            case "nd":
                if let ref = attributes["ref"].flatMap(Int64.init) { way?.nodes.append(ref) }
            case "tag":
                if way != nil, let k = attributes["k"], let v = attributes["v"] { way?.tags[k] = v }
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "way", let way {
                ways.append(way)
                self.way = nil
            }
        }
    }
}

/// A binary min-heap of (node, cost).
private struct MinHeap {
    private var items: [(Int64, Double)] = []

    mutating func push(_ id: Int64, _ cost: Double) {
        items.append((id, cost))
        var i = items.count - 1
        while i > 0 {
            let parent = (i - 1) / 2
            guard items[i].1 < items[parent].1 else { break }
            items.swapAt(i, parent)
            i = parent
        }
    }

    mutating func pop() -> (Int64, Double)? {
        guard !items.isEmpty else { return nil }
        items.swapAt(0, items.count - 1)
        let top = items.removeLast()
        var i = 0
        while true {
            let l = 2 * i + 1, r = l + 1
            var m = i
            if l < items.count, items[l].1 < items[m].1 { m = l }
            if r < items.count, items[r].1 < items[m].1 { m = r }
            guard m != i else { break }
            items.swapAt(i, m)
            i = m
        }
        return top
    }
}

struct DevpackError: Error, CustomStringConvertible {
    var description: String
    init(_ description: String) { self.description = description }
}
