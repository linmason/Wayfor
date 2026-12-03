@preconcurrency import MapboxMaps
import GeoKit
import NavEngine
import ParticipantPlan
import SitePack
import SwiftUI

/// The capsules the overview shows for a state, under the map's current camera (Mason, 3 Dec).
enum CapsuleLayout {
    struct Planned: Equatable {
        let capsule: CapsulePlan.Capsule
        let render: CapsulePlan.Render
    }

    static func plan(map: MapboxMap, leg: RouteLeg, state: NavState, settings: SiteSettings, screen: CGSize) -> [Planned] {
        let members = OverviewPlan.bubbles(leg: leg, state: state, settings: settings).compactMap { bubble -> CapsulePlan.Member? in
            guard case .decision = bubble.kind, bubble.image != nil else { return nil }
            let p = map.point(for: bubble.coordinate.coordinate)
            guard p.x.isFinite, p.y.isFinite, p.x > -1000 else { return nil }
            return CapsulePlan.Member(id: bubble.id, point: .init(x: p.x, y: p.y), diameter: bubble.diameter)
        }
        let stage = OverviewPlan.stage(leg: leg, state: state)
        // A bubble shows about its camera distance ÷ 1.5 of ground across (Mapbox's field of view).
        let span = settings.snapshot.distance_m / 1.5
        func scale(_ p: CapsulePlan.Point) -> Double? { mapScale(map, at: CGPoint(x: p.x, y: p.y)) }
        return CapsulePlan.groups(members, ring: BubbleRing.width).compactMap { group in
            let longest = min(2.6 * group[0].diameter, Double(screen.width) - 32)
            guard let capsule = CapsulePlan.capsule(group, mapScale: scale, span_m: span, maxLength: longest),
                  let k = scale(capsule.centre) else { return nil }
            let c = map.coordinate(for: CGPoint(x: capsule.centre.x, y: capsule.centre.y))
            let render = CapsulePlan.render(capsule, leg: leg, state: state, centre: LatLon(lat: c.latitude, lon: c.longitude),
                                            mapScale: k, stage: stage, settings: settings)
            return Planned(capsule: capsule, render: render)
        }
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

/// A capsule as drawn now: its plan's turns and zoom, laid out from where the map puts its turns
/// this frame (they move while the camera eases).
struct LiveCapsule {
    let planned: CapsuleLayout.Planned
    let capsule: CapsulePlan.Capsule

    init?(_ planned: CapsuleLayout.Planned, points: [String: CGPoint]) {
        guard let first = planned.capsule.members.first, let last = planned.capsule.members.last,
              let a = points[first], let b = points[last], planned.capsule.members.allSatisfy({ points[$0] != nil }) else { return nil }
        let m = planned.capsule.magnification
        let centre = CapsulePlan.Point(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        var positions: [String: CapsulePlan.Point] = [:]
        for id in planned.capsule.members {
            let p = points[id]!
            positions[id] = .init(x: centre.x + m * (p.x - centre.x), y: centre.y + m * (p.y - centre.y))
        }
        self.planned = planned
        capsule = CapsulePlan.Capsule(members: planned.capsule.members, centre: centre, magnification: m,
                                      radius: planned.capsule.radius, positions: positions,
                                      start: positions[first]!, end: positions[last]!)
    }

    var centre: CGPoint { CGPoint(x: capsule.centre.x, y: capsule.centre.y) }
    var start: CGPoint { CGPoint(x: capsule.start.x, y: capsule.start.y) }
    var end: CGPoint { CGPoint(x: capsule.end.x, y: capsule.end.y) }
    var radius: CGFloat { capsule.radius }
    func position(_ id: String) -> CGPoint? { capsule.positions[id].map { CGPoint(x: $0.x, y: $0.y) } }

    /// The capsule's box on screen.
    func bounds(outset: CGFloat = 0) -> CGRect {
        CGRect(x: min(start.x, end.x) - radius, y: min(start.y, end.y) - radius,
               width: abs(end.x - start.x) + 2 * radius, height: abs(end.y - start.y) + 2 * radius).insetBy(dx: -outset, dy: -outset)
    }
}

/// A stadium from `start` to `end` with `radius`, in the coordinates of the view it clips.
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

/// The capsule's white and blue ring, drawn with the bubbles' rings under every picture.
struct CapsuleRing: View {
    let live: LiveCapsule

    var body: some View {
        let box = live.bounds(outset: 8)
        let a = CGPoint(x: live.start.x - box.minX, y: live.start.y - box.minY)
        let b = CGPoint(x: live.end.x - box.minX, y: live.end.y - box.minY)
        ZStack {
            Stadium(start: a, end: b, radius: live.radius + 4).fill(Palette.route)
            Stadium(start: a, end: b, radius: live.radius + 1.5).fill(.white)
        }
        .frame(width: box.width, height: box.height)
        .position(x: box.midX, y: box.midY)
    }
}

/// The capsule's picture: one render at one zoom, bent onto the map's view, clipped to the
/// stadium. The picture's own centre goes where the capsule's zoom puts that ground, so a picture
/// taken from a slightly different camera (fetched ahead) still lines up. Until it's ready, the
/// turns' own bubble pictures stand in.
struct CapsuleFace: View {
    @Environment(StudyModel.self) private var study
    let live: LiveCapsule
    let projection: MapProjection
    /// The capsule's turns, in walking order, for the stand-in.
    let bubbles: [Bubble]
    let sha: String

    var body: some View {
        let box = live.bounds()
        let a = CGPoint(x: live.start.x - box.minX, y: live.start.y - box.minY)
        let b = CGPoint(x: live.end.x - box.minX, y: live.end.y - box.minY)
        let _ = study.capsules.generation
        ZStack(alignment: .topLeading) {
            Color.white
            if let picture = study.capsules.picture(live.planned.render, sha: sha), let t = transform(picture, origin: box.origin) {
                Image(uiImage: picture.image)
                    .resizable()
                    .frame(width: picture.image.size.width, height: picture.image.size.height)
                    .transformEffect(t)
                    .frame(width: box.width, height: box.height, alignment: .topLeading)
            } else {
                // Stand-in: the turns' own pictures, farthest first.
                ForEach(bubbles.reversed()) { bubble in
                    if let image = bubble.image, let p = live.position(bubble.id) {
                        BubblePicture(look: BubbleLook(image: image, local: localView(at: bubble.coordinate)), sha: sha)
                            .frame(width: bubble.diameter, height: bubble.diameter)
                            .clipShape(Circle())
                            .position(x: p.x - box.minX, y: p.y - box.minY)
                    }
                }
            }
        }
        .frame(width: box.width, height: box.height)
        .clipShape(Stadium(start: a, end: b, radius: live.radius))
        .contentShape(Stadium(start: a, end: b, radius: live.radius))
        .position(x: box.midX, y: box.midY)
    }

    /// The map's view at a point on the ground: where 5 m east and north of it land.
    private func localView(at c: LatLon) -> LocalView? {
        guard let p = projection.point(c), let e = projection.point(Geo.destination(from: c, bearing: 90, distance: 5)),
              let n = projection.point(Geo.destination(from: c, bearing: 0, distance: 5)) else { return nil }
        return LocalView(at: p, east: e, north: n)
    }

    /// Picture points to the box's: undo the picture's own view of the ground, apply the map's,
    /// enlarge by the capsule's zoom about its centre.
    private func transform(_ picture: CapsuleStore.Picture, origin: CGPoint) -> CGAffineTransform? {
        let ground = picture.made.centre
        guard let p = projection.point(ground), let local = localView(at: ground) else { return nil }
        let m = live.capsule.magnification
        let det = picture.east.dx * picture.north.dy - picture.north.dx * picture.east.dy
        guard abs(det) > 1e-9 else { return nil }
        // Picture → ground is the inverse of [east north]; then ground → screen, times m.
        let ia = picture.north.dy / det, ib = -picture.east.dy / det, ic = -picture.north.dx / det, id = picture.east.dx / det
        let a = m * (local.east.dx * ia + local.north.dx * ib)
        let c = m * (local.east.dx * ic + local.north.dx * id)
        let b = m * (local.east.dy * ia + local.north.dy * ib)
        let d = m * (local.east.dy * ic + local.north.dy * id)
        guard [a, b, c, d].allSatisfy(\.isFinite) else { return nil }
        // Where the capsule shows that ground: its centre plus m times the way there on the map.
        let target = CGPoint(x: live.centre.x + m * (p.x - live.centre.x) - origin.x, y: live.centre.y + m * (p.y - live.centre.y) - origin.y)
        return CGAffineTransform(translationX: -picture.centre.x, y: -picture.centre.y)
            .concatenating(CGAffineTransform(a: a, b: b, c: c, d: d, tx: 0, ty: 0))
            .concatenating(CGAffineTransform(translationX: target.x, y: target.y))
    }
}
