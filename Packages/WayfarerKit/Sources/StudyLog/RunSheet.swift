import Foundation

/// The two conditions.
public enum StudyApp: String, Sendable, Codable, CaseIterable {
    case wayfarer
    case gmaps
}

/// One block of a sequence: an app on a route.
public struct Block: Sendable, Equatable, Codable {
    public var app: StudyApp
    /// `A` or `B`.
    public var route: String
}

/// The four counterbalanced sequences (study plan §3).
public enum StudySequence: String, Sendable, Codable, CaseIterable {
    case s1 = "S1", s2 = "S2", s3 = "S3", s4 = "S4"

    public var blocks: [Block] {
        switch self {
        case .s1: [Block(app: .wayfarer, route: "A"), Block(app: .gmaps, route: "B")]
        case .s2: [Block(app: .gmaps, route: "A"), Block(app: .wayfarer, route: "B")]
        case .s3: [Block(app: .wayfarer, route: "B"), Block(app: .gmaps, route: "A")]
        case .s4: [Block(app: .gmaps, route: "B"), Block(app: .wayfarer, route: "A")]
        }
    }

    /// The study plan's schedule: P01, P05, P09 → S1; P02, P06, P10 → S2; and so on.
    public static func forParticipant(_ participant: String) -> StudySequence? {
        guard participant.hasPrefix("P"), let n = Int(participant.dropFirst()), (1 ... 12).contains(n) else { return nil }
        return allCases[(n - 1) % 4]
    }
}

/// One leg of a session, as the run sheet lists it.
public struct SessionLeg: Sendable, Equatable, Codable {
    /// The log's leg name: `practice-wayfarer`, `B1-out`, …
    public var name: String
    public var app: StudyApp
    /// `practice`, `A` or `B`.
    public var route: String
    /// `loop`, `out` or `back`.
    public var dir: String
    /// The site pack's route leg: `practice`, `A-out`, `A-back`, `B-out` or `B-back`.
    public var routeLeg: String
}

/// The run sheet for one participant (spec §8 step 5): the practice loop with each app in block
/// order, then block 1 out and back, then block 2 out and back.
public enum RunSheet {
    public static func legs(for sequence: StudySequence) -> [SessionLeg] {
        let blocks = sequence.blocks
        var legs = blocks.map {
            SessionLeg(name: "practice-\($0.app.rawValue)", app: $0.app, route: "practice", dir: "loop", routeLeg: "practice")
        }
        for (i, block) in blocks.enumerated() {
            for dir in ["out", "back"] {
                legs.append(SessionLeg(name: "B\(i + 1)-\(dir)", app: block.app, route: block.route, dir: dir,
                                       routeLeg: "\(block.route)-\(dir)"))
            }
        }
        return legs
    }
}
