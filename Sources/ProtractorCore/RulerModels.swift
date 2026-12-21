import CoreGraphics
import Foundation

/// Display units for ruler length measurements.
public enum LengthUnit: String, CaseIterable, Codable, Sendable, Identifiable {
    case pixels = "Pixels (px)"
    case millimeters = "Millimeters (mm)"
    case centimeters = "Centimeters (cm)"
    case meters = "Meters (m)"
    case inches = "Inches (in)"
    case feet = "Feet (ft)"
    case points = "Points (pt)"

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .pixels: return "px"
        case .millimeters: return "mm"
        case .centimeters: return "cm"
        case .meters: return "m"
        case .inches: return "in"
        case .feet: return "ft"
        case .points: return "pt"
        }
    }

    public var isPhysical: Bool {
        self != .pixels
    }

    /// Number of meters per 1 unit (nil for `.pixels`, which depends on calibration).
    public var metersPerUnit: Double? {
        switch self {
        case .pixels: return nil
        case .millimeters: return 0.001
        case .centimeters: return 0.01
        case .meters: return 1.0
        case .inches: return 0.0254
        case .feet: return 0.3048
        case .points: return 0.0254 / 72.0
        }
    }
}

/// Visual style of the ruler overlay.
public enum RulerStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    case draftingRule = "Drafting Straightedge"
    case dimensionLine = "Dimension Line"

    public var id: String { rawValue }
}

/// Interactive handle or region on a ruler measurement.
public enum RulerHandle: Equatable, Hashable, Sendable {
    case start
    case end
    case body
}

/// Maps image pixels to real-world physical units.
public struct ScaleCalibration: Equatable, Codable, Sendable {
    /// Physical meters per 1 image pixel when calibrated.
    public var metersPerPixel: Double?
    /// Human-readable summary of how the scale was calibrated (e.g. "500 px = 5.0 m").
    public var referenceDescription: String?

    /// Default assumed DPI (72 pt/in) used only when viewing physical units without explicit calibration.
    public static let defaultFallbackDPI: Double = 72.0

    public var isCalibrated: Bool {
        if let mpp = metersPerPixel, mpp > 0 { return true }
        return false
    }

    public init(metersPerPixel: Double? = nil, referenceDescription: String? = nil) {
        self.metersPerPixel = metersPerPixel
        self.referenceDescription = referenceDescription
    }

    public static let uncalibrated = ScaleCalibration()

    /// Creates a calibration from a measured pixel span and its known physical value.
    public static func fromReference(
        pixelLength: Double,
        knownValue: Double,
        unit: LengthUnit
    ) -> ScaleCalibration? {
        guard pixelLength.isFinite, knownValue.isFinite, pixelLength > 1e-6, knownValue > 1e-9, let mpu = unit.metersPerUnit else {
            return nil
        }
        let meters = knownValue * mpu
        let mpp = meters / pixelLength
        guard mpp < 1e100, mpp > 0 else { return nil }
        let desc = String(format: "%.0f px = %.2f %@", pixelLength, knownValue, unit.symbol)
        return ScaleCalibration(metersPerPixel: mpp, referenceDescription: desc)
    }

    /// Effective meters-per-pixel (calibrated value if set, else fallback 72 DPI).
    public var effectiveMetersPerPixel: Double {
        if let mpp = metersPerPixel, mpp > 0 {
            return mpp
        }
        return 0.0254 / Self.defaultFallbackDPI
    }
}

/// A 2-point linear ruler measurement anchored in image pixel coordinates (top-left origin).
public struct RulerMeasurement: Identifiable, Equatable, Codable, Sendable {
    public var id: UUID
    public var name: String
    public var start: CGPoint
    public var end: CGPoint
    public var color: MeasurementColor
    public var isVisible: Bool
    public var isLocked: Bool
    public var showDeltaComponents: Bool
    /// Controls which side of the line the translucent drafting straightedge sits on (+1 or -1).
    public var flipSide: Bool

    public init(
        id: UUID = UUID(),
        name: String = "Ruler 1",
        start: CGPoint,
        end: CGPoint,
        color: MeasurementColor = .amber,
        isVisible: Bool = true,
        isLocked: Bool = false,
        showDeltaComponents: Bool = false,
        flipSide: Bool = false
    ) {
        self.id = id
        self.name = name
        self.start = start
        self.end = end
        self.color = color
        self.isVisible = isVisible
        self.isLocked = isLocked
        self.showDeltaComponents = showDeltaComponents
        self.flipSide = flipSide
    }

    /// Euclidean length in image pixels.
    public var pixelLength: Double {
        Double(AngleMath.distance(start, end))
    }

    public var deltaX: Double {
        Double(end.x - start.x)
    }

    public var deltaY: Double {
        Double(end.y - start.y)
    }

    public var midpoint: CGPoint {
        CGPoint(x: (start.x + end.x) * 0.5, y: (start.y + end.y) * 0.5)
    }

    /// Screen-space angle of `start -> end` in radians (0 = +X right, +pi/2 = +Y down).
    public var screenAngleRadians: Double {
        AngleMath.screenAngle(from: start, to: end)
    }

    /// Intuitive mathematical angle from horizontal right (+90° = straight up).
    public var mathAngleDegrees: Double {
        AngleMath.mathAngleDegrees(from: start, to: end)
    }

    /// Translates both endpoints by a delta in image pixel space.
    public mutating func translate(by delta: CGSize) {
        start = CGPoint(x: start.x + delta.width, y: start.y + delta.height)
        end = CGPoint(x: end.x + delta.width, y: end.y + delta.height)
    }

    /// Creates a cleanly proportioned horizontal ruler centered in an image of `imageSize`.
    public static func makeDefault(in imageSize: CGSize, index: Int = 1) -> RulerMeasurement {
        let minDim = max(min(imageSize.width, imageSize.height), 120)
        let halfSpan = min(max(minDim * 0.22, 70), 260)
        let jitter = CGFloat((index - 1) % 5) * 20
        let cy = imageSize.height * 0.5 + jitter
        let cx = imageSize.width * 0.5 + jitter
        return RulerMeasurement(
            name: "Ruler \(index)",
            start: CGPoint(x: cx - halfSpan, y: cy),
            end: CGPoint(x: cx + halfSpan, y: cy),
            color: MeasurementColor.paletteColor(at: index)
        )
    }
}

/// Pure linear measurement conversions, tick spacing, formatting, and hit-testing.
public enum RulerMath {

    /// Converts a distance in image pixels into `unit` using `calibration`.
    public static func convert(
        pixels: Double,
        to unit: LengthUnit,
        calibration: ScaleCalibration
    ) -> Double {
        if unit == .pixels {
            return pixels
        }
        guard let mpu = unit.metersPerUnit, mpu > 0 else { return pixels }
        let meters = pixels * calibration.effectiveMetersPerPixel
        return meters / mpu
    }

    /// Converts a physical distance in `unit` back into image pixels using `calibration`.
    public static func pixels(
        for value: Double,
        unit: LengthUnit,
        calibration: ScaleCalibration
    ) -> Double {
        if unit == .pixels {
            return value
        }
        guard let mpu = unit.metersPerUnit else { return value }
        let mpp = calibration.effectiveMetersPerPixel
        guard mpp > 0 else { return value }
        return (value * mpu) / mpp
    }

    /// Formats a pixel length in `unit` with clean decimal precision.
    public static func format(
        pixels: Double,
        unit: LengthUnit,
        calibration: ScaleCalibration,
        decimalPlaces: Int = 1
    ) -> String {
        let value = convert(pixels: pixels, to: unit, calibration: calibration)
        let clamped = max(0, min(3, decimalPlaces))
        let clean = abs(value) < 1e-9 ? 0.0 : value
        return String(format: "%.\(clamped)f %@", clean, unit.symbol)
    }

    /// Computes clean, human-readable major and minor tick increments for a ruler scale
    /// so ticks remain crisp and uncrowded at any zoom level or physical calibration.
    public static func tickSpacing(
        totalLengthInUnits: Double,
        viewPixelLength: CGFloat,
        unit: LengthUnit
    ) -> (major: Double, subdivisions: Int) {
        guard totalLengthInUnits > 1e-9, viewPixelLength > 20 else {
            return (1.0, 5)
        }
        // Aim for a major labeled tick roughly every 68 view points
        let desiredMajorCount = max(1.0, Double(viewPixelLength) / 68.0)
        let rawStep = totalLengthInUnits / desiredMajorCount

        if unit == .inches {
            let imperialSteps: [(Double, Int)] = [
                (0.125, 2), (0.25, 4), (0.5, 4), (1.0, 8), (2.0, 4),
                (5.0, 5), (10.0, 5), (12.0, 4), (24.0, 4), (50.0, 5), (100.0, 5)
            ]
            for (step, subs) in imperialSteps where step >= rawStep {
                return (step, subs)
            }
        }

        let exp = floor(log10(rawStep))
        let base = pow(10.0, exp)
        let normalized = rawStep / base
        if normalized <= 1.0 {
            return (1.0 * base, 10)
        } else if normalized <= 2.0 {
            return (2.0 * base, 4)
        } else if normalized <= 5.0 {
            return (5.0 * base, 5)
        } else {
            return (10.0 * base, 10)
        }
    }

    /// Formats a tick graduation label compactly (e.g. `0`, `10`, `2.5`, `0.25`).
    public static func formatTickNumber(_ value: Double) -> String {
        if abs(value) < 1e-9 { return "0" }
        let rounded = value.rounded()
        if abs(value - rounded) < 1e-4 {
            return String(format: "%.0f", rounded)
        }
        if abs(value * 10 - (value * 10).rounded()) < 1e-4 {
            return String(format: "%.1f", value)
        }
        return String(format: "%.2f", value)
    }

    /// Hit-testing in view coordinates against a ruler measurement.
    public static func hitTest(
        viewPoint: CGPoint,
        ruler: RulerMeasurement,
        isSelected: Bool,
        transform: ViewportTransform,
        bandWidth: CGFloat,
        style: RulerStyle,
        handleRadius: CGFloat = 15
    ) -> RulerHandle? {
        guard ruler.isVisible else { return nil }

        let s = transform.imageToView(ruler.start)
        let e = transform.imageToView(ruler.end)

        if AngleMath.distance(viewPoint, s) <= handleRadius {
            return .start
        }
        if AngleMath.distance(viewPoint, e) <= handleRadius {
            return .end
        }

        // Hit the direct line segment
        if AngleMath.distanceToSegment(point: viewPoint, a: s, b: e) <= 10 {
            return .body
        }

        // Hit anywhere inside the translucent drafting straightedge body when selected
        if isSelected && style == .draftingRule {
            let dx = e.x - s.x
            let dy = e.y - s.y
            let len = hypot(dx, dy)
            if len > 1e-4 {
                let ux = dx / len
                let uy = dy / len
                // Unit normal perpendicular to start -> end
                let side: CGFloat = ruler.flipSide ? -1.0 : 1.0
                let nx = -uy * side
                let ny = ux * side

                let px = viewPoint.x - s.x
                let py = viewPoint.y - s.y
                let along = px * ux + py * uy
                let perp = px * nx + py * ny
                if along >= -6 && along <= len + 6 && perp >= -4 && perp <= bandWidth + 4 {
                    return .body
                }
            }
        }

        return nil
    }
}
