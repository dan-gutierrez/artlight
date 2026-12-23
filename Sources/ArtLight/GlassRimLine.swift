import Foundation

/// The gradient line of a CSS `linear-gradient(<degrees>deg, ...)` on a box of
/// `width` by `height`, as unit points of that box. Unit points stretch with
/// the shape, so a fixed diagonal turns sideways on a wide pill; this keeps the
/// angle true at any size.
public enum GlassRimLine {
    /// Start and end of the gradient line, in unit coordinates of the box.
    public struct Line: Equatable, Sendable {
        public var startX: Double, startY: Double, endX: Double, endY: Double
    }

    /// The gradient line for an angle in degrees (0 is up, 90 is right), in
    /// unit points of a box of the given size.
    public static func unitLine(width: Double, height: Double, degrees: Double) -> Line {
        guard width > 0, height > 0 else { return Line(startX: 0.5, startY: 0, endX: 0.5, endY: 1) }
        let a = degrees * .pi / 180
        let dx = sin(a), dy = -cos(a)                       // CSS: 0 deg is up, 90 deg is right
        let half = (abs(width * dx) + abs(height * dy)) / 2 // CSS gradient line length, halved
        let cx = width / 2, cy = height / 2
        return Line(startX: (cx - dx * half) / width, startY: (cy - dy * half) / height,
                    endX: (cx + dx * half) / width, endY: (cy + dy * half) / height)
    }
}
