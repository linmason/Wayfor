import GeoKit
import MapKit
import SitePack
import UIKit

/// A junction's base picture and how to place coordinates on it.
struct RenderedBase {
    var image: UIImage
    /// Coordinate → point in `image`'s coordinate space (points, not pixels).
    var project: (LatLon) -> CGPoint
    /// False when no imagery could be had and a plain backdrop stands in.
    var imagery: Bool
    var note: String?
}

/// Makes a junction's base picture (spec §6.3 steps 1–2). Behind a protocol so whatever spike #5
/// settles on (snapshotter or off-screen map view) only swaps the implementation (build plan).
@MainActor
protocol JunctionRenderer {
    func base(for spec: JunctionImageSpec, size: CGSize) async throws -> RenderedBase
}

extension LatLon {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

/// Flyover: satellite imagery with realistic elevation, camera on the approach bearing.
struct MapKitSnapshotRenderer: JunctionRenderer {
    func base(for spec: JunctionImageSpec, size: CGSize) async throws -> RenderedBase {
        let options = MKMapSnapshotter.Options()
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        options.camera = MKMapCamera(lookingAtCenter: spec.center.coordinate, fromDistance: spec.distance_m,
                                     pitch: spec.pitch_deg, heading: spec.heading)
        options.size = size
        options.traitCollection = UITraitCollection(displayScale: 1)
        let snapshot = try await MKMapSnapshotter(options: options).start()
        return RenderedBase(image: snapshot.image, project: { snapshot.point(for: $0.coordinate) }, imagery: true)
    }
}

/// Stands in when there is no imagery (no network, or MapKit refuses): a plain backdrop seen from
/// above, heading-up, so the overlay can still be checked. The preview marks these images, and
/// they are never good enough to tick.
struct PlainBackdropRenderer: JunctionRenderer {
    var reason: String

    func base(for spec: JunctionImageSpec, size: CGSize) async throws -> RenderedBase {
        // Show the overlay arms with some margin: 1.6 arms across the shorter side.
        let metresAcross = 3.2 * max(Polyline(spec.approach).length, 40)
        let k = min(size.width, size.height) / metresAcross
        let centre = CGPoint(x: size.width / 2, y: size.height * 0.6)
        let project: (LatLon) -> CGPoint = { p in
            let d = Geo.distance(spec.center, p), b = Geo.bearing(from: spec.center, to: p) - spec.heading
            let r = b * .pi / 180
            return CGPoint(x: centre.x + sin(r) * d * k, y: centre.y - cos(r) * d * k)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor(red: 0.86, green: 0.87, blue: 0.85, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let text = "No imagery" as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: max(size.height / 18, 11), weight: .semibold),
                .foregroundColor: UIColor.darkGray,
            ]
            // Centred near the top, so the round bubble crop keeps it.
            let width = text.size(withAttributes: attributes).width
            text.draw(at: CGPoint(x: (size.width - width) / 2, y: size.height / 8), withAttributes: attributes)
        }
        return RenderedBase(image: image, project: project, imagery: false, note: reason)
    }
}

/// Draws the route onto a base picture (spec §6.3 step 3): approach and exit in blue with an
/// arrowhead on the exit, alternative arms dashed light blue — or navy with their extra minutes
/// on the lock-screen variant.
enum OverlayPainter {
    static let blue = UIColor(red: 0.17, green: 0.44, blue: 0.90, alpha: 1)
    static let lightBlue = UIColor(red: 0.56, green: 0.77, blue: 1.0, alpha: 1)
    static let navy = UIColor(red: 0.11, green: 0.17, blue: 0.42, alpha: 1)

    static func paint(_ base: RenderedBase, spec: JunctionImageSpec, variant: ImageVariant, scale: CGFloat = 1) -> UIImage {
        let size = CGSize(width: base.image.size.width * scale, height: base.image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let unit = min(size.width, size.height) / 100
        func point(_ p: LatLon) -> CGPoint {
            let q = base.project(p)
            return CGPoint(x: q.x * scale, y: q.y * scale)
        }
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            base.image.draw(in: CGRect(origin: .zero, size: size))
            let cg = ctx.cgContext
            cg.setLineCap(.round)
            cg.setLineJoin(.round)

            for arm in spec.arms {
                let color = variant == .lock ? navy : lightBlue
                stroke(cg, arm.points.map(point), color: color, width: unit * 2.2, dash: [unit * 3, unit * 2.5])
                if variant == .lock, let end = arm.points.last {
                    label("+\(arm.extraMinutes) min", at: point(end), unit: unit, color: navy)
                }
            }
            stroke(cg, spec.approach.map(point), color: blue, width: unit * 2.6, dash: nil)
            let exit = spec.exit.map(point)
            stroke(cg, exit, color: blue, width: unit * 2.6, dash: nil)
            if exit.count >= 2 { arrowhead(cg, from: exit[exit.count - 2], to: exit[exit.count - 1], color: blue, unit: unit) }
        }
    }

    private static func stroke(_ cg: CGContext, _ points: [CGPoint], color: UIColor, width: CGFloat, dash: [CGFloat]?) {
        guard points.count >= 2 else { return }
        // A white casing keeps the line readable on busy imagery.
        cg.setLineDash(phase: 0, lengths: [])
        cg.setStrokeColor(UIColor.white.withAlphaComponent(0.85).cgColor)
        cg.setLineWidth(width * 1.6)
        cg.addLines(between: points)
        cg.strokePath()
        cg.setStrokeColor(color.cgColor)
        cg.setLineWidth(width)
        cg.setLineDash(phase: 0, lengths: dash ?? [])
        cg.addLines(between: points)
        cg.strokePath()
        cg.setLineDash(phase: 0, lengths: [])
    }

    private static func arrowhead(_ cg: CGContext, from a: CGPoint, to b: CGPoint, color: UIColor, unit: CGFloat) {
        let angle = atan2(b.y - a.y, b.x - a.x), length = unit * 7, spread = CGFloat.pi / 7
        let left = CGPoint(x: b.x - length * cos(angle - spread), y: b.y - length * sin(angle - spread))
        let right = CGPoint(x: b.x - length * cos(angle + spread), y: b.y - length * sin(angle + spread))
        cg.setFillColor(color.cgColor)
        cg.setStrokeColor(UIColor.white.cgColor)
        cg.setLineWidth(unit * 0.8)
        cg.move(to: b)
        cg.addLine(to: left)
        cg.addLine(to: right)
        cg.closePath()
        cg.drawPath(using: .fillStroke)
    }

    private static func label(_ text: String, at p: CGPoint, unit: CGFloat, color: UIColor) {
        let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: unit * 6, weight: .bold), .foregroundColor: color]
        let size = (text as NSString).size(withAttributes: attributes)
        let rect = CGRect(x: p.x - size.width / 2 - unit * 2, y: p.y - size.height - unit * 3, width: size.width + unit * 4, height: size.height + unit * 2)
        UIColor.white.withAlphaComponent(0.92).setFill()
        UIBezierPath(roundedRect: rect, cornerRadius: unit * 2).fill()
        (text as NSString).draw(at: CGPoint(x: rect.minX + unit * 2, y: rect.minY + unit), withAttributes: attributes)
    }

    /// Crops a square image to a circle with a transparent outside.
    static func circle(_ image: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: image.size)).addClip()
            image.draw(at: .zero)
        }
    }

    /// Scales and crops an image to fill `size`.
    static func fill(_ image: UIImage, size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let scale = max(size.width / image.size.width, size.height / image.size.height)
        let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2, width: drawn.width, height: drawn.height))
        }
    }
}
