import ParticipantPlan
import SwiftUI
import UIKit

/// How the overview map looks at one spot: how far, on screen, a metre east and a metre north go.
/// The bubble there is bent to match, so its streets carry on from the map's.
nonisolated struct LocalView: Equatable, Sendable {
    var east: CGVector
    var north: CGVector

    /// Measured from three projected points 5 m apart.
    init?(at p: CGPoint, east e: CGPoint, north n: CGPoint, metres: CGFloat = 5) {
        let east = CGVector(dx: (e.x - p.x) / metres, dy: (e.y - p.y) / metres)
        let north = CGVector(dx: (n.x - p.x) / metres, dy: (n.y - p.y) / metres)
        guard [east.dx, east.dy, north.dx, north.dy].allSatisfy(\.isFinite) else { return nil }
        self.east = east
        self.north = north
    }
}

/// What a bubble needs to draw itself as a window onto the map: its picture and the map's view there.
nonisolated struct BubbleLook: Equatable, Sendable {
    var image: BubbleImage
    var local: LocalView?
}

/// A bubble's junction picture, bent to the overview map's view at the bubble (Mason, 1 Dec): the
/// picture was rendered looking the overview's way at its tilt (`OverviewStage`), and this takes
/// out what's left, which is the perspective at the bubble's own place on screen. Streets then
/// point and foreshorten as the map's around the bubble do.
struct BubblePicture: View {
    @Environment(StudyModel.self) private var study
    let look: BubbleLook
    let sha: String
    /// 0 bends the picture fully to the map; 1 leaves it as rendered (the morph to a strip).
    var straighten: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            if let found = resolved {
                Image(uiImage: found.picture).resizable().scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .transformEffect(transform(found.camera, size: geo.size))
            } else {
                Rectangle().fill(Palette.alternative)
            }
        }
    }

    /// The stage picture, or the junction's own bubble for a pack rendered before stage bubbles.
    private var resolved: (picture: UIImage, camera: BubbleImage.Camera)? {
        for camera in [look.image.stage, look.image.fallback] {
            if let picture = study.images.image(key: camera.key, variant: .bubble, sha: sha) { return (picture, camera) }
        }
        return nil
    }

    private func transform(_ camera: BubbleImage.Camera, size: CGSize) -> CGAffineTransform {
        guard let local = look.local, let m = BubbleWarp.matrix(camera: camera, local: local) else { return .identity }
        let s = straighten
        let bent = CGAffineTransform(a: m.a + (1 - m.a) * s, b: m.b * (1 - s), c: m.c * (1 - s), d: m.d + (1 - m.d) * s, tx: 0, ty: 0)
        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        return CGAffineTransform(translationX: -centre.x, y: -centre.y)
            .concatenating(bent)
            .concatenating(CGAffineTransform(translationX: centre.x, y: centre.y))
    }
}

/// The 2 × 2 bend from a rendered bubble picture to the map's local view, about the junction.
nonisolated enum BubbleWarp {
    /// Picture points per metre east and north at the centre of a picture taken looking `bearing`
    /// at `pitch` (up to scale): east and north turn with the bearing, and the way the camera faces
    /// is foreshortened by cos(pitch). Screen y points down.
    static func picture(bearing: Double, pitch: Double) -> (east: CGVector, north: CGVector) {
        let b = bearing * .pi / 180, p = pitch * .pi / 180
        return (CGVector(dx: cos(b), dy: -cos(p) * sin(b)), CGVector(dx: -sin(b), dy: -cos(p) * cos(b)))
    }

    /// Maps the picture onto the map's local view, keeping its area, then zooms just enough that
    /// the picture's disc still fills the bubble. Nil if either view is degenerate.
    static func matrix(camera: BubbleImage.Camera, local: LocalView) -> CGAffineTransform? {
        let pic = picture(bearing: camera.bearing, pitch: camera.pitch)
        // Picture → ground: the inverse of [east north].
        let det = pic.east.dx * pic.north.dy - pic.north.dx * pic.east.dy
        guard abs(det) > 1e-6 else { return nil }
        let inv = (a: pic.north.dy / det, b: -pic.east.dy / det, c: -pic.north.dx / det, d: pic.east.dx / det)
        // Ground → screen: [local.east local.north]. Their product, as x' = a x + c y, y' = b x + d y.
        let a = local.east.dx * inv.a + local.north.dx * inv.b
        let c = local.east.dx * inv.c + local.north.dx * inv.d
        let b = local.east.dy * inv.a + local.north.dy * inv.b
        let d = local.east.dy * inv.c + local.north.dy * inv.d
        let area = a * d - b * c
        guard area > 1e-9, [a, b, c, d].allSatisfy(\.isFinite) else { return nil }
        let unit = 1 / sqrt(area)
        let (ua, ub, uc, ud) = (a * unit, b * unit, c * unit, d * unit)
        // Smallest stretch of the bend; zooming by its inverse keeps the bubble covered.
        let sum = ua * ua + ub * ub + uc * uc + ud * ud
        let smallest = sqrt(max((sum - sqrt(max(sum * sum - 4, 0))) / 2, 1e-6))
        let cover = max(1, 1 / smallest)
        return CGAffineTransform(a: ua * cover, b: ub * cover, c: uc * cover, d: ud * cover, tx: 0, ty: 0)
    }
}
