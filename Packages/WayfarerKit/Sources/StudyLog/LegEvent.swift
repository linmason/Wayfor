import Foundation

/// Every event of spec §7, with its extra fields in a fixed order. `LogLine` adds `t, ms, ev, leg`
/// in front, so a line always reads `t, ms, ev, leg, …`.
public enum LegEvent: Sendable, Equatable {
    case legStart(participant: String, sequence: String, app: String, route: String, dir: String, sim: Bool)
    case legEnd(reason: String, assisted: Bool)
    case syncFlash
    case loc(Fix, nav: LocNav?)
    case lock
    case unlock
    case appState(String)
    case battery(level: Double)
    case view(from: String, to: String, via: String)
    case tap(target: String)
    case heading(trueDeg: Double, acc: Double)
    case zone(dp: String, edge: String)
    case dpPass(dp: String, line: String, via: String)
    case cue(dp: String?, kind: String, path: String)
    case routeSwitch(from: String, to: String, via: String)
    case offRoute(off_m: Double)
    case onRoute(off_m: Double)
    case laUpdate(dp: String?, min: Int)
    case arrive
    case gpsLost
    case gpsBack
    case woz(action: String, dp: String?)
    case gmapsOpen(url: String, ok: Bool)
    /// Not in the spec's table; added by the build plan for recovery after the app is killed.
    case appRestart

    /// Wayfarer's additions to a `loc` line.
    public struct LocNav: Sendable, Equatable {
        public var line: String
        public var along_m: Double
        public var off_m: Double

        public init(line: String, along_m: Double, off_m: Double) {
            self.line = line
            self.along_m = along_m
            self.off_m = off_m
        }
    }

    public var name: String {
        switch self {
        case .legStart: "leg_start"
        case .legEnd: "leg_end"
        case .syncFlash: "sync_flash"
        case .loc: "loc"
        case .lock: "lock"
        case .unlock: "unlock"
        case .appState: "app_state"
        case .battery: "battery"
        case .view: "view"
        case .tap: "tap"
        case .heading: "heading"
        case .zone: "zone"
        case .dpPass: "dp_pass"
        case .cue: "cue"
        case .routeSwitch: "route_switch"
        case .offRoute: "off_route"
        case .onRoute: "on_route"
        case .laUpdate: "la_update"
        case .arrive: "arrive"
        case .gpsLost: "gps_lost"
        case .gpsBack: "gps_back"
        case .woz: "woz"
        case .gmapsOpen: "gmaps_open"
        case .appRestart: "app_restart"
        }
    }

    /// The fields after `t, ms, ev, leg`, in the spec's order.
    public var fields: [(String, JSONValue)] {
        switch self {
        case let .legStart(participant, sequence, app, route, dir, sim):
            return [("participant", .string(participant)), ("sequence", .string(sequence)), ("app", .string(app)),
                    ("route", .string(route)), ("dir", .string(dir)), ("sim", .bool(sim))]
        case let .legEnd(reason, assisted):
            return [("reason", .string(reason)), ("assisted", .bool(assisted))]
        case .syncFlash, .lock, .unlock, .arrive, .gpsLost, .gpsBack, .appRestart:
            return []
        case let .loc(fix, nav):
            var f: [(String, JSONValue)] = [
                ("lat", .rounded(fix.lat, places: 7)), ("lon", .rounded(fix.lon, places: 7)),
                ("acc", .rounded(fix.acc, places: 1)), ("spd", Self.known(fix.spd, places: 2)),
                ("crs", Self.known(fix.crs, places: 1)),
            ]
            if let nav {
                f += [("line", .string(nav.line)), ("along_m", .rounded(nav.along_m, places: 1)),
                      ("off_m", .rounded(nav.off_m, places: 1))]
            }
            return f
        case let .appState(state):
            return [("state", .string(state))]
        case let .battery(level):
            return [("level", .rounded(level, places: 2))]
        case let .view(from, to, via):
            return [("from", .string(from)), ("to", .string(to)), ("via", .string(via))]
        case let .tap(target):
            return [("target", .string(target))]
        case let .heading(trueDeg, acc):
            return [("true_deg", .rounded(trueDeg, places: 1)), ("acc", .rounded(acc, places: 1))]
        case let .zone(dp, edge):
            return [("dp", .string(dp)), ("edge", .string(edge))]
        case let .dpPass(dp, line, via):
            return [("dp", .string(dp)), ("line", .string(line)), ("via", .string(via))]
        case let .cue(dp, kind, path):
            return [("dp", dp.map(JSONValue.string) ?? .null), ("kind", .string(kind)), ("path", .string(path))]
        case let .routeSwitch(from, to, via):
            return [("from", .string(from)), ("to", .string(to)), ("via", .string(via))]
        case let .offRoute(off_m), let .onRoute(off_m):
            return [("off_m", .rounded(off_m, places: 1))]
        case let .laUpdate(dp, min):
            return [("dp", dp.map(JSONValue.string) ?? .null), ("min", .int(Int64(min)))]
        case let .woz(action, dp):
            return [("action", .string(action)), ("dp", dp.map(JSONValue.string) ?? .null)]
        case let .gmapsOpen(url, ok):
            return [("url", .string(url)), ("ok", .bool(ok))]
        }
    }

    /// The full log line for this event.
    public func line(t: Date, ms: Int64, leg: String) -> LogLine {
        LogLine(t: t, ms: ms, ev: name, leg: leg).appending(fields)
    }

    private static func known(_ value: Double, places: Int) -> JSONValue {
        value < 0 ? .null : .rounded(value, places: places)
    }
}
