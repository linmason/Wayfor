import Foundation

/// A JSON value with a deterministic, compact encoding.
public enum JSONValue: Sendable, Equatable {
    case string(String)
    case int(Int64)
    case double(Double)
    case bool(Bool)
    case null
    case array([JSONValue])
    /// An object whose keys keep the order given.
    case object([(String, JSONValue)])

    /// A number rounded to `places` decimals, e.g. coordinates to 7 places (about 1 cm).
    public static func rounded(_ value: Double, places: Int) -> JSONValue {
        let p = pow(10, Double(places))
        return .double((value * p).rounded() / p)
    }

    public static func == (lhs: JSONValue, rhs: JSONValue) -> Bool {
        lhs.encoded == rhs.encoded
    }

    /// The compact JSON text of this value.
    public var encoded: String {
        var out = ""
        encode(into: &out)
        return out
    }

    func encode(into out: inout String) {
        switch self {
        case .string(let s): JSONValue.encodeString(s, into: &out)
        case .int(let i): out += String(i)
        case .double(let d): out += JSONValue.numberText(d)
        case .bool(let b): out += b ? "true" : "false"
        case .null: out += "null"
        case .array(let items):
            out += "["
            for (i, item) in items.enumerated() {
                if i > 0 { out += "," }
                item.encode(into: &out)
            }
            out += "]"
        case .object(let pairs):
            out += "{"
            for (i, (key, value)) in pairs.enumerated() {
                if i > 0 { out += "," }
                JSONValue.encodeString(key, into: &out)
                out += ":"
                value.encode(into: &out)
            }
            out += "}"
        }
    }

    /// Whole numbers print without a fraction (`6`, not `6.0`), matching the spec's log example.
    /// NaN and infinity aren't JSON, so they become `null`.
    static func numberText(_ d: Double) -> String {
        guard d.isFinite else { return "null" }
        if d == d.rounded(), abs(d) < 1e15 { return String(Int64(d)) }
        return String(d)
    }

    static func encodeString(_ s: String, into out: inout String) {
        out += "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case _ where scalar.value < 0x20:
                out += String(format: "\\u%04x", scalar.value)
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        out += "\""
    }
}

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral, ExpressibleByBooleanLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
    public init(integerLiteral value: Int64) { self = .int(value) }
    public init(floatLiteral value: Double) { self = .double(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
}

/// One line of a JSONL log, with its fields in a fixed order.
///
/// Every line starts `t, ms, ev`; leg logs add `leg` next (spec §7), then the event's own fields
/// in the order they were added.
public struct LogLine: Sendable {
    public private(set) var fields: [(String, JSONValue)]

    /// A leg-log line: `t, ms, ev, leg`, then extras.
    public init(t: Date, ms: Int64, ev: String, leg: String) {
        fields = [("t", .string(LogLine.timestamp(t))), ("ms", .int(ms)), ("ev", .string(ev)), ("leg", .string(leg))]
    }

    /// A line for other logs (for example `spike.jsonl`): `t, ms, ev`, then extras.
    public init(t: Date, ms: Int64, ev: String) {
        fields = [("t", .string(LogLine.timestamp(t))), ("ms", .int(ms)), ("ev", .string(ev))]
    }

    /// Adds a field at the end. Keys stay unique: a key that is already on the line (such as an
    /// event's own `ms`) gets a `_2`, `_3`… suffix, so neither value is lost and the line stays
    /// valid JSON. The logger never crashes over it, since it runs in the field.
    public mutating func append(_ key: String, _ value: JSONValue) {
        var unique = key
        var n = 2
        while fields.contains(where: { $0.0 == unique }) {
            unique = "\(key)_\(n)"
            n += 1
        }
        fields.append((unique, value))
    }

    public func appending(_ key: String, _ value: JSONValue) -> LogLine {
        var copy = self
        copy.append(key, value)
        return copy
    }

    public func appending(_ extras: [(String, JSONValue)]) -> LogLine {
        var copy = self
        for (key, value) in extras { copy.append(key, value) }
        return copy
    }

    /// The line's JSON text, without the trailing newline.
    public var encoded: String {
        JSONValue.object(fields).encoded
    }

    /// UTC wall clock with milliseconds, e.g. `2026-12-01T10:12:04.120Z`, rounded to the nearest
    /// millisecond. `ISO8601FormatStyle` truncates the fraction instead, so a time stored as
    /// `…04.11999…` would print as `.119`; the whole seconds are formatted on their own here.
    public static func timestamp(_ date: Date) -> String {
        let totalMs = (date.timeIntervalSince1970 * 1000).rounded()
        let seconds = (totalMs / 1000).rounded(.down)
        let millis = Int(totalMs - seconds * 1000)
        let whole = Date(timeIntervalSince1970: seconds).formatted(timestampStyle)
        let digits = String(millis)
        return whole.dropLast() + "." + String(repeating: "0", count: 3 - digits.count) + digits + "Z"
    }

    private static let timestampStyle = Date.ISO8601FormatStyle(timeZone: .gmt)
}
