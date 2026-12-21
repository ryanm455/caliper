import CoreGraphics
import Foundation

/// Portable workspace document format (`.caliper`) storing the image and all measurements.
public struct ProtractorSessionDocument: Codable, Sendable {
    public var version: Int = 1
    public var imageTitle: String
    public var imagePNGData: Data
    public var measurements: [AngleMeasurement]
    public var rulers: [RulerMeasurement]
    public var polygons: [PolygonMeasurement]
    public var appearance: ProtractorAppearance
    public var adjustments: ImageAdjustments

    /// Reject unsupported versions and unsafe drawing values before replacing a workspace.
    public var isValid: Bool {
        func validPoint(_ p: CGPoint) -> Bool {
            abs(p.x) < 1e9 && abs(p.y) < 1e9
        }
        let ids = measurements.map(\.id) + rulers.map(\.id) + polygons.map(\.id)
        guard version == 1, Set(ids).count == ids.count,
              (0...6).contains(appearance.decimalPlaces),
              (0...6).contains(appearance.lengthDecimalPlaces),
              (1...1024).contains(appearance.dialRadius),
              (1...512).contains(appearance.rulerBandWidth),
              (0...1).contains(appearance.opacity),
              (-0.6...0.6).contains(adjustments.brightness),
              (0.5...2.5).contains(adjustments.contrast) else { return false }
        if let scale = appearance.calibration.metersPerPixel, !(scale > 0 && scale < 1e100) { return false }
        return measurements.allSatisfy { validPoint($0.vertex) && validPoint($0.pointA) && validPoint($0.pointB) }
            && rulers.allSatisfy { validPoint($0.start) && validPoint($0.end) }
            && polygons.allSatisfy { $0.points.count >= ($0.isClosed ? 3 : 2) && $0.points.allSatisfy(validPoint) }
    }

    public init(
        imageTitle: String,
        imagePNGData: Data,
        measurements: [AngleMeasurement],
        rulers: [RulerMeasurement],
        polygons: [PolygonMeasurement],
        appearance: ProtractorAppearance,
        adjustments: ImageAdjustments
    ) {
        self.imageTitle = imageTitle
        self.imagePNGData = imagePNGData
        self.measurements = measurements
        self.rulers = rulers
        self.polygons = polygons
        self.appearance = appearance
        self.adjustments = adjustments
    }
}

/// Exports structured CSV and Markdown measurement summaries covering angles, rulers, and areas.
public enum MeasurementReportExporter {

    public static func makeCSV(
        imageTitle: String,
        measurements: [AngleMeasurement],
        rulers: [RulerMeasurement],
        polygons: [PolygonMeasurement],
        appearance: ProtractorAppearance
    ) -> String {
        var lines: [String] = []
        lines.append("Type,Name,Primary Value,Secondary / Details,Pixels,Extra")

        for m in measurements {
            let primary = AngleMath.format(
                degrees: m.displayedAngleDegrees,
                unit: appearance.unit,
                decimalPlaces: appearance.decimalPlaces
            )
            let details = String(
                format: "Interior %.2f° | Reflex %.2f° | Radians %@ | DMS %@",
                m.interiorAngleDegrees,
                m.reflexAngleDegrees,
                AngleMath.formatRadians(m.displayedAngleDegrees),
                AngleMath.formatDMS(m.displayedAngleDegrees)
            )
            let px = String(format: "RayA %.1f px / RayB %.1f px", m.rayALength, m.rayBLength)
            let extra = "Slope \(AngleMath.formatSlope(m.interiorAngleDegrees))"
            lines.append([csv("Angle"), csv(safeLabel(m.name)), csv(primary), csv(details), csv(px), csv(extra)].joined(separator: ","))
        }

        let cal = appearance.calibration
        let lUnit = appearance.lengthUnit
        let lDec = appearance.lengthDecimalPlaces

        for r in rulers {
            let primary = RulerMath.format(pixels: r.pixelLength, unit: lUnit, calibration: cal, decimalPlaces: lDec)
            let dx = RulerMath.format(pixels: abs(r.deltaX), unit: lUnit, calibration: cal, decimalPlaces: lDec)
            let dy = RulerMath.format(pixels: abs(r.deltaY), unit: lUnit, calibration: cal, decimalPlaces: lDec)
            let details = "dX \(dx) | dY \(dy)"
            let px = String(format: "%.1f px", r.pixelLength)
            let extra = String(format: "Heading %.1f°", r.mathAngleDegrees)
            lines.append([csv("Ruler"), csv(safeLabel(r.name)), csv(primary), csv(details), csv(px), csv(extra)].joined(separator: ","))
        }

        for p in polygons {
            let area = p.isClosed
                ? PolygonMath.formatArea(pixelArea: p.pixelArea, unit: lUnit, calibration: cal, decimalPlaces: lDec)
                : "Open Polyline"
            let perim = RulerMath.format(pixels: p.pixelPerimeter, unit: lUnit, calibration: cal, decimalPlaces: lDec)
            let px = String(format: "Area %.0f px² | Perimeter %.1f px", p.pixelArea, p.pixelPerimeter)
            let extra = "\(p.points.count) vertices"
            lines.append([csv(p.isClosed ? "Area" : "Polyline"), csv(safeLabel(p.name)), csv(area), csv("Perimeter \(perim)"), csv(px), csv(extra)].joined(separator: ","))
        }

        return lines.joined(separator: "\n") + "\n"
    }

    public static func makeMarkdown(
        imageTitle: String,
        measurements: [AngleMeasurement],
        rulers: [RulerMeasurement],
        polygons: [PolygonMeasurement],
        appearance: ProtractorAppearance
    ) -> String {
        var out: [String] = []
        out.append("# Measurement Report — \(imageTitle)")
        if let desc = appearance.calibration.referenceDescription, appearance.calibration.isCalibrated {
            out.append("\n**Scale Calibration:** `\(desc)`")
        }

        if !measurements.isEmpty {
            out.append("\n## Angles\n")
            out.append("| Name | Reading | Interior | Reflex | Radians | Slope |")
            out.append("| :--- | ---: | ---: | ---: | ---: | ---: |")
            for m in measurements {
                let primary = AngleMath.format(degrees: m.displayedAngleDegrees, unit: appearance.unit, decimalPlaces: appearance.decimalPlaces)
                let inter = AngleMath.formatDegrees(m.interiorAngleDegrees, decimalPlaces: appearance.decimalPlaces)
                let refl = AngleMath.formatDegrees(m.reflexAngleDegrees, decimalPlaces: appearance.decimalPlaces)
                let rad = AngleMath.formatRadians(m.displayedAngleDegrees)
                let slope = AngleMath.formatSlope(m.interiorAngleDegrees)
                out.append("| \(markdownLabel(m.name)) | **\(primary)** | \(inter) | \(refl) | \(rad) | \(slope) |")
            }
        }

        let cal = appearance.calibration
        let lUnit = appearance.lengthUnit
        let lDec = appearance.lengthDecimalPlaces

        if !rulers.isEmpty {
            out.append("\n## Rulers\n")
            out.append("| Name | Length | Pixels | ΔX | ΔY | Angle |")
            out.append("| :--- | ---: | ---: | ---: | ---: | ---: |")
            for r in rulers {
                let len = RulerMath.format(pixels: r.pixelLength, unit: lUnit, calibration: cal, decimalPlaces: lDec)
                let px = String(format: "%.1f px", r.pixelLength)
                let dx = RulerMath.format(pixels: abs(r.deltaX), unit: lUnit, calibration: cal, decimalPlaces: lDec)
                let dy = RulerMath.format(pixels: abs(r.deltaY), unit: lUnit, calibration: cal, decimalPlaces: lDec)
                let ang = String(format: "%.1f°", r.mathAngleDegrees)
                out.append("| \(markdownLabel(r.name)) | **\(len)** | \(px) | \(dx) | \(dy) | \(ang) |")
            }
        }

        if !polygons.isEmpty {
            out.append("\n## Areas & Polylines\n")
            out.append("| Name | Area | Perimeter | Vertices |")
            out.append("| :--- | ---: | ---: | ---: |")
            for p in polygons {
                let area = p.isClosed
                    ? PolygonMath.formatArea(pixelArea: p.pixelArea, unit: lUnit, calibration: cal, decimalPlaces: lDec)
                    : "—"
                let perim = RulerMath.format(pixels: p.pixelPerimeter, unit: lUnit, calibration: cal, decimalPlaces: lDec)
                out.append("| \(markdownLabel(p.name)) | **\(area)** | \(perim) | \(p.points.count) |")
            }
        }

        return out.joined(separator: "\n") + "\n"
    }

    private static func safeLabel(_ value: String) -> String {
        guard let first = value.trimmingCharacters(in: .whitespacesAndNewlines).first,
              "=+-@".contains(first) else { return value }
        return "'" + value
    }

    private static func markdownLabel(_ value: String) -> String {
        value.components(separatedBy: .newlines).joined(separator: " ")
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "|", with: "\\|")
    }

    private static func csv(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}
