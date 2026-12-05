import CoreGraphics
import Foundation

/// Display units for angle readouts.
public enum AngleUnit: String, CaseIterable, Codable, Sendable, Identifiable {
    case degrees = "Degrees"
    case radians = "Radians"
    case dms = "DMS"
    case slope = "Slope"

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .degrees: return "DEG"
        case .radians: return "RAD"
        case .dms: return "DMS"
        case .slope: return "SLOPE"
        }
    }
}

/// Visual style of the protractor dial drawn over the active measurement.
public enum ProtractorDialStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    case semicircle180 = "180° Protractor"
    case fullCircle360 = "360° Compass"
    case minimalArc = "Minimal Arc"

    public var id: String { rawValue }
}

/// How the protractor dial's 0° reference baseline is oriented.
public enum BaselineMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case alignToRayA = "Align to Ray A"
    case horizontal = "Horizontal Level"
    case custom = "Free Rotation"

    public var id: String { rawValue }
}

/// Angle snap increments in degrees.
public enum SnapIncrement: Double, CaseIterable, Codable, Sendable, Identifiable {
    case off = 0
    case one = 1
    case five = 5
    case fifteen = 15
    case fortyFive = 45

    public var id: Double { rawValue }

    public var label: String {
        switch self {
        case .off: return "Off"
        case .one: return "1°"
        case .five: return "5°"
        case .fifteen: return "15°"
        case .fortyFive: return "45°"
        }
    }
}

/// High-contrast instrument accent colors usable over dark or bright images.
public enum MeasurementColor: String, CaseIterable, Codable, Sendable, Identifiable {
    case cyan = "Cyan"
    case amber = "Amber"
    case coral = "Coral"
    case emerald = "Emerald"
    case violet = "Violet"
    case white = "White"

    public var id: String { rawValue }

    public var rgba: (r: Double, g: Double, b: Double, a: Double) {
        switch self {
        case .cyan:    return (0.14, 0.84, 0.96, 1.0)
        case .amber:   return (1.00, 0.72, 0.16, 1.0)
        case .coral:   return (1.00, 0.36, 0.42, 1.0)
        case .emerald: return (0.20, 0.88, 0.56, 1.0)
        case .violet:  return (0.68, 0.50, 1.00, 1.0)
        case .white:   return (0.97, 0.98, 1.00, 1.0)
        }
    }

    public var cgColor: CGColor {
        let c = rgba
        return CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a)
    }

    public static func paletteColor(at index: Int) -> MeasurementColor {
        let cases = allCases
        return cases[abs(index) % cases.count]
    }
}

/// Which interactive handle or region on a measurement is active/targeted.
public enum MeasurementHandle: Equatable, Hashable, Sendable {
    case vertex
    case pointA
    case pointB
    case rotationHandle
    case body
}

/// A single 3-point angle measurement anchored in image pixel coordinates (top-left origin).
public struct AngleMeasurement: Identifiable, Equatable, Codable, Sendable {
    public var id: UUID
    public var name: String
    public var vertex: CGPoint
    public var pointA: CGPoint
    public var pointB: CGPoint
    public var color: MeasurementColor
    public var showReflex: Bool
    public var isVisible: Bool
    public var isLocked: Bool
    public var baselineMode: BaselineMode
    /// Used when `baselineMode == .custom`. Angle in screen coordinates (radians, 0 = right, +CW).
    public var customBaselineRadians: Double

    public init(
        id: UUID = UUID(),
        name: String = "Angle 1",
        vertex: CGPoint,
        pointA: CGPoint,
        pointB: CGPoint,
        color: MeasurementColor = .cyan,
        showReflex: Bool = false,
        isVisible: Bool = true,
        isLocked: Bool = false,
        baselineMode: BaselineMode = .alignToRayA,
        customBaselineRadians: Double = 0
    ) {
        self.id = id
        self.name = name
        self.vertex = vertex
        self.pointA = pointA
        self.pointB = pointB
        self.color = color
        self.showReflex = showReflex
        self.isVisible = isVisible
        self.isLocked = isLocked
        self.baselineMode = baselineMode
        self.customBaselineRadians = customBaselineRadians
    }

    /// Interior angle between Ray A and Ray B in radians [0, pi].
    public var interiorAngleRadians: Double {
        AngleMath.interiorAngleRadians(vertex: vertex, pointA: pointA, pointB: pointB)
    }

    /// Interior angle in degrees [0, 180].
    public var interiorAngleDegrees: Double {
        interiorAngleRadians * 180.0 / .pi
    }

    /// Reflex (explementary) angle in degrees [180, 360].
    public var reflexAngleDegrees: Double {
        360.0 - interiorAngleDegrees
    }

    /// Currently displayed angle (interior or reflex) in degrees.
    public var displayedAngleDegrees: Double {
        showReflex ? reflexAngleDegrees : interiorAngleDegrees
    }

    /// Supplementary angle (180 - interior) in degrees.
    public var supplementaryAngleDegrees: Double {
        180.0 - interiorAngleDegrees
    }

    /// Complementary angle (90 - interior) when interior <= 90°.
    public var complementaryAngleDegrees: Double? {
        interiorAngleDegrees <= 90.0 + 1e-6 ? max(0, 90.0 - interiorAngleDegrees) : nil
    }

    /// Screen-space angle of Ray A in radians (0 = right, positive clockwise since y points down).
    public var rayAAngleRadians: Double {
        AngleMath.screenAngle(from: vertex, to: pointA)
    }

    /// Screen-space angle of Ray B in radians (0 = right, positive clockwise since y points down).
    public var rayBAngleRadians: Double {
        AngleMath.screenAngle(from: vertex, to: pointB)
    }

    /// Effective 0° baseline angle of the protractor dial in screen-space radians.
    public var effectiveBaselineRadians: Double {
        switch baselineMode {
        case .alignToRayA:
            return rayAAngleRadians
        case .horizontal:
            return 0
        case .custom:
            return customBaselineRadians
        }
    }

    /// Directed sweep from Ray A to Ray B matching `showReflex`.
    public var displayedSweepRadians: Double {
        AngleMath.displayedSweepRadians(
            from: rayAAngleRadians,
            to: rayBAngleRadians,
            showReflex: showReflex
        )
    }

    /// Ray lengths in image pixels.
    public var rayALength: CGFloat {
        AngleMath.distance(vertex, pointA)
    }

    public var rayBLength: CGFloat {
        AngleMath.distance(vertex, pointB)
    }

    /// Translates the entire measurement (vertex and both arm handles) by a delta in image space.
    public mutating func translate(by delta: CGSize) {
        vertex = CGPoint(x: vertex.x + delta.width, y: vertex.y + delta.height)
        pointA = CGPoint(x: pointA.x + delta.width, y: pointA.y + delta.height)
        pointB = CGPoint(x: pointB.x + delta.width, y: pointB.y + delta.height)
    }

    /// Creates a well-proportioned default protractor centered in an image of the given size.
    public static func makeDefault(in imageSize: CGSize, index: Int = 1) -> AngleMeasurement {
        let minDim = max(min(imageSize.width, imageSize.height), 100)
        let armLength = min(max(minDim * 0.24, 60), 260)
        let jitter = CGFloat((index - 1) % 5) * 18
        let center = CGPoint(
            x: imageSize.width * 0.5 + jitter,
            y: imageSize.height * 0.55 + jitter
        )
        let pA = CGPoint(x: center.x + armLength, y: center.y)
        // 45° up-right in top-left coordinate system (y decreases upward)
        let rad = -Double.pi / 4.0
        let pB = CGPoint(
            x: center.x + armLength * CGFloat(cos(rad)),
            y: center.y + armLength * CGFloat(sin(rad))
        )
        return AngleMeasurement(
            name: "Angle \(index)",
            vertex: center,
            pointA: pA,
            pointB: pB,
            color: MeasurementColor.paletteColor(at: index - 1)
        )
    }
}

/// Global protractor & ruler instrument appearance and readout preferences.
public struct ProtractorAppearance: Equatable, Codable, Sendable {
    public var dialStyle: ProtractorDialStyle = .minimalArc
    public var opacity: Double = 0.72
    public var dialRadius: CGFloat = 118
    public var showDegreeNumbers: Bool = true
    public var showDualScale: Bool = false
    public var showRayExtensions: Bool = false
    public var showLoupe: Bool = true
    public var showGrid: Bool = false
    public var showHorizonLine: Bool = false
    public var magneticEdgeSnap: Bool = false
    public var unit: AngleUnit = .degrees
    public var decimalPlaces: Int = 1
    public var snapIncrement: SnapIncrement = .off

    // Ruler instrument settings
    public var rulerStyle: RulerStyle = .dimensionLine
    public var lengthUnit: LengthUnit = .pixels
    public var lengthDecimalPlaces: Int = 1
    public var rulerBandWidth: CGFloat = 30
    public var calibration: ScaleCalibration = .uncalibrated

    public init() {}
}
