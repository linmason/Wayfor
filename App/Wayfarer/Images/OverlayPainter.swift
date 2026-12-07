import GeoKit
import SitePack
import UIKit

/// Draws the route onto a junction's snapshot (spec §6.3 step 3): approach and exit in blue, running to
/// the picture's edge, with a white direction arrow on the exit, alternative arms dashed light
/// blue — or navy with their extra minutes on the lock-screen variant. The destination's pictures
/// have the way in and the destination's marker, a red disc with a flag, where the way ends.
enum OverlayPainter {
    static let blue = UIColor(red: 0.17, green: 0.44, blue: 0.90, alpha: 1)
    static let lightBlue = UIColor(red: 0.56, green: 0.77, blue: 1.0, alpha: 1)
    static let navy = UIColor(red: 0.11, green: 0.17, blue: 0.42, alpha: 1)

    /// `like`: the part of the picture to size the lines by and whose stretch of the exit carries
    /// the chevron (in `base`'s points), so the sheet picture matches the strip it carries on; the
    /// whole picture if nil.
    static func paint(_ base: GroundSnapshot, spec: JunctionImageSpec, variant: ImageVariant, scale: CGFloat = 1,
                      like part: CGRect? = nil) -> UIImage {
        let size = CGSize(width: base.image.size.width * scale, height: base.image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let unit = part.map { min($0.width, $0.height) * scale / 100 } ?? min(size.width, size.height) / 100
        func point(_ p: LatLon) -> CGPoint {
            let q = base.project(p)
            return CGPoint(x: q.x * scale, y: q.y * scale)
        }
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            base.image.draw(in: CGRect(origin: .zero, size: size))
            let cg = ctx.cgContext
            cg.setLineCap(.round)
            cg.setLineJoin(.round)

            // Each line runs from the junction until it leaves the picture, so it meets the edge
            // (and, on a bubble, the round crop) instead of stopping short.
            let frame = CGRect(origin: .zero, size: size).insetBy(dx: -unit, dy: -unit)
            @MainActor func onPicture(_ line: [LatLon], fromJunctionAtEnd: Bool = false) -> [CGPoint] {
                let dense = densify(line)
                let points = (fromJunctionAtEnd ? dense.reversed() : dense).map(point)
                let kept = clip(points, to: frame)
                return fromJunctionAtEnd ? kept.reversed() : kept
            }
            for arm in spec.arms {
                let color = variant == .lock ? navy : lightBlue
                let line = onPicture(arm.points)
                stroke(cg, line, color: color, width: unit * 2.2, dash: [unit * 3, unit * 2.5])
                if variant == .lock, let at = along(line, fraction: 0.6) {
                    label("+\(arm.extraMinutes) min", at: at.point, unit: unit, color: navy, within: CGRect(origin: .zero, size: size))
                }
            }
            // Both casings before either blue, so neither half's casing notches the other where they meet.
            let approach = onPicture(spec.approach, fromJunctionAtEnd: true)
            let exit = onPicture(spec.exit)
            for line in [approach, exit] { stroke(cg, line, color: blue, width: unit * 3.4, dash: nil, part: .casing) }
            for line in [approach, exit] { stroke(cg, line, color: blue, width: unit * 3.4, dash: nil, part: .line) }
            let shown = part.map { r in
                exit.isEmpty ? [] : clip(densify(spec.exit).map(point), to: CGRect(x: r.minX * scale, y: r.minY * scale,
                                                                                    width: r.width * scale, height: r.height * scale))
            } ?? exit
            if let at = along(shown, fraction: 0.5) { chevron(cg, at: at.point, angle: at.angle, unit: unit) }
            if spec.isDestination {
                // The destination can lie a few metres off the route's end (within `arrival_m`): dotted to it.
                let centre = point(spec.center)
                if let end = approach.last { dots(cg, from: end, to: centre, unit: unit) }
                destination(cg, at: centre, unit: unit)
            }
        }
    }

    static let red = UIColor(red: 0.89, green: 0.24, blue: 0.21, alpha: 1)

    /// Blue dots on white, from `a` towards `b`, stopping short of the marker there.
    private static func dots(_ cg: CGContext, from a: CGPoint, to b: CGPoint, unit: CGFloat) {
        let d = hypot(b.x - a.x, b.y - a.y), step = unit * 4.2
        guard d.isFinite, d > step else { return }
        for t in stride(from: step, to: d - unit * 3.6, by: step) {
            let p = CGPoint(x: a.x + (b.x - a.x) * t / d, y: a.y + (b.y - a.y) * t / d)
            cg.setFillColor(UIColor.white.withAlphaComponent(0.9).cgColor)
            cg.fillEllipse(in: CGRect(x: p.x - unit * 1.6, y: p.y - unit * 1.6, width: unit * 3.2, height: unit * 3.2))
            cg.setFillColor(blue.cgColor)
            cg.fillEllipse(in: CGRect(x: p.x - unit * 1.05, y: p.y - unit * 1.05, width: unit * 2.1, height: unit * 2.1))
        }
    }

    /// The destination's marker, as the overview draws it: a red disc on a white ring, with a
    /// flag as well as the colour (V0.2).
    private static func destination(_ cg: CGContext, at p: CGPoint, unit: CGFloat) {
        guard p.x.isFinite, p.y.isFinite else { return }
        let r = unit * 3.6
        cg.setShadow(offset: CGSize(width: 0, height: unit * 0.4), blur: unit, color: UIColor.black.withAlphaComponent(0.3).cgColor)
        cg.setFillColor(UIColor.white.cgColor)
        cg.fillEllipse(in: CGRect(x: p.x - r - unit * 0.8, y: p.y - r - unit * 0.8, width: 2 * (r + unit * 0.8), height: 2 * (r + unit * 0.8)))
        cg.setShadow(offset: .zero, blur: 0, color: nil)
        cg.setFillColor(red.cgColor)
        cg.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        let config = UIImage.SymbolConfiguration(pointSize: r * 1.05, weight: .bold)
        if let flag = UIImage(systemName: "flag.checkered", withConfiguration: config)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
            flag.draw(in: CGRect(x: p.x - flag.size.width / 2, y: p.y - flag.size.height / 2, width: flag.size.width, height: flag.size.height))
        }
    }

    private enum Part { case casing, line, both }

    private static func stroke(_ cg: CGContext, _ points: [CGPoint], color: UIColor, width: CGFloat, dash: [CGFloat]?, part: Part = .both) {
        guard points.count >= 2 else { return }
        // A white casing keeps the line readable on busy imagery.
        cg.setLineDash(phase: 0, lengths: [])
        if part != .line {
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.85).cgColor)
            cg.setLineWidth(width * 1.6)
            cg.addLines(between: points)
            cg.strokePath()
        }
        guard part != .casing else { return }
        cg.setStrokeColor(color.cgColor)
        cg.setLineWidth(width)
        cg.setLineDash(phase: 0, lengths: dash ?? [])
        cg.addLines(between: points)
        cg.strokePath()
        cg.setLineDash(phase: 0, lengths: [])
    }

    /// The line's points every few metres, so cutting it at the picture's edge lands on the edge
    /// even where perspective bends a long straight segment.
    private static func densify(_ line: [LatLon], step: Double = 3) -> [LatLon] {
        let polyline = Polyline(line)
        guard line.count >= 2, polyline.length > step else { return line }
        return stride(from: 0, to: polyline.length, by: step).map { polyline.point(at: $0) } + [line[line.count - 1]]
    }

    /// The line from its first point until it first leaves `rect`, ending exactly on the edge.
    private static func clip(_ points: [CGPoint], to rect: CGRect) -> [CGPoint] {
        func inside(_ p: CGPoint) -> Bool { p.x.isFinite && p.y.isFinite && rect.contains(p) }
        guard let first = points.first, inside(first) else { return [] }
        var kept = [first]
        for p in points.dropFirst() {
            guard inside(p) else {
                let a = kept[kept.count - 1]
                guard p.x.isFinite && p.y.isFinite else { break }
                // How far along a→p the segment reaches the nearest side it crosses.
                var t: CGFloat = 1
                if p.x < rect.minX { t = min(t, (rect.minX - a.x) / (p.x - a.x)) }
                if p.x > rect.maxX { t = min(t, (rect.maxX - a.x) / (p.x - a.x)) }
                if p.y < rect.minY { t = min(t, (rect.minY - a.y) / (p.y - a.y)) }
                if p.y > rect.maxY { t = min(t, (rect.maxY - a.y) / (p.y - a.y)) }
                kept.append(CGPoint(x: a.x + (p.x - a.x) * t, y: a.y + (p.y - a.y) * t))
                break
            }
            kept.append(p)
        }
        return kept
    }

    /// The point a share of the way along a drawn line, and the line's direction there.
    private static func along(_ points: [CGPoint], fraction: CGFloat) -> (point: CGPoint, angle: CGFloat)? {
        guard points.count >= 2 else { return nil }
        let pairs = zip(points, points.dropFirst()).map { ($0, $1, hypot($1.x - $0.x, $1.y - $0.y)) }
        var remaining = pairs.reduce(0) { $0 + $1.2 } * fraction
        for (a, b, length) in pairs where length > 0 {
            if remaining <= length {
                let f = remaining / length
                return (CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f), atan2(b.y - a.y, b.x - a.x))
            }
            remaining -= length
        }
        let (a, b, _) = pairs[pairs.count - 1]
        return (b, atan2(b.y - a.y, b.x - a.x))
    }

    /// A white chevron on the route line pointing the way on, as on canvas screen 1.
    private static func chevron(_ cg: CGContext, at p: CGPoint, angle: CGFloat, unit: CGFloat) {
        // About as wide as the route line, so it stays readable in the smallest bubble.
        let size = unit * 2.1, spread = CGFloat.pi / 4
        let tip = CGPoint(x: p.x + size * 0.5 * cos(angle), y: p.y + size * 0.5 * sin(angle))
        cg.setStrokeColor(UIColor.white.cgColor)
        cg.setLineWidth(unit * 1.0)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        cg.move(to: CGPoint(x: tip.x - size * cos(angle - spread), y: tip.y - size * sin(angle - spread)))
        cg.addLine(to: tip)
        cg.addLine(to: CGPoint(x: tip.x - size * cos(angle + spread), y: tip.y - size * sin(angle + spread)))
        cg.strokePath()
    }

    private static func label(_ text: String, at p: CGPoint, unit: CGFloat, color: UIColor, within bounds: CGRect) {
        let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: unit * 6, weight: .bold), .foregroundColor: color]
        let size = (text as NSString).size(withAttributes: attributes)
        var rect = CGRect(x: p.x - size.width / 2 - unit * 2, y: p.y - size.height - unit * 3, width: size.width + unit * 4, height: size.height + unit * 2)
        // Kept inside the picture now that arms run to its edge.
        rect.origin.x = min(max(rect.minX, bounds.minX + unit), bounds.maxX - unit - rect.width)
        rect.origin.y = min(max(rect.minY, bounds.minY + unit), bounds.maxY - unit - rect.height)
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

    /// Scales and crops an image to fill `size`, its middle at `centre` (shares of `size`).
    static func fill(_ image: UIImage, size: CGSize, centre: CGPoint = CGPoint(x: 0.5, y: 0.5)) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        // Far enough out on every side of the centre.
        let half = CGSize(width: max(centre.x, 1 - centre.x) * size.width, height: max(centre.y, 1 - centre.y) * size.height)
        let scale = max(2 * half.width / image.size.width, 2 * half.height / image.size.height)
        let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(x: centre.x * size.width - drawn.width / 2, y: centre.y * size.height - drawn.height / 2,
                                  width: drawn.width, height: drawn.height))
        }
    }
}
