import CryptoKit
import Foundation
import GeoKit

/// `site.json` (docs/site-pack-format.md §3).
public struct SiteConfig: Codable, Sendable, Equatable {
    public var format: Int?
    public var id: String
    public var name: String
    public var base: LatLon
    public var settings: SiteSettings

    public init(format: Int? = 1, id: String, name: String, base: LatLon, settings: SiteSettings = .defaults) {
        self.format = format
        self.id = id
        self.name = name
        self.base = base
        self.settings = settings
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decodeIfPresent(Int.self, forKey: .format)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        base = try c.decode(LatLon.self, forKey: .base)
        settings = try c.decodeIfPresent(SiteSettings.self, forKey: .settings) ?? .defaults
    }
}

/// A validated site pack with every route leg derived.
public struct SitePack: Sendable, Equatable {
    public var config: SiteConfig
    /// `practice`, `A-out`, `A-back`, `B-out`, `B-back`.
    public var legs: [String: RouteLeg]
    /// Hex SHA-256 over every file (format §4): stored in `session.json`, keys the image cache.
    public var sha256: String

    public var settings: SiteSettings { config.settings }

    public static let legKeys = ["practice", "A-out", "A-back", "B-out", "B-back"]
}

public struct ValidationIssue: Sendable, Equatable, CustomStringConvertible {
    public var code: String
    public var message: String
    public var isError: Bool { code.hasPrefix("E-") }
    public var description: String { "\(code) \(message)" }
}

/// What the researcher sees after import (spec §8 step 2).
public struct ValidationReport: Sendable, Equatable {
    public struct LegSummary: Sendable, Equatable {
        public var key: String
        public var length_m: Double
        public var decisionPoints: [DecisionPoint]
        public var alternatives: [(id: String, type: String?, extraMinutes: Int, decisionPoints: [String])]
        public var foils: [String]

        public static func == (a: LegSummary, b: LegSummary) -> Bool {
            a.key == b.key && a.length_m == b.length_m && a.decisionPoints == b.decisionPoints
                && a.foils == b.foils && a.alternatives.map(\.id) == b.alternatives.map(\.id)
        }
    }

    public var issues: [ValidationIssue] = []
    public var legs: [LegSummary] = []

    public var errors: [ValidationIssue] { issues.filter(\.isError) }
    public var warnings: [ValidationIssue] { issues.filter { !$0.isError } }
    /// Errors block a session.
    public var isBlocked: Bool { !errors.isEmpty }
}

/// Reads, validates and derives a site pack. Input is the pack's files by relative path, so a
/// folder, a zip or a test fixture all load the same way.
public enum SitePackLoader {
    public static let requiredRoutes = ["practice.gpx", "route-A.gpx", "route-B.gpx"]

    public static func load(folder: URL) throws -> (pack: SitePack?, report: ValidationReport) {
        load(files: try readFiles(in: folder))
    }

    /// Every regular file under `folder`, by path relative to it. Hidden files are skipped.
    public static func readFiles(in folder: URL) throws -> [String: Data] {
        let root = folder.standardizedFileURL.resolvingSymlinksInPath()
        var files: [String: Data] = [:]
        let keys: [URLResourceKey] = [.isRegularFileKey]
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                          options: [.skipsHiddenFiles]) else { return files }
        for case let url as URL in walker {
            guard try url.resourceValues(forKeys: Set(keys)).isRegularFile == true else { continue }
            let full = url.standardizedFileURL.resolvingSymlinksInPath().path
            let relative = String(full.dropFirst(root.path.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            files[relative] = try Data(contentsOf: url)
        }
        return files
    }

    public static func load(files: [String: Data]) -> (pack: SitePack?, report: ValidationReport) {
        var report = ValidationReport()
        func issue(_ code: String, _ message: String) { report.issues.append(ValidationIssue(code: code, message: message)) }

        // site.json
        var config: SiteConfig?
        if let data = files["site.json"] {
            do {
                config = try JSONDecoder().decode(SiteConfig.self, from: data)
            } catch {
                issue("E-SITE-JSON", "site.json missing or invalid: \(describe(error))")
            }
        } else {
            issue("E-SITE-JSON", "site.json missing or invalid: file not found")
        }
        let settings = config?.settings ?? .defaults

        // Outbound routes.
        var legs: [String: RouteLeg] = [:]
        var outboundFiles: [String: ParsedRoute] = [:]
        for (file, key, route, direction) in [("practice.gpx", "practice", "practice", LegDirection.loop),
                                              ("route-A.gpx", "A-out", "A", .out), ("route-B.gpx", "B-out", "B", .out)] {
            guard let data = files[file] else {
                issue("E-MISSING-FILE", "Required file \(file) missing")
                continue
            }
            guard let parsed = parseRoute(file: file, data: data, requireDestination: true, issue: issue) else { continue }
            outboundFiles[route] = parsed
            let input = RouteLegBuilder.Input(
                key: key, route: route, direction: direction, main: parsed.main, alternatives: parsed.alternatives,
                decisions: parsed.doc.waypoints(ofType: "decision"), destination: parsed.destination ?? parsed.main.last!,
                foils: parsed.doc.waypoints(ofType: "foil"), places: parsed.doc.waypoints(ofType: "place"))
            let (leg, problems) = RouteLegBuilder.build(input, settings: settings)
            reportProblems(problems, file: file, settings: settings, issue: issue)
            checkLeg(leg, file: file, parsed: parsed, base: config?.base, settings: settings, isOutbound: route != "practice", issue: issue)
            legs[key] = leg
        }

        // Return legs.
        for route in ["A", "B"] {
            guard let outbound = outboundFiles[route], let outLeg = legs["\(route)-out"] else { continue }
            let file = "route-\(route).return.gpx"
            var main = Array(outbound.main.reversed())
            var decisions = outbound.doc.waypoints(ofType: "decision")
            var label = "route-\(route).gpx (return)"
            if let data = files[file] {
                label = file
                guard let parsed = parseRoute(file: file, data: data, requireDestination: false, issue: issue) else { continue }
                main = parsed.main
                let own = parsed.doc.waypoints(ofType: "decision")
                let line = Polyline(main)
                decisions = own.isEmpty ? decisions.filter { line.distance(to: $0.coordinate) <= settings.snap_m } : own
            }
            let home = outLeg.main.start!
            let alternatives = settings.returnAlternatives
                ? outbound.alternatives.map { GPXDocument.Track(name: $0.name, type: $0.type, points: $0.points.reversed()) }
                : []
            let input = RouteLegBuilder.Input(
                key: "\(route)-back", route: route, direction: .back, main: main, alternatives: alternatives,
                decisions: decisions, destination: home, places: outbound.doc.waypoints(ofType: "place"))
            let (leg, problems) = RouteLegBuilder.build(input, settings: settings)
            for problem in problems {
                switch problem {
                case .alternativeDoesNotBranch(let id, _), .alternativeDoesNotRejoin(let id, _):
                    issue("W-RETURN-ALT-DROPPED", "Alternative \(id) doesn't fit the return route and is left off it")
                case .decisionTooFar:
                    reportProblems([problem], file: label, settings: settings, issue: issue)
                case .alternativeHasNoDecision, .placeUnattached:
                    break // Already reported for the outbound leg.
                }
            }
            if leg.decisionPoints.isEmpty {
                issue("E-NO-DECISION", "\(label): main route has no decision waypoints")
            }
            checkBranches(leg, settings: settings, issue: issue)
            if let end = leg.main.end, Geo.distance(end, home) > settings.arrival_m {
                issue("E-DEST-FAR", "\(label): destination is \(Self.metres(Geo.distance(end, home))) m from the route end (limit \(Self.metres(settings.arrival_m)) m)")
            }
            legs[leg.key] = leg
        }

        // Routes A and B should match (study plan §6).
        if let a = legs["A-out"], let b = legs["B-out"] {
            let longer = max(a.main.length, b.main.length)
            let differ = longer > 0 ? abs(a.main.length - b.main.length) / longer * 100 : 0
            if differ > settings.abLengthTolerance_pct {
                issue("W-AB-LENGTH", "Routes A and B differ in length by \(Int(differ.rounded()))% (target ≤ \(Self.number(settings.abLengthTolerance_pct))%)")
            }
            if a.decisionPoints.count != b.decisionPoints.count {
                issue("W-AB-DP-COUNT", "Routes A and B have different decision-point counts (\(a.decisionPoints.count) vs \(b.decisionPoints.count))")
            }
        }

        for key in SitePack.legKeys {
            guard let leg = legs[key] else { continue }
            report.legs.append(.init(
                key: key, length_m: leg.main.length, decisionPoints: leg.decisionPoints,
                alternatives: leg.alternatives.map { (id: $0.id, type: $0.type, extraMinutes: $0.extraMinutes, decisionPoints: $0.decisionPoints.map(\.name)) },
                foils: leg.foils.map(\.name)))
        }

        guard !report.isBlocked, let config else { return (nil, report) }
        return (SitePack(config: config, legs: legs, sha256: sha256(files)), report)
    }

    /// SHA-256 over every file, sorted by relative path: `path` + NUL + bytes + NUL.
    public static func sha256(_ files: [String: Data]) -> String {
        var hasher = SHA256()
        for path in files.keys.sorted() {
            hasher.update(data: Data(path.utf8))
            hasher.update(data: Data([0]))
            hasher.update(data: files[path]!)
            hasher.update(data: Data([0]))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Checks

    struct ParsedRoute {
        var doc: GPXDocument
        var main: [LatLon]
        var alternatives: [GPXDocument.Track]
        var destination: LatLon?
    }

    /// Parses one route file and checks what doesn't need derived geometry.
    static func parseRoute(file: String, data: Data, requireDestination: Bool,
                           issue: (String, String) -> Void) -> ParsedRoute? {
        let doc: GPXDocument
        do {
            doc = try GPXDocument.parse(data)
        } catch {
            issue("E-GPX", "\(file): not valid GPX: \(error.reason)")
            return nil
        }
        let mains = doc.tracks.filter { $0.name == "main" }
        if mains.count > 1 { issue("E-MULTI-MAIN", "\(file): more than one main route") }
        guard let main = mains.first, Polyline(main.points).points.count > 1 else {
            issue("E-NO-MAIN", "\(file): no main route (a <trk> named main)")
            return nil
        }
        var names = Set<String>()
        for w in doc.waypoints where !w.name.isEmpty {
            if !names.insert(w.name).inserted { issue("E-DUP-NAME", "\(file): duplicate waypoint name \(w.name)") }
        }
        let destinations = doc.waypoints(ofType: "destination")
        if requireDestination && destinations.count != 1 {
            issue("E-NO-DEST", "\(file): no destination waypoint, or more than one")
        }
        let alternatives = doc.tracks.filter { $0.name.hasPrefix("alt-") && Polyline($0.points).points.count > 1 }
        return ParsedRoute(doc: doc, main: main.points, alternatives: alternatives,
                           destination: destinations.count == 1 ? destinations[0].coordinate : nil)
    }

    static func checkLeg(_ leg: RouteLeg, file: String, parsed: ParsedRoute, base: LatLon?, settings: SiteSettings,
                         isOutbound: Bool, issue: (String, String) -> Void) {
        if leg.decisionPoints.isEmpty {
            issue("E-NO-DECISION", "\(file): main route has no decision waypoints")
        }
        if let destination = parsed.destination, let end = leg.main.end {
            let d = Geo.distance(destination, end)
            if d > settings.arrival_m {
                issue("E-DEST-FAR", "\(file): destination is \(metres(d)) m from the route end (limit \(metres(settings.arrival_m)) m)")
            }
        }
        if let base, let start = leg.main.start, Geo.distance(base, start) > settings.arrival_m {
            issue("W-START-FAR", "\(file): route starts \(metres(Geo.distance(base, start))) m from the base")
        }
        if isOutbound && leg.foils.isEmpty {
            issue("W-NO-FOILS", "\(file): no foil waypoints")
        }
        checkBranches(leg, settings: settings, issue: issue)
        for alt in leg.alternatives
        where Double(alt.extraMinutes) < settings.altExtraMinutesMin || Double(alt.extraMinutes) > settings.altExtraMinutesMax {
            issue("W-ALT-MINUTES", "Alternative \(alt.id) costs \(alt.extraMinutes) extra min (target \(number(settings.altExtraMinutesMin))–\(number(settings.altExtraMinutesMax)))")
        }
    }

    /// A junction image draws an alternative's arm at the decision point where it leaves the
    /// main route, so a branch with no decision point there is shown in no image. A branch at the
    /// leg's start is fine: nobody approaches it.
    static func checkBranches(_ leg: RouteLeg, settings: SiteSettings, issue: (String, String) -> Void) {
        for alt in leg.alternatives where alt.branchAlong > settings.zone_m {
            let covered = leg.decisionPoints.contains {
                alt.branchAlong >= $0.along - settings.zone_m && alt.branchAlong <= $0.along + settings.turn_m
            }
            guard !covered else { continue }
            let nearest = leg.decisionPoints.map { abs($0.along - alt.branchAlong) }.min() ?? alt.branchAlong
            issue("W-ALT-BRANCH-NO-DP", "\(leg.key): alternative \(alt.id) leaves the main route \(metres(nearest)) m from the nearest decision point, so no junction image shows it")
        }
    }

    static func reportProblems(_ problems: [RouteLegBuilder.Problem], file: String, settings: SiteSettings,
                       issue: (String, String) -> Void) {
        for problem in problems {
            switch problem {
            case .alternativeDoesNotBranch(let id, let d):
                issue("E-NO-BRANCH", "\(file): alternative \(id) doesn't start on the main route (\(metres(d)) m away, limit \(metres(settings.snap_m)) m)")
            case .alternativeDoesNotRejoin(let id, _):
                issue("E-NO-REJOIN", "\(file): alternative \(id) never rejoins the main route")
            case .decisionTooFar(let name, let d):
                issue("E-DP-FAR", "\(file): decision point \(name) is \(metres(d)) m from any route (limit \(metres(settings.snap_m)) m)")
            case .alternativeHasNoDecision(let id):
                issue("W-ALT-NO-DP", "Alternative \(id) has no decision point; its bubble goes at its farthest point")
            case .placeUnattached(let name):
                issue("W-PLACE-UNATTACHED", "Place \(name) is not within \(metres(settings.savedPlaceAttach_m)) m of any alternative")
            }
        }
    }

    static func metres(_ d: Double) -> String { String(Int(d.rounded())) }

    static func number(_ x: Double) -> String {
        x == x.rounded() ? String(Int(x)) : String(x)
    }

    static func describe(_ error: any Error) -> String {
        switch error {
        case DecodingError.keyNotFound(let key, _): return "missing \(key.stringValue)"
        case DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context):
            let path = context.codingPath.map(\.stringValue).joined(separator: ".")
            return path.isEmpty ? context.debugDescription : "wrong type for \(path)"
        case DecodingError.dataCorrupted(let context): return context.underlyingError.map { "\($0.localizedDescription)" } ?? "not valid JSON"
        default: return String(describing: error)
        }
    }
}
