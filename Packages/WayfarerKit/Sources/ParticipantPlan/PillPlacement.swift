import Foundation

/// Where each overview bubble's pill goes (Mason, 2 Dec). Overlapping bubbles fuse into one shape,
/// so a pill hung above its own circle could land on a neighbour. Each pill sits just outside its
/// own circle, clear of every bubble and of the pills already placed: above if it can, otherwise
/// swinging round either side, down to below. The nearest turn chooses first. Screen points, y down.
public enum PillPlacement {
    public struct Disc: Sendable, Equatable {
        public var x: Double
        public var y: Double
        public var r: Double
        public init(x: Double, y: Double, r: Double) { self.x = x; self.y = y; self.r = r }
    }

    /// A pill: its centre and size.
    public struct Box: Sendable, Equatable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double
        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x; self.y = y; self.width = width; self.height = height
        }

        func overlaps(_ other: Box) -> Bool {
            abs(x - other.x) < (width + other.width) / 2 && abs(y - other.y) < (height + other.height) / 2
        }

        func overlaps(_ disc: Disc) -> Bool {
            // The box's nearest point to the disc's centre.
            let nx = min(max(disc.x, x - width / 2), x + width / 2)
            let ny = min(max(disc.y, y - height / 2), y + height / 2)
            return hypot(nx - disc.x, ny - disc.y) < disc.r
        }

        func inside(_ bounds: Box) -> Bool {
            abs(x - bounds.x) <= (bounds.width - width) / 2 && abs(y - bounds.y) <= (bounds.height - height) / 2
        }
    }

    /// Directions tried, in degrees from the right with y down: straight above first, then
    /// swinging out to either side, down to straight below.
    public static let angles: [Double] = [-90, -65, -115, -40, -140, -15, -165, 10, 170, 35, 145, 60, 120, 90]
    /// Space between a circle and its pill.
    public static let gap = 4.0

    /// `discs[i]` is bubble i's circle (with its ring) and `sizes[i]` its pill, or nil for a
    /// bubble without one. Pills stay inside `bounds` when given. Where nothing is clear, the
    /// direction with the fewest collisions wins.
    public static func place(discs: [Disc], sizes: [(width: Double, height: Double)?], bounds: Box? = nil) -> [Box?] {
        var placed: [Box?] = Array(repeating: nil, count: discs.count)
        for (i, disc) in discs.enumerated() {
            guard i < sizes.count, let size = sizes[i] else { continue }
            var best: (box: Box, score: Int)?
            for angle in angles {
                let box = pill(around: disc, size: size, angle: angle)
                var score = discs.filter { box.overlaps($0) }.count * 3
                score += placed.compactMap { $0 }.filter { box.overlaps($0) }.count * 2
                if let bounds, !box.inside(bounds) { score += 1 }
                if best == nil || score < best!.score { best = (box, score) }
                if score == 0 { break }
            }
            placed[i] = best?.box
        }
        return placed
    }

    /// The pill just outside `disc` in the direction `angle`: far enough out that the whole box
    /// clears the circle, touching the gap there.
    static func pill(around disc: Disc, size: (width: Double, height: Double), angle: Double) -> Box {
        let a = angle * .pi / 180
        let reach = abs(cos(a)) * size.width / 2 + abs(sin(a)) * size.height / 2
        let distance = disc.r + gap + reach
        return Box(x: disc.x + cos(a) * distance, y: disc.y + sin(a) * distance, width: size.width, height: size.height)
    }
}
