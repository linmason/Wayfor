import Foundation

/// The perspective mapping between two pictures of the same flat ground (Mason, 4 Dec). The
/// overview and its imagery are both perspective views of the ground, from cameras that differ a
/// little (MapKit's isn't Mapbox's), so one picture maps onto the other exactly, for anything on
/// the ground, by a single homography: four points seen in both are enough to find it.
public struct Homography: Sendable, Equatable {
    /// Row-major 3 × 3: (x, y) maps to ((m0 x + m1 y + m2) / w, (m3 x + m4 y + m5) / w), with
    /// w = m6 x + m7 y + m8.
    public var m: [Double]

    public static let identity = Homography(m: [1, 0, 0, 0, 1, 0, 0, 0, 1])

    public init(m: [Double]) { self.m = m }

    /// The homography taking each of four points `from` onto its partner in `to`; nil when three
    /// of them are in a line.
    public init?(from: [(x: Double, y: Double)], to: [(x: Double, y: Double)]) {
        guard from.count == 4, to.count == 4 else { return nil }
        // Eight equations in the first eight entries, the last being 1.
        var a = [[Double]]()
        for (p, q) in zip(from, to) {
            a.append([p.x, p.y, 1, 0, 0, 0, -q.x * p.x, -q.x * p.y, q.x])
            a.append([0, 0, 0, p.x, p.y, 1, -q.y * p.x, -q.y * p.y, q.y])
        }
        // Gaussian elimination with partial pivoting.
        for col in 0 ..< 8 {
            guard let pivot = (col ..< 8).max(by: { abs(a[$0][col]) < abs(a[$1][col]) }), abs(a[pivot][col]) > 1e-12 else { return nil }
            a.swapAt(col, pivot)
            for row in 0 ..< 8 where row != col {
                let f = a[row][col] / a[col][col]
                guard f != 0 else { continue }
                for k in col ... 8 { a[row][k] -= f * a[col][k] }
            }
        }
        m = (0 ..< 8).map { a[$0][8] / a[$0][$0] } + [1]
        guard m.allSatisfy(\.isFinite) else { return nil }
    }

    /// Where a point lands; nil behind the camera (w ≤ 0).
    public func apply(_ x: Double, _ y: Double) -> (x: Double, y: Double)? {
        let w = m[6] * x + m[7] * y + m[8]
        guard w > 1e-12 else { return nil }
        return ((m[0] * x + m[1] * y + m[2]) / w, (m[3] * x + m[4] * y + m[5]) / w)
    }
}
