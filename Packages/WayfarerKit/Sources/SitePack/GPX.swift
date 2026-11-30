import Foundation
import GeoKit

/// A GPX 1.1 file, reduced to what a site pack uses: named tracks and typed waypoints
/// (docs/site-pack-format.md §2). Routes (`<rte>`), metadata and unknown elements are ignored.
public struct GPXDocument: Sendable, Equatable {
    public struct Track: Sendable, Equatable {
        public var name: String
        public var type: String?
        /// All `<trkseg>`s joined in order.
        public var points: [LatLon]

        public init(name: String, type: String? = nil, points: [LatLon]) {
            self.name = name
            self.type = type
            self.points = points
        }
    }

    public struct Waypoint: Sendable, Equatable {
        public var coordinate: LatLon
        public var name: String
        public var type: String?
        public var sym: String?

        public init(coordinate: LatLon, name: String, type: String? = nil, sym: String? = nil) {
            self.coordinate = coordinate
            self.name = name
            self.type = type
            self.sym = sym
        }
    }

    public var tracks: [Track]
    public var waypoints: [Waypoint]

    public init(tracks: [Track] = [], waypoints: [Waypoint] = []) {
        self.tracks = tracks
        self.waypoints = waypoints
    }

    public func waypoints(ofType type: String) -> [Waypoint] {
        waypoints.filter { $0.type == type }
    }

    // MARK: Parsing

    public struct ParseError: Error, Sendable, Equatable, CustomStringConvertible {
        public var reason: String
        public var description: String { reason }
    }

    public static func parse(_ data: Data) throws(ParseError) -> GPXDocument {
        let delegate = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        let ok = parser.parse()
        if let problem = delegate.problem {
            throw ParseError(reason: problem)
        }
        guard ok else {
            let error = parser.parserError.map { ($0 as NSError).localizedDescription } ?? "unreadable XML"
            throw ParseError(reason: "line \(parser.lineNumber): \(error)")
        }
        guard delegate.sawRoot else {
            throw ParseError(reason: "no <gpx> element")
        }
        return GPXDocument(tracks: delegate.tracks, waypoints: delegate.waypoints)
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var tracks: [Track] = []
        var waypoints: [Waypoint] = []
        var sawRoot = false
        var problem: String?

        private var path: [String] = []
        private var text = ""
        private var track: Track?
        private var waypoint: Waypoint?

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            let element = Self.local(name)
            text = ""
            switch (path.last, element) {
            case (nil, "gpx"):
                sawRoot = true
            case ("gpx", "trk"):
                track = Track(name: "", points: [])
            case ("trkseg", "trkpt"), ("gpx", "wpt"):
                guard let lat = attributes["lat"].flatMap(Double.init), let lon = attributes["lon"].flatMap(Double.init),
                      (-90 ... 90).contains(lat), (-180 ... 180).contains(lon) else {
                    fail(parser, "line \(parser.lineNumber): <\(element)> needs numeric lat and lon")
                    return
                }
                if element == "trkpt" {
                    track?.points.append(LatLon(lat: lat, lon: lon))
                } else {
                    waypoint = Waypoint(coordinate: LatLon(lat: lat, lon: lon), name: "")
                }
            default:
                break
            }
            path.append(element)
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            text += string
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            let element = Self.local(name)
            path.removeLast()
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch (path.last, element) {
            case ("trk", "name"): track?.name = value
            case ("trk", "type"): track?.type = value.isEmpty ? nil : value
            case ("wpt", "name"): waypoint?.name = value
            case ("wpt", "type"): waypoint?.type = value.isEmpty ? nil : value
            case ("wpt", "sym"): waypoint?.sym = value.isEmpty ? nil : value
            case ("gpx", "trk"):
                if let track { tracks.append(track) }
                track = nil
            case ("gpx", "wpt"):
                if let waypoint { waypoints.append(waypoint) }
                waypoint = nil
            default:
                break
            }
            text = ""
        }

        private func fail(_ parser: XMLParser, _ reason: String) {
            if problem == nil { problem = reason }
            parser.abortParsing()
        }

        /// Element name without a namespace prefix.
        private static func local(_ name: String) -> String {
            name.split(separator: ":").last.map(String.init) ?? name
        }
    }

    // MARK: Writing

    /// GPX 1.1 text, with waypoints first and 7 decimal places (about 1 cm).
    public func xml(creator: String = "wayfarer") -> String {
        var out = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="\(Self.escape(creator))" xmlns="http://www.topografix.com/GPX/1/1">

        """
        for w in waypoints {
            out += "  <wpt lat=\"\(Self.coordinate(w.coordinate.lat))\" lon=\"\(Self.coordinate(w.coordinate.lon))\">"
            out += "<name>\(Self.escape(w.name))</name>"
            if let type = w.type { out += "<type>\(Self.escape(type))</type>" }
            if let sym = w.sym { out += "<sym>\(Self.escape(sym))</sym>" }
            out += "</wpt>\n"
        }
        for t in tracks {
            out += "  <trk><name>\(Self.escape(t.name))</name>"
            if let type = t.type { out += "<type>\(Self.escape(type))</type>" }
            out += "<trkseg>\n"
            for p in t.points {
                out += "    <trkpt lat=\"\(Self.coordinate(p.lat))\" lon=\"\(Self.coordinate(p.lon))\"/>\n"
            }
            out += "  </trkseg></trk>\n"
        }
        out += "</gpx>\n"
        return out
    }

    private static func coordinate(_ value: Double) -> String {
        String(format: "%.7f", value)
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}
