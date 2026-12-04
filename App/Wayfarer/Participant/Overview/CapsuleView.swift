@preconcurrency import MapboxMaps
import GeoKit
import NavEngine
import ParticipantPlan
import SitePack
import SwiftUI

/// Which turns' windows fuse into capsules (Mason, 3–4 Dec). Decided under the camera the map is
/// easing to, so a capsule doesn't come and go while it moves.
enum CapsuleLayout {
    /// The upcoming turns whose windows touch under the map's current camera, as groups of ids in walking order.
    static func groups(map: MapboxMap, leg: RouteLeg, state: NavState, settings: SiteSettings) -> [[String]] {
        let members = OverviewPlan.bubbles(leg: leg, state: state, settings: settings).compactMap { bubble -> CapsulePlan.Member? in
            guard case .decision = bubble.kind, bubble.window else { return nil }
            let p = map.point(for: bubble.coordinate.coordinate)
            guard p.x.isFinite, p.y.isFinite, p.x > -1000, !(p.x == -1 && p.y == -1) else { return nil }
            return CapsulePlan.Member(id: bubble.id, point: .init(x: p.x, y: p.y), diameter: bubble.diameter)
        }
        return CapsulePlan.groups(members, ring: BubbleRing.width).map { $0.map(\.id) }
    }

    /// The map's points per metre at a screen point (by area, so tilt counts once).
    static func mapScale(_ map: MapboxMap, at p: CGPoint) -> Double? {
        let c = map.coordinate(for: p)
        let ground = LatLon(lat: c.latitude, lon: c.longitude)
        let e = map.point(for: Geo.destination(from: ground, bearing: 90, distance: 5).coordinate)
        let n = map.point(for: Geo.destination(from: ground, bearing: 0, distance: 5).coordinate)
        let det = ((e.x - p.x) * (n.y - p.y) - (n.x - p.x) * (e.y - p.y)) / 25
        return det.isFinite && abs(det) > 1e-9 ? sqrt(abs(det)) : nil
    }
}

/// A capsule as drawn now, from where the map puts its turns this frame (they move while the
/// camera eases). Its turns stay where they are on the map: the capsule is a bigger window.
struct LiveCapsule {
    let capsule: CapsulePlan.Capsule

    var start: CGPoint { CGPoint(x: capsule.start.x, y: capsule.start.y) }
    var end: CGPoint { CGPoint(x: capsule.end.x, y: capsule.end.y) }
    var radius: CGFloat { capsule.radius }

    /// The capsule's box on screen.
    func bounds(outset: CGFloat = 0) -> CGRect {
        CGRect(x: min(start.x, end.x) - radius, y: min(start.y, end.y) - radius,
               width: abs(end.x - start.x) + 2 * radius, height: abs(end.y - start.y) + 2 * radius).insetBy(dx: -outset, dy: -outset)
    }
}

/// A stadium from `start` to `end` with `radius`, in the coordinates of the view it fills.
nonisolated struct Stadium: Shape {
    let start: CGPoint
    let end: CGPoint
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let angle = atan2(end.y - start.y, end.x - start.x)
        p.addArc(center: end, radius: radius, startAngle: .radians(angle - .pi / 2), endAngle: .radians(angle + .pi / 2), clockwise: false)
        p.addArc(center: start, radius: radius, startAngle: .radians(angle + .pi / 2), endAngle: .radians(angle + 3 * .pi / 2), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// The capsule's white and blue ring, drawn with the bubbles' rings under the imagery.
struct CapsuleRing: View {
    let live: LiveCapsule

    var body: some View {
        let box = live.bounds(outset: 8)
        let a = CGPoint(x: live.start.x - box.minX, y: live.start.y - box.minY)
        let b = CGPoint(x: live.end.x - box.minX, y: live.end.y - box.minY)
        let blue = BubbleRing.blue(radius: live.radius)
        ZStack {
            Stadium(start: a, end: b, radius: live.radius + 1.5 + blue / 2).stroke(Palette.route, lineWidth: blue)
            Stadium(start: a, end: b, radius: live.radius + 0.75).stroke(.white, lineWidth: 1.5)
        }
        .frame(width: box.width, height: box.height)
        .position(x: box.midX, y: box.midY)
    }
}

/// Where a capsule takes taps: one button for its turns, read in walking order (V0.4).
struct CapsuleTarget: View {
    let live: LiveCapsule
    let bubbles: [Bubble]

    var body: some View {
        let box = live.bounds()
        let a = CGPoint(x: live.start.x - box.minX, y: live.start.y - box.minY)
        let b = CGPoint(x: live.end.x - box.minX, y: live.end.y - box.minY)
        Stadium(start: a, end: b, radius: live.radius)
            .fill(.white.opacity(0.001))
            .contentShape(Stadium(start: a, end: b, radius: live.radius))
            .frame(width: box.width, height: box.height)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(bubbles.map(\.accessibilityLabel).joined(separator: ", then "))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("bubble.\(bubbles.first?.id ?? "")")
            .position(x: box.midX, y: box.midY)
    }
}
