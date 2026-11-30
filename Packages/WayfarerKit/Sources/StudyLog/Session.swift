import Foundation

/// Any JSON value, so `session.json` can carry the site's settings without StudyLog knowing
/// their type (StudyLog depends on nothing; ControlLeg depends on it).
public enum JSONAny: Codable, Sendable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONAny])
    case object([String: JSONAny])

    public init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONAny].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONAny].self)) }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n): try c.encode(n)
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }

    /// Any Encodable value, as JSON.
    public static func from<T: Encodable>(_ value: T) throws -> JSONAny {
        try JSONDecoder().decode(JSONAny.self, from: JSONEncoder().encode(value))
    }
}

/// One leg of a session as `session.json` records it (spec §7 Export).
public struct LegRecord: Codable, Sendable, Equatable {
    public var name: String
    /// The log file, relative to the session folder: `B1-out.jsonl`.
    public var file: String
    public var app: StudyApp
    public var route: String
    public var dir: String
    public var routeLeg: String
    public var start: Date?
    public var end: Date?
    public var endReason: String?
    public var assisted = false
    /// Wizard-of-Oz actions used (spec W2).
    public var fallbackCount = 0
    public var simulated = false
    /// Times the app was relaunched during the leg.
    public var restarts = 0
    /// For resuming a Wayfarer leg after a relaunch: the path followed and the points passed.
    public var navPath: String?
    public var navPassed: [String]?

    public var isDone: Bool { end != nil }

    public init(_ leg: SessionLeg) {
        name = leg.name
        file = "\(leg.name).jsonl"
        app = leg.app
        route = leg.route
        dir = leg.dir
        routeLeg = leg.routeLeg
    }
}

/// A session: its run sheet, what has happened so far, and the leg in progress. Saved after
/// every change, so the run sheet and the active leg survive the app being killed (spec §8).
public struct SessionRecord: Codable, Sendable, Equatable {
    /// The folder name, which is also the export name: `P03-S3-20261201-1012`.
    public var id: String
    public var participant: String
    public var sequence: StudySequence
    public var site: String
    public var packSHA256: String
    public var appBuild: String
    public var iosVersion: String
    public var device: String
    public var settings: JSONAny
    public var created: Date
    public var legs: [LegRecord]
    /// The leg being walked, if any.
    public var activeLeg: String?

    public init(participant: String, sequence: StudySequence, site: String, packSHA256: String, appBuild: String,
                iosVersion: String, device: String, settings: JSONAny, created: Date) {
        id = SessionRecord.folderName(participant: participant, sequence: sequence, date: created)
        self.participant = participant
        self.sequence = sequence
        self.site = site
        self.packSHA256 = packSHA256
        self.appBuild = appBuild
        self.iosVersion = iosVersion
        self.device = device
        self.settings = settings
        self.created = created
        legs = RunSheet.legs(for: sequence).map(LegRecord.init)
    }

    /// `P03-S3-20261201-1012`, in UTC like the log's `t`.
    public static func folderName(participant: String, sequence: StudySequence, date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(format: "%@-%@-%04d%02d%02d-%02d%02d", participant, sequence.rawValue,
                      c.year!, c.month!, c.day!, c.hour!, c.minute!)
    }

    /// The next leg on the run sheet that hasn't been walked.
    public var nextLeg: LegRecord? { legs.first { !$0.isDone } }
    public var isComplete: Bool { legs.allSatisfy(\.isDone) }

    public func leg(_ name: String) -> LegRecord? { legs.first { $0.name == name } }

    public mutating func update(_ name: String, _ change: (inout LegRecord) -> Void) {
        guard let i = legs.firstIndex(where: { $0.name == name }) else { return }
        change(&legs[i])
    }

    // MARK: session.json

    public static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(LogLine.timestamp(date))
        }
        return e
    }()

    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            guard let date = try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "bad date \(text)"))
            }
            return date
        }
        return d
    }()
}

/// Where sessions and simulated test runs live (spec S5: test runs never enter a session).
///
///     <root>/Sessions/<id>/session.json, <leg>.jsonl …
///     <root>/TestRuns/<date>-<routeLeg>.jsonl
public struct SessionStore: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public var sessionsURL: URL { root.appending(path: "Sessions") }
    public var testRunsURL: URL { root.appending(path: "TestRuns") }

    public func folder(for id: String) -> URL { sessionsURL.appending(path: id) }

    public func save(_ session: SessionRecord) throws {
        let folder = folder(for: session.id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: JSONLWriter.protectionAttributes)
        let data = try SessionRecord.encoder.encode(session)
        try data.write(to: folder.appending(path: "session.json"), options: [.atomic])
        #if os(iOS)
        try? FileManager.default.setAttributes(JSONLWriter.protectionAttributes ?? [:], ofItemAtPath: folder.appending(path: "session.json").path)
        #endif
    }

    public func load(_ id: String) throws -> SessionRecord {
        try SessionRecord.decoder.decode(SessionRecord.self, from: Data(contentsOf: folder(for: id).appending(path: "session.json")))
    }

    /// Every saved session, newest first.
    public func all() -> [SessionRecord] {
        let ids = (try? FileManager.default.contentsOfDirectory(atPath: sessionsURL.path)) ?? []
        return ids.compactMap { try? load($0) }.sorted { $0.created > $1.created }
    }

    /// The session with a leg in progress: the app was killed during it.
    public func interrupted() -> SessionRecord? {
        all().first { $0.activeLeg != nil }
    }

    /// The log file for a leg.
    public func logURL(session: SessionRecord, leg: String) -> URL? {
        session.leg(leg).map { folder(for: session.id).appending(path: $0.file) }
    }

    /// A new simulated test run's log file: `20261201-101204-A-out.jsonl` (UTC).
    public func testRunURL(routeLeg: String, date: Date) -> URL {
        let stamp = date.formatted(Date.VerbatimFormatStyle(
            format: "\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
            timeZone: .gmt, calendar: Calendar(identifier: .gregorian)))
        return testRunsURL.appending(path: "\(stamp)-\(routeLeg).jsonl")
    }

    /// Saved simulated test runs, newest first.
    public func testRuns() -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: testRunsURL.path)) ?? []
        return names.filter { $0.hasSuffix(".jsonl") }.sorted(by: >).map { testRunsURL.appending(path: $0) }
    }
}
