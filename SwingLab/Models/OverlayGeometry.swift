import Foundation

/// Where a point of the upright picture sits inside the video frame as it is stored.
///
/// Phones store portrait video lying on its side with a note saying how to turn it. Body tracking
/// works on the upright picture, so drawing into the stored frames means undoing that turn.
/// Pure maths, so it is tested without any video.
struct OverlayGeometry {
    /// Size of the stored frame, in pixels.
    var width: Double
    var height: Double
    /// The turn the file asks for (the six numbers of the video track's transform).
    var a = 1.0, b = 0.0, c = 0.0, d = 1.0, tx = 0.0, ty = 0.0

    /// Corners of the stored frame after the turn.
    private var turned: (minX: Double, minY: Double, width: Double, height: Double) {
        let xs = [0.0, width, 0.0, width], ys = [0.0, 0.0, height, height]
        let us = zip(xs, ys).map { a * $0 + c * $1 + tx }
        let vs = zip(xs, ys).map { b * $0 + d * $1 + ty }
        return (us.min() ?? 0, vs.min() ?? 0, (us.max() ?? 0) - (us.min() ?? 0), (vs.max() ?? 0) - (vs.min() ?? 0))
    }

    /// Size of the picture once it is upright.
    var uprightSize: (width: Double, height: Double) { (turned.width, turned.height) }

    /// A point given as fractions of the upright picture (origin top-left), in stored pixels
    /// counted from the stored frame's top-left corner.
    func stored(x: Double, y: Double) -> (x: Double, y: Double)? {
        let det = a * d - b * c
        guard abs(det) > 1e-9 else { return nil }
        let t = turned
        let u = t.minX + x * t.width - tx
        let v = t.minY + y * t.height - ty
        return ((d * u - c * v) / det, (a * v - b * u) / det)
    }
}
