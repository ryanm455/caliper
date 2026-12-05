import CoreGraphics
import Foundation

/// Pure geometry, formatting, snapping, and hit-testing utilities for angle measurements.
public enum AngleMath {
    /// Euclidean distance between two points.
    public static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(b.x - a.x, b.y - a.y)
    }

    /// Angle from `origin` to `target` in screen coordinates (top-left origin: 0 = +X, +pi/2 = +Y down).
    public static func screenAngle(from origin: CGPoint, to target: CGPoint) -> Double {
        atan2(Double(target.y - origin.y), Double(target.x - origin.x))
    }

    /// Intuitive mathematical angle from horizontal right (+X), with +90° pointing UP (-Y in screen coords).
    /// Range: (-180, 180].
    public static func mathAngleDegrees(from origin: CGPoint, to target: CGPoint) -> Double {
        let rad = atan2(Double(-(target.y - origin.y)), Double(target.x - origin.x))
        return rad * 180.0 / .pi
    }

    /// Point located at `distance` and screen-space `angle` (radians) from `origin`.
    public static func point(from origin: CGPoint, angle: Double, distance: CGFloat) -> CGPoint {
        CGPoint(
            x: origin.x + distance * CGFloat(cos(angle)),
            y: origin.y + distance * CGFloat(sin(angle))
        )
    }

    /// Normalizes an angle in radians to (-pi, pi].
    public static func normalizeSignedRadians(_ radians: Double) -> Double {
        var r = radians.truncatingRemainder(dividingBy: 2.0 * .pi)
        if r <= -.pi { r += 2.0 * .pi }
        if r > .pi { r -= 2.0 * .pi }
        return r
    }

    /// Normalizes an angle in degrees to [0, 360).
    public static func normalizeDegrees360(_ degrees: Double) -> Double {
        let m = degrees.truncatingRemainder(dividingBy: 360.0)
        return m < 0 ? m + 360.0 : m
    }

    /// Unsigned interior angle between rays (vertex -> pointA) and (vertex -> pointB) in [0, pi].
    public static func interiorAngleRadians(vertex: CGPoint, pointA: CGPoint, pointB: CGPoint) -> Double {
        let ax = Double(pointA.x - vertex.x)
        let ay = Double(pointA.y - vertex.y)
        let bx = Double(pointB.x - vertex.x)
        let by = Double(pointB.y - vertex.y)
        let lenA = hypot(ax, ay)
        let lenB = hypot(bx, by)
        guard lenA > 1e-9, lenB > 1e-9 else { return 0 }
        let dot = (ax * bx + ay * by) / (lenA * lenB)
        let clamped = min(1.0, max(-1.0, dot))
        return acos(clamped)
    }

    /// Shortest signed angular sweep from `angleA` to `angleB` in (-pi, pi].
    public static func shortestSweepRadians(from angleA: Double, to angleB: Double) -> Double {
        normalizeSignedRadians(angleB - angleA)
    }

    /// Directed sweep from `angleA` to `angleB` for either interior (`showReflex == false`)
    /// or reflex (`showReflex == true`) arc drawing.
    public static func displayedSweepRadians(from angleA: Double, to angleB: Double, showReflex: Bool) -> Double {
        let shortest = shortestSweepRadians(from: angleA, to: angleB)
        if !showReflex {
            return shortest
        }
        if shortest >= 0 {
            return shortest - 2.0 * .pi
        } else {
            return shortest + 2.0 * .pi
        }
    }

    /// Bisector screen-space angle of the displayed arc.
    public static func bisectorAngleRadians(measurement: AngleMeasurement) -> Double {
        let start = measurement.rayAAngleRadians
        let sweep = measurement.displayedSweepRadians
        return start + sweep * 0.5
    }

    /// Determines which side of the baseline the 180° semicircle dial should face so it naturally
    /// encompasses Ray B. Returns `+1` if the semicircle sweeps positively (clockwise in screen space)
    /// from `baseline` to `baseline + pi`, or `-1` if it sweeps negatively (counter-clockwise in screen space,
    /// i.e. upward when baseline is horizontal).
    public static func semicircleDirection(measurement: AngleMeasurement) -> Double {
        let baseline = measurement.effectiveBaselineRadians
        let sweepB = shortestSweepRadians(from: baseline, to: measurement.rayBAngleRadians)
        if abs(sweepB) < 1e-5 {
            // Default to upward (-Y in screen space) when collinear with baseline
            return -1.0
        }
        return sweepB >= 0 ? 1.0 : -1.0
    }

    /// Snaps a dragged ray endpoint around `vertex` to the nearest angular increment in degrees,
    /// preserving the endpoint's distance from `vertex`.
    public static func snapPoint(
        _ target: CGPoint,
        around vertex: CGPoint,
        incrementDegrees: Double,
        referenceRadians: Double = 0
    ) -> CGPoint {
        guard incrementDegrees > 0 else { return target }
        let dist = distance(vertex, target)
        guard dist > 1e-6 else { return target }
        let rawAngle = screenAngle(from: vertex, to: target)
        let relative = rawAngle - referenceRadians
        let incRad = incrementDegrees * .pi / 180.0
        let snappedRelative = (relative / incRad).rounded() * incRad
        return point(from: vertex, angle: referenceRadians + snappedRelative, distance: dist)
    }

    /// Distance from a point `p` to a line segment `a`–`b`.
    public static func distanceToSegment(point p: CGPoint, a: CGPoint, b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        guard lenSq > 1e-9 else { return distance(p, a) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        let proj = CGPoint(x: a.x + t * dx, y: a.y + t * dy)
        return distance(p, proj)
    }

    /// Formats an angle in degrees according to the chosen `AngleUnit` and precision.
    public static func format(
        degrees: Double,
        unit: AngleUnit,
        decimalPlaces: Int = 1
    ) -> String {
        switch unit {
        case .degrees:
            return formatDegrees(degrees, decimalPlaces: decimalPlaces)
        case .radians:
            return formatRadians(degrees)
        case .dms:
            return formatDMS(degrees)
        case .slope:
            return formatSlope(degrees)
        }
    }

    public static func formatDegrees(_ degrees: Double, decimalPlaces: Int = 1) -> String {
        let clampedDecimals = max(0, min(3, decimalPlaces))
        let rounded = abs(degrees) < 1e-9 ? 0.0 : degrees
        return String(format: "%.\(clampedDecimals)f°", rounded)
    }

    public static func formatRadians(_ degrees: Double) -> String {
        let rad = degrees * .pi / 180.0
        return String(format: "%.3f rad", rad)
    }

    /// Formats degrees as Degrees° Minutes' Seconds" with clean carry handling.
    public static func formatDMS(_ degrees: Double) -> String {
        let sign = degrees < 0 ? "-" : ""
        let totalSeconds = Int((abs(degrees) * 3600.0).rounded())
        let d = totalSeconds / 3600
        let rem = totalSeconds % 3600
        let m = rem / 60
        let s = rem % 60
        return String(format: "%@%d° %02d' %02d\"", sign, d, m, s)
    }

    /// Formats an acute/obtuse angle as slope grade percentage and roof pitch ratio (rise:12).
    public static func formatSlope(_ degrees: Double) -> String {
        let folded = degrees.truncatingRemainder(dividingBy: 180.0)
        let acute = folded > 90 ? 180.0 - folded : folded
        if abs(acute - 90.0) < 0.05 {
            return "∞ (Vertical)"
        }
        let rad = acute * .pi / 180.0
        let slope = tan(rad)
        let percent = slope * 100.0
        let pitch12 = slope * 12.0
        if percent >= 1000 {
            return String(format: "%.0f%%", percent)
        }
        return String(format: "%.1f%% (%.1f:12)", percent, pitch12)
    }

    /// Computes the view-space position of the rotation grip handle on the protractor's 0° baseline.
    public static func rotationHandleInView(
        measurement: AngleMeasurement,
        transform: ViewportTransform,
        dialRadius: CGFloat
    ) -> CGPoint {
        let v = transform.imageToView(measurement.vertex)
        let baseline = measurement.effectiveBaselineRadians
        return point(from: v, angle: baseline, distance: dialRadius + 20)
    }

    /// Performs hit-testing in view coordinates against a measurement.
    public static func hitTest(
        viewPoint: CGPoint,
        measurement: AngleMeasurement,
        isSelected: Bool,
        transform: ViewportTransform,
        dialRadius: CGFloat,
        dialStyle: ProtractorDialStyle,
        handleRadius: CGFloat = 15
    ) -> MeasurementHandle? {
        guard measurement.isVisible else { return nil }

        let v = transform.imageToView(measurement.vertex)
        let a = transform.imageToView(measurement.pointA)
        let b = transform.imageToView(measurement.pointB)

        // Highest priority: interactive handles
        if distance(viewPoint, a) <= handleRadius {
            return .pointA
        }
        if distance(viewPoint, b) <= handleRadius {
            return .pointB
        }
        if distance(viewPoint, v) <= handleRadius {
            return .vertex
        }

        // Custom baseline rotation handle on selected measurement
        if isSelected && measurement.baselineMode == .custom && dialStyle != .minimalArc {
            let rotHandle = rotationHandleInView(
                measurement: measurement,
                transform: transform,
                dialRadius: dialRadius
            )
            if distance(viewPoint, rotHandle) <= handleRadius {
                return .rotationHandle
            }
        }

        // Protractor rim drag (translates whole measurement) when selected
        if isSelected && dialStyle != .minimalArc {
            let distToVertex = distance(viewPoint, v)
            let rimInner = max(24, dialRadius - 32)
            let rimOuter = dialRadius + 10
            if distToVertex >= rimInner && distToVertex <= rimOuter {
                if dialStyle == .fullCircle360 || measurement.showReflex {
                    return .body
                } else {
                    // Check if point lies on the semicircle side
                    let dir = semicircleDirection(measurement: measurement)
                    let rel = shortestSweepRadians(
                        from: measurement.effectiveBaselineRadians,
                        to: screenAngle(from: v, to: viewPoint)
                    )
                    if (dir > 0 && rel >= -0.08) || (dir < 0 && rel <= 0.08) {
                        return .body
                    }
                }
            }
        }

        // Clicking directly on either ray segment selects/drags the measurement body
        let rayHitTolerance: CGFloat = 10
        if distanceToSegment(point: viewPoint, a: v, b: a) <= rayHitTolerance ||
           distanceToSegment(point: viewPoint, a: v, b: b) <= rayHitTolerance {
            return .body
        }

        return nil
    }
}
