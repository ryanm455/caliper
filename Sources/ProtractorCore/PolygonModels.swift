import CoreGraphics
import Foundation

/// Interactive handle or region on a polygon / polyline measurement.
public enum PolygonHandle: Equatable, Hashable, Sendable {
    case vertex(Int)
    case body
}

/// A multi-point polyline or closed polygon measurement for perimeter and area calculations.
public struct PolygonMeasurement: Identifiable, Equatable, Codable, Sendable {
    public var id: UUID
    public var name: String
    public var points: [CGPoint]
    public var isClosed: Bool
    public var color: MeasurementColor
    public var isVisible: Bool
    public var isLocked: Bool
    public var showEdgeLengths: Bool

    public init(
        id: UUID = UUID(),
        name: String = "Area 1",
        points: [CGPoint],
        isClosed: Bool = true,
        color: MeasurementColor = .emerald,
        isVisible: Bool = true,
        isLocked: Bool = false,
        showEdgeLengths: Bool = true
    ) {
        self.id = id
        self.name = name
        self.points = points
        self.isClosed = isClosed
        self.color = color
        self.isVisible = isVisible
        self.isLocked = isLocked
        self.showEdgeLengths = showEdgeLengths
    }

    /// Individual segment lengths in image pixels.
    public var edgeLengths: [Double] {
        guard points.count >= 2 else { return [] }
        var lengths: [Double] = []
        for i in 0..<(points.count - 1) {
            lengths.append(Double(AngleMath.distance(points[i], points[i + 1])))
        }
        if isClosed && points.count >= 3 {
            lengths.append(Double(AngleMath.distance(points[points.count - 1], points[0])))
        }
        return lengths
    }

    /// Total perimeter (or polyline path length if open) in image pixels.
    public var pixelPerimeter: Double {
        edgeLengths.reduce(0, +)
    }

    /// Exact area in square image pixels via the Shoelace formula (0 when open or < 3 points).
    public var pixelArea: Double {
        guard isClosed, points.count >= 3 else { return 0 }
        var sum: Double = 0
        for i in 0..<points.count {
            let p0 = points[i]
            let p1 = points[(i + 1) % points.count]
            sum += Double(p0.x) * Double(p1.y) - Double(p1.x) * Double(p0.y)
        }
        return abs(sum) * 0.5
    }

    /// Geometric centroid (area-weighted for closed non-degenerate polygons, else vertex average).
    public var centroid: CGPoint {
        guard !points.isEmpty else { return .zero }
        if isClosed && points.count >= 3 {
            var signedArea2: Double = 0
            var cx: Double = 0
            var cy: Double = 0
            for i in 0..<points.count {
                let p0 = points[i]
                let p1 = points[(i + 1) % points.count]
                let cross = Double(p0.x) * Double(p1.y) - Double(p1.x) * Double(p0.y)
                signedArea2 += cross
                cx += (Double(p0.x) + Double(p1.x)) * cross
                cy += (Double(p0.y) + Double(p1.y)) * cross
            }
            if abs(signedArea2) > 1e-6 {
                return CGPoint(x: cx / (3.0 * signedArea2), y: cy / (3.0 * signedArea2))
            }
        }
        let avgX = points.map { Double($0.x) }.reduce(0, +) / Double(points.count)
        let avgY = points.map { Double($0.y) }.reduce(0, +) / Double(points.count)
        return CGPoint(x: avgX, y: avgY)
    }

    /// Translates all vertices in image pixel space.
    public mutating func translate(by delta: CGSize) {
        points = points.map { CGPoint(x: $0.x + delta.width, y: $0.y + delta.height) }
    }
}

/// Area conversion, formatting, point-in-polygon, and hit-testing utilities.
public enum PolygonMath {

    public static func areaUnitSymbol(for unit: LengthUnit) -> String {
        "\(unit.symbol)²"
    }

    /// Converts square pixels into square `unit` using `calibration`.
    public static func convertArea(
        pixelArea: Double,
        to unit: LengthUnit,
        calibration: ScaleCalibration
    ) -> Double {
        if unit == .pixels {
            return pixelArea
        }
        guard let mpu = unit.metersPerUnit, mpu > 0 else { return pixelArea }
        let linearScale = calibration.effectiveMetersPerPixel / mpu
        return pixelArea * linearScale * linearScale
    }

    public static func formatArea(
        pixelArea: Double,
        unit: LengthUnit,
        calibration: ScaleCalibration,
        decimalPlaces: Int = 1
    ) -> String {
        let val = convertArea(pixelArea: pixelArea, to: unit, calibration: calibration)
        let decimals = unit == .pixels ? 0 : max(0, min(3, decimalPlaces))
        let clean = abs(val) < 1e-9 ? 0.0 : val
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = abs(clean) >= 1000
        formatter.minimumFractionDigits = decimals
        formatter.maximumFractionDigits = decimals
        let numStr = formatter.string(from: NSNumber(value: clean)) ?? String(format: "%.\(decimals)f", clean)
        return "\(numStr) \(areaUnitSymbol(for: unit))"
    }

    /// Ray-casting point-in-polygon test.
    public static func pointInPolygon(_ pt: CGPoint, vertices: [CGPoint]) -> Bool {
        guard vertices.count >= 3 else { return false }
        var inside = false
        var j = vertices.count - 1
        for i in 0..<vertices.count {
            let vi = vertices[i]
            let vj = vertices[j]
            let intersects = ((vi.y > pt.y) != (vj.y > pt.y)) &&
                (pt.x < (vj.x - vi.x) * (pt.y - vi.y) / ((vj.y - vi.y) + 1e-12) + vi.x)
            if intersects { inside.toggle() }
            j = i
        }
        return inside
    }

    /// Hit-testing in view coordinates against a polygon/polyline.
    public static func hitTest(
        viewPoint: CGPoint,
        polygon: PolygonMeasurement,
        transform: ViewportTransform,
        handleRadius: CGFloat = 14
    ) -> PolygonHandle? {
        guard polygon.isVisible, !polygon.points.isEmpty else { return nil }
        let viewPts = polygon.points.map { transform.imageToView($0) }

        // 1. Vertex handles take priority
        for (idx, vp) in viewPts.enumerated() {
            if AngleMath.distance(viewPoint, vp) <= handleRadius {
                return .vertex(idx)
            }
        }

        // 2. Edge segments
        if viewPts.count >= 2 {
            for i in 0..<(viewPts.count - 1) {
                if AngleMath.distanceToSegment(point: viewPoint, a: viewPts[i], b: viewPts[i + 1]) <= 9 {
                    return .body
                }
            }
            if polygon.isClosed && viewPts.count >= 3 {
                if AngleMath.distanceToSegment(point: viewPoint, a: viewPts[viewPts.count - 1], b: viewPts[0]) <= 9 {
                    return .body
                }
            }
        }

        // 3. Interior of closed polygon
        if polygon.isClosed && pointInPolygon(viewPoint, vertices: viewPts) {
            return .body
        }

        return nil
    }
}
