import GeoKit
import NavEngine
import ParticipantPlan
import SitePack
import SwiftUI

/// Ground to screen, for drawing the route: the ring's own projection, or the pull's camera.
nonisolated protocol GroundProjection {
    /// Where a ground point goes; nil if it can't be placed (behind the camera).
    func place(_ p: LatLon) -> CGPoint?
    /// A line along ground points, cut where it can't be placed.
    func line(_ points: [LatLon]) -> Path
}

/// A camera over the ground, for the pull from compass mode's ring to the first strip (T3): it
/// looks at `target`, which lands on `screen`, along `heading`, tilted `pitch` degrees from
/// straight down, `scale` points per metre across the view there. `focal` is its focal length in
/// points: the strip's camera's, so tilting it looks as the strip does (`SnapshotCamera.standoff`).
/// Straight down, it is the ring's projection.
nonisolated struct PullCamera: GroundProjection {
    var target: LatLon
    var heading: Double
    var pitch: Double
    var scale: Double
    var focal: Double
    var screen: CGPoint

    /// How far from the camera a point must be, as a share of the target's distance, to be placed.
    static let near = 0.2

    /// The camera `s` of the way from `a` to `b`: its scale changes by the same factor at each
    /// step, so the zoom looks even; its heading turns the short way round.
    static func between(_ a: PullCamera, _ b: PullCamera, _ s: Double) -> PullCamera {
        let turn = (b.heading - a.heading + 540).truncatingRemainder(dividingBy: 360) - 180
        return PullCamera(target: LatLon(lat: a.target.lat + (b.target.lat - a.target.lat) * s, lon: a.target.lon + (b.target.lon - a.target.lon) * s),
                          heading: a.heading + turn * s, pitch: a.pitch + (b.pitch - a.pitch) * s,
                          scale: a.scale * pow(b.scale / a.scale, s), focal: a.focal + (b.focal - a.focal) * s,
                          screen: CGPoint(x: a.screen.x + (b.screen.x - a.screen.x) * s, y: a.screen.y + (b.screen.y - a.screen.y) * s))
    }

    /// The camera's distance from `target`, in metres.
    private var distance: Double { focal / scale }

    /// A ground point across and along the view from `target`, in metres, and its depth from the camera.
    private func view(_ p: LatLon) -> (x: Double, y: Double, depth: Double) {
        let d = Geo.distance(target, p), b = (Geo.bearing(from: target, to: p) - heading) * .pi / 180
        let y = d * cos(b)
        return (d * sin(b), y, y * sin(pitch * .pi / 180) + distance)
    }

    private func project(_ v: (x: Double, y: Double, depth: Double)) -> CGPoint {
        CGPoint(x: screen.x + focal * v.x / v.depth, y: screen.y - focal * v.y * cos(pitch * .pi / 180) / v.depth)
    }

    func place(_ p: LatLon) -> CGPoint? {
        let v = view(p)
        return v.depth >= distance * Self.near ? project(v) : nil
    }

    /// The line, cut where it comes nearer the camera than `near`: straight on the ground is
    /// straight on the screen, so each piece is cut at its end.
    func line(_ points: [LatLon]) -> Path {
        let near = distance * Self.near
        var path = Path()
        var last: (point: LatLon, depth: Double)?
        var drawing = false
        for p in points {
            let depth = view(p).depth
            defer { last = (p, depth) }
            guard let a = last else { continue }
            guard a.depth >= near || depth >= near else { drawing = false; continue }
            let cut = (near - a.depth) / (depth - a.depth)
            func at(_ t: Double) -> LatLon { LatLon(lat: a.point.lat + (p.lat - a.point.lat) * t, lon: a.point.lon + (p.lon - a.point.lon) * t) }
            let from = a.depth >= near ? a.point : at(cut)
            let to = depth >= near ? p : at(cut)
            if !drawing || a.depth < near { path.move(to: project(view(from))) }
            path.addLine(to: project(view(to)))
            drawing = depth >= near
        }
        return path
    }

    /// The outline of a circle on the ground.
    func circle(around centre: LatLon, radius: Double) -> Path {
        line(stride(from: 0.0, through: 360, by: 5).map { Geo.destination(from: centre, bearing: $0, distance: radius) })
    }
}

/// The pull from compass mode to the next turns when the next turn is inside the ring (T3;
/// Mason, 11 Dec): the turn's disc, as the ring shows it, carried to the first strip's place, so
/// the strip grows out of the picture already there rather than appearing over it. A camera goes
/// from straight above the walker, heading up at the ring's scale, to the strip's own: over the
/// junction, along the approach, tilted, at the strip's scale. The disc's flat picture, its ring
/// and the route go through it, so nothing changes as the pull starts, and near its end the
/// junction is where the strip has it, the same way up and the same size; the strip then fades in
/// over it, turning the flat picture into the strip's view from the approach.
struct RingPull: View {
    let model: ParticipantModel
    let point: DecisionPoint
    let picture: StageImagery.Picture
    let geometry: CompassGeometry
    /// The strip's place, and its points per picture pixel there.
    let target: CGRect
    let stripScale: CGFloat
    let imageKey: String
    let s: CGFloat

    var body: some View {
        let g = geometry, settings = model.settings
        let strip = JunctionImageStore.size(.strip, settings: settings)
        let focal = SnapshotCamera.standoff * strip.height * stripScale
        let start = PullCamera(target: InnerRing.walker(model), heading: model.displayHeading, pitch: 0,
                               scale: g.ringScale(settings: settings), focal: focal, screen: g.center)
        let end = PullCamera(target: point.coordinate, heading: point.approachBearing, pitch: settings.snapshot.pitch_deg,
                             scale: focal / settings.snapshot.distance_m, focal: focal, screen: CGPoint(x: target.midX, y: target.midY))
        let camera = PullCamera.between(start, end, Double(s))
        let disc = camera.circle(around: point.coordinate, radius: settings.compassPreview_m)
        // From the ring's circle to the strip's rounded rectangle.
        let ring = CGRect(x: g.center.x - g.innerRadius, y: g.center.y - g.innerRadius, width: g.innerRadius * 2, height: g.innerRadius * 2)
        let frame = CGRect(x: ring.minX + (target.minX - ring.minX) * s, y: ring.minY + (target.minY - ring.minY) * s,
                           width: ring.width + (target.width - ring.width) * s, height: ring.height + (target.height - ring.height) * s)
        let outline = RoundedRectangle(cornerRadius: g.innerRadius + (NextTurnsLayout.cornerRadius - g.innerRadius) * s).path(in: frame)
        let fade = smoothstep(0.5, 1, s)
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                // The disc's ring, as the ring draws it: its inner half is under the picture.
                let outer: CGFloat = point.isDestination ? 3 : 2.5
                ZStack {
                    disc.stroke(point.isDestination ? Palette.destination : Palette.route, lineWidth: 2 * (1.5 + outer))
                    disc.stroke(.white, lineWidth: 3)
                }
                .compositingGroup()
                .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
                ZStack(alignment: .topLeading) {
                    Color.clear
                        .overlay(alignment: .topLeading) {
                            if let h = picture.homography(camera.place) {
                                Image(uiImage: picture.image).resizable()
                                    .frame(width: picture.image.size.width, height: picture.image.size.height)
                                    .projectionEffect(h.projection)
                            }
                        }
                    if let nav = model.nav {
                        RingLines(leg: model.leg, nav: nav, walked: CompassPlan.walked(leg: model.leg, state: nav, settings: settings),
                                  projection: camera)
                    }
                }
                .clipShape(PathShape(path: disc))
                if point.isDestination, let end = camera.place(point.coordinate) {
                    DestinationMarker().position(end)
                }
            }
            // The arrow stays over the picture, shrinking, as it does under the ring (`WalkerDisc`).
            WalkerDisc(model: model, geometry: g, heading: model.displayHeading, shrink: s)
            // The strip, kept on the junction as the camera brings it there, fading in over the
            // rest; it covers all of it at the end.
            KeyedJunctionImage(key: imageKey, variant: .strip, sha: model.runner.packSHA)
                .frame(width: strip.width * stripScale, height: strip.height * stripScale)
                .scaleEffect(camera.scale / end.scale)
                .rotationEffect(.degrees(end.heading - camera.heading))
                .position(camera.place(point.coordinate) ?? end.screen)
                .opacity(fade)
        }
        .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
        .clipShape(PathShape(path: outline))
        // Placed like the morph's other pieces: its parent can be taller than the screen.
        .position(x: g.size.width / 2, y: g.size.height / 2)
        .accessibilityHidden(true)
    }

    private func smoothstep(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// A path already in its view's coordinates, as a shape to clip by.
nonisolated struct PathShape: Shape {
    let path: Path

    func path(in rect: CGRect) -> Path { path }
}
