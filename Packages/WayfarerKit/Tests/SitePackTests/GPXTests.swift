import Foundation
import Testing
@testable import SitePack
import GeoKit

struct GPXTests {
    @Test func parsesTracksAndWaypoints() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1">
          <metadata><name>ignored</name></metadata>
          <wpt lat="59.91196" lon="10.73388"><name>DP1</name><type>decision</type></wpt>
          <wpt lat="59.91120" lon="10.73700"><name>Cafe</name><type>place</type><sym>cafe</sym></wpt>
          <rte><rtept lat="1" lon="1"/></rte>
          <trk><name>main</name>
            <trkseg><trkpt lat="59.9123" lon="10.7331"/><trkpt lat="59.9120" lon="10.7339"><ele>4</ele></trkpt></trkseg>
            <trkseg><trkpt lat="59.9118" lon="10.7345"/></trkseg>
          </trk>
          <trk><name>alt-park</name><type>park</type><trkseg><trkpt lat="59.9" lon="10.7"/></trkseg></trk>
        </gpx>
        """
        let doc = try GPXDocument.parse(Data(xml.utf8))
        #expect(doc.tracks.map(\.name) == ["main", "alt-park"])
        #expect(doc.tracks[0].points.count == 3, "segments are joined in order")
        #expect(doc.tracks[1].type == "park")
        #expect(doc.waypoints.count == 2)
        #expect(doc.waypoints[0] == GPXDocument.Waypoint(coordinate: LatLon(lat: 59.91196, lon: 10.73388), name: "DP1", type: "decision"))
        #expect(doc.waypoints[1].sym == "cafe")
    }

    @Test func namespacePrefixesAreIgnored() throws {
        let xml = #"<g:gpx xmlns:g="http://www.topografix.com/GPX/1/1"><g:trk><g:name>main</g:name><g:trkseg><g:trkpt lat="1" lon="2"/></g:trkseg></g:trk></g:gpx>"#
        let doc = try GPXDocument.parse(Data(xml.utf8))
        #expect(doc.tracks.first?.points == [LatLon(lat: 1, lon: 2)])
    }

    @Test func rejectsBadInput() {
        #expect(throws: GPXDocument.ParseError.self) { try GPXDocument.parse(Data("not xml".utf8)) }
        #expect(throws: GPXDocument.ParseError.self) { try GPXDocument.parse(Data("<kml></kml>".utf8)) }
        let badPoint = #"<gpx><trk><name>main</name><trkseg><trkpt lat="north" lon="1"/></trkseg></trk></gpx>"#
        #expect(throws: GPXDocument.ParseError.self) { try GPXDocument.parse(Data(badPoint.utf8)) }
        let outOfRange = #"<gpx><wpt lat="91" lon="1"><name>x</name></wpt></gpx>"#
        #expect(throws: GPXDocument.ParseError.self) { try GPXDocument.parse(Data(outOfRange.utf8)) }
    }

    @Test func writtenGPXParsesBackTheSame() throws {
        let doc = GPXDocument(
            tracks: [.init(name: "main", points: [LatLon(lat: 59.9123456, lon: 10.7331234), LatLon(lat: 59.91, lon: 10.73)]),
                     .init(name: "alt-x", type: "water", points: [LatLon(lat: 59.9, lon: 10.7)])],
            waypoints: [.init(coordinate: LatLon(lat: 59.91, lon: 10.73), name: "Café & <bar>", type: "place", sym: "cafe")])
        #expect(try GPXDocument.parse(Data(doc.xml().utf8)) == doc)
    }
}
