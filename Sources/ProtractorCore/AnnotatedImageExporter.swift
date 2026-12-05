import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ExportFormat: String, CaseIterable, Sendable {
    case png
    case jpeg

    public var utType: UTType {
        switch self {
        case .png: return .png
        case .jpeg: return .jpeg
        }
    }

    public var fileExtension: String { rawValue }
}

/// Renders an image together with its angle measurements and protractor dial at full resolution
/// for exporting as PNG/JPEG or copying to the clipboard.
public enum AnnotatedImageExporter {
    public static func renderAnnotatedImage(
        baseImage: CGImage,
        measurements: [AngleMeasurement],
        selectedMeasurementID: UUID?,
        rulers: [RulerMeasurement] = [],
        selectedRulerID: UUID? = nil,
        polygons: [PolygonMeasurement] = [],
        selectedPolygonID: UUID? = nil,
        appearance: ProtractorAppearance,
        includeProtractorDial: Bool = true
    ) -> CGImage? {
        let width = baseImage.width
        let height = baseImage.height
        guard width > 0, height > 0,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }

        // Draw original image in standard CG bottom-left coordinates first
        ctx.draw(baseImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Flip to top-left coordinates to match image pixel space of measurements
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)

        // Scale visual stroke/font weights harmoniously with image size (baseline 1200px)
        let refDim = CGFloat(min(width, height))
        let scale = max(0.75, min(3.5, refDim / 950.0))

        NSGraphicsContext.saveGraphicsState()
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.current = nsCtx

        for m in measurements where m.isVisible {
            let isSelected = (m.id == selectedMeasurementID)
            let dialRadius = appearance.dialRadius * scale
            if isSelected && includeProtractorDial && appearance.dialStyle != .minimalArc {
                drawProtractorDial(
                    in: ctx,
                    measurement: m,
                    radius: dialRadius,
                    appearance: appearance,
                    scale: scale
                )
            }
            drawMeasurementOverlay(
                in: ctx,
                measurement: m,
                isSelected: isSelected,
                appearance: appearance,
                dialRadius: dialRadius,
                scale: scale
            )
        }

        for p in polygons where p.isVisible {
            drawPolygonOverlay(
                in: ctx,
                polygon: p,
                isSelected: p.id == selectedPolygonID,
                appearance: appearance,
                scale: scale
            )
        }

        for r in rulers where r.isVisible {
            drawRulerOverlay(
                in: ctx,
                ruler: r,
                isSelected: r.id == selectedRulerID,
                appearance: appearance,
                scale: scale
            )
        }

        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()

        return ctx.makeImage()
    }

    public static func encode(image: CGImage, format: ExportFormat, jpegQuality: Double = 0.92) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data as CFMutableData,
            format.utType.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        var props: [CFString: Any] = [:]
        if format == .jpeg {
            props[kCGImageDestinationLossyCompressionQuality] = jpegQuality
        }
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    // MARK: - CoreGraphics Vector Drawing Helpers

    private static func drawProtractorDial(
        in ctx: CGContext,
        measurement: AngleMeasurement,
        radius: CGFloat,
        appearance: ProtractorAppearance,
        scale: CGFloat
    ) {
        let v = measurement.vertex
        let baseline = measurement.effectiveBaselineRadians
        let isFull = (appearance.dialStyle == .fullCircle360) || measurement.showReflex
        let dir = AngleMath.semicircleDirection(measurement: measurement)
        let opacity = CGFloat(appearance.opacity)
        let accent = measurement.color.rgba

        ctx.saveGState()

        // Frosted dark translucent dial body
        let innerRadius = radius * 0.24
        ctx.beginPath()
        if isFull {
            ctx.addArc(center: v, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
            ctx.addArc(center: v, radius: innerRadius, startAngle: .pi * 2, endAngle: 0, clockwise: true)
        } else {
            let startA = baseline
            let endA = baseline + dir * .pi
            // In flipped CGContext, clockwise: false sweeps in +angle direction
            let clockwise = dir < 0
            ctx.addArc(center: v, radius: radius, startAngle: startA, endAngle: endA, clockwise: clockwise)
            ctx.addArc(center: v, radius: innerRadius, startAngle: endA, endAngle: startA, clockwise: !clockwise)
            ctx.closePath()
        }
        ctx.setFillColor(CGColor(srgbRed: 0.06, green: 0.08, blue: 0.12, alpha: 0.22 * opacity))
        ctx.fillPath(using: .evenOdd)

        // Outer crisp ring border
        ctx.beginPath()
        if isFull {
            ctx.addArc(center: v, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        } else {
            let startA = baseline
            let endA = baseline + dir * .pi
            ctx.addArc(center: v, radius: radius, startAngle: startA, endAngle: endA, clockwise: dir < 0)
            ctx.closePath()
        }
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.65 * opacity))
        ctx.setLineWidth(1.5 * scale)
        ctx.strokePath()

        // Baseline axis line
        let pLeft = AngleMath.point(from: v, angle: baseline + .pi, distance: radius)
        let pRight = AngleMath.point(from: v, angle: baseline, distance: radius)
        ctx.setStrokeColor(CGColor(srgbRed: accent.r, green: accent.g, blue: accent.b, alpha: 0.55 * opacity))
        ctx.setLineWidth(1.25 * scale)
        ctx.move(to: pLeft)
        ctx.addLine(to: pRight)
        ctx.strokePath()

        // Degree ticks
        let maxDeg = isFull ? 359 : 180
        for deg in 0...maxDeg {
            let radOffset = Double(deg) * .pi / 180.0
            let angle = isFull ? (baseline - radOffset) : (baseline + dir * radOffset)
            let isMajor = deg % 10 == 0
            let isMid = deg % 5 == 0
            let tickLen: CGFloat = isMajor ? 14 * scale : (isMid ? 9 * scale : 5 * scale)
            let outer = AngleMath.point(from: v, angle: angle, distance: radius)
            let inner = AngleMath.point(from: v, angle: angle, distance: radius - tickLen)

            ctx.setStrokeColor(CGColor(
                srgbRed: 1, green: 1, blue: 1,
                alpha: (isMajor ? 0.90 : (isMid ? 0.65 : 0.35)) * opacity
            ))
            ctx.setLineWidth((isMajor ? 1.5 : (isMid ? 1.1 : 0.7)) * scale)
            ctx.move(to: outer)
            ctx.addLine(to: inner)
            ctx.strokePath()

            if appearance.showDegreeNumbers && isMajor {
                let shouldDrawLabel = isFull ? (deg % 30 == 0) : (deg % 10 == 0 && deg <= 180)
                if shouldDrawLabel {
                    let labelRadius = radius - 26 * scale
                    let pos = AngleMath.point(from: v, angle: angle, distance: labelRadius)
                    drawCenteredLabel(
                        "\(deg)",
                        center: pos,
                        fontSize: 10.5 * scale,
                        color: NSColor(white: 1.0, alpha: 0.90 * opacity)
                    )
                }
            }
        }

        ctx.restoreGState()
    }

    private static func drawMeasurementOverlay(
        in ctx: CGContext,
        measurement: AngleMeasurement,
        isSelected: Bool,
        appearance: ProtractorAppearance,
        dialRadius: CGFloat,
        scale: CGFloat
    ) {
        let v = measurement.vertex
        let a = measurement.pointA
        let b = measurement.pointB
        let c = measurement.color.rgba
        let strokeColor = CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 0.96)
        let fillColor = CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: isSelected ? 0.22 : 0.14)

        let arcRadius = min(max(min(measurement.rayALength, measurement.rayBLength) * 0.42, 34 * scale), dialRadius * 0.68)
        let startA = measurement.rayAAngleRadians
        let sweep = measurement.displayedSweepRadians
        let endA = startA + sweep
        let clockwise = sweep < 0

        ctx.saveGState()

        // Shaded angle sector wedge
        ctx.beginPath()
        ctx.move(to: v)
        ctx.addArc(center: v, radius: arcRadius, startAngle: startA, endAngle: endA, clockwise: clockwise)
        ctx.closePath()
        ctx.setFillColor(fillColor)
        ctx.fillPath()

        // Arc outline
        ctx.beginPath()
        ctx.addArc(center: v, radius: arcRadius, startAngle: startA, endAngle: endA, clockwise: clockwise)
        ctx.setStrokeColor(strokeColor)
        ctx.setLineWidth(2.2 * scale)
        ctx.strokePath()

        // Dual-contrast rays (dark halo + vibrant colored line)
        ctx.setLineCap(.round)
        ctx.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.55))
        ctx.setLineWidth(4.5 * scale)
        ctx.move(to: v)
        ctx.addLine(to: a)
        ctx.move(to: v)
        ctx.addLine(to: b)
        ctx.strokePath()

        ctx.setStrokeColor(strokeColor)
        ctx.setLineWidth(2.4 * scale)
        ctx.move(to: v)
        ctx.addLine(to: a)
        ctx.move(to: v)
        ctx.addLine(to: b)
        ctx.strokePath()

        // Vertex & endpoint markers
        let dotR: CGFloat = 5.5 * scale
        for pt in [v, a, b] {
            let rect = CGRect(x: pt.x - dotR, y: pt.y - dotR, width: dotR * 2, height: dotR * 2)
            ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 0.9))
            ctx.fillEllipse(in: rect)
            ctx.setStrokeColor(strokeColor)
            ctx.setLineWidth(2.0 * scale)
            ctx.strokeEllipse(in: rect)
        }

        // Pill badge with angle reading along bisector
        let bisector = AngleMath.bisectorAngleRadians(measurement: measurement)
        let badgeDist = arcRadius + 30 * scale
        let badgeCenter = AngleMath.point(from: v, angle: bisector, distance: badgeDist)
        let angleStr = AngleMath.format(
            degrees: measurement.displayedAngleDegrees,
            unit: appearance.unit,
            decimalPlaces: appearance.decimalPlaces
        )
        let badgeText = measurement.name.isEmpty ? angleStr : "\(measurement.name)  \(angleStr)"

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13.5 * scale, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let attrStr = NSAttributedString(string: badgeText, attributes: attrs)
        let textSize = attrStr.size()
        let padX: CGFloat = 10 * scale
        let padY: CGFloat = 5 * scale
        let pillRect = CGRect(
            x: badgeCenter.x - textSize.width * 0.5 - padX,
            y: badgeCenter.y - textSize.height * 0.5 - padY,
            width: textSize.width + padX * 2,
            height: textSize.height + padY * 2
        )
        let pillPath = CGPath(
            roundedRect: pillRect,
            cornerWidth: pillRect.height * 0.5,
            cornerHeight: pillRect.height * 0.5,
            transform: nil
        )
        ctx.addPath(pillPath)
        ctx.setFillColor(CGColor(srgbRed: 0.07, green: 0.09, blue: 0.13, alpha: 0.88))
        ctx.fillPath()
        ctx.addPath(pillPath)
        ctx.setStrokeColor(strokeColor)
        ctx.setLineWidth(1.5 * scale)
        ctx.strokePath()

        attrStr.draw(at: CGPoint(
            x: pillRect.midX - textSize.width * 0.5,
            y: pillRect.midY - textSize.height * 0.5
        ))

        ctx.restoreGState()
    }

    private static func drawRulerOverlay(
        in ctx: CGContext,
        ruler: RulerMeasurement,
        isSelected: Bool,
        appearance: ProtractorAppearance,
        scale: CGFloat
    ) {
        let s = ruler.start
        let e = ruler.end
        let len = AngleMath.distance(s, e)
        guard len > 1e-3 else { return }

        let c = ruler.color.rgba
        let strokeColor = CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 0.96)
        let opacity = CGFloat(appearance.opacity)
        let ux = (e.x - s.x) / len
        let uy = (e.y - s.y) / len
        let side: CGFloat = ruler.flipSide ? -1.0 : 1.0
        let nx = -uy * side
        let ny = ux * side
        let bandW = appearance.rulerBandWidth * scale

        ctx.saveGState()

        // Optional ΔX / ΔY projection guides
        if ruler.showDeltaComponents {
            let corner = CGPoint(x: e.x, y: s.y)
            ctx.saveGState()
            ctx.setLineDash(phase: 0, lengths: [6 * scale, 5 * scale])
            ctx.setStrokeColor(CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 0.55))
            ctx.setLineWidth(1.5 * scale)
            ctx.move(to: s)
            ctx.addLine(to: corner)
            ctx.addLine(to: e)
            ctx.strokePath()
            ctx.restoreGState()
        }

        // Translucent straightedge body + ticks ONLY on the active ruler when draftingRule is chosen
        if isSelected && appearance.rulerStyle == .draftingRule {
            let p0 = s
            let p1 = e
            let p2 = CGPoint(x: e.x + nx * bandW, y: e.y + ny * bandW)
            let p3 = CGPoint(x: s.x + nx * bandW, y: s.y + ny * bandW)

            ctx.beginPath()
            ctx.move(to: p0)
            ctx.addLine(to: p1)
            ctx.addLine(to: p2)
            ctx.addLine(to: p3)
            ctx.closePath()
            ctx.setFillColor(CGColor(srgbRed: 0.06, green: 0.08, blue: 0.12, alpha: (isSelected ? 0.50 : 0.34) * opacity))
            ctx.fillPath()

            ctx.beginPath()
            ctx.move(to: p0)
            ctx.addLine(to: p1)
            ctx.addLine(to: p2)
            ctx.addLine(to: p3)
            ctx.closePath()
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.55 * opacity))
            ctx.setLineWidth(1.2 * scale)
            ctx.strokePath()

            // Graduated scale ticks
            let totalUnits = RulerMath.convert(
                pixels: Double(len),
                to: appearance.lengthUnit,
                calibration: appearance.calibration
            )
            let (majorStep, subs) = RulerMath.tickSpacing(
                totalLengthInUnits: totalUnits,
                viewPixelLength: len / scale,
                unit: appearance.lengthUnit
            )
            let minorStep = majorStep / Double(max(1, subs))
            let totalSteps = Int(floor(totalUnits / minorStep))
            let maxTicks = min(totalSteps, 800)

            for i in 0...maxTicks {
                let val = Double(i) * minorStep
                let frac = CGFloat(val / max(totalUnits, 1e-9))
                if frac > 1.0001 { break }
                let dist = frac * len
                let isMajor = (i % subs == 0)
                let isHalf = (subs % 2 == 0) && (i % (subs / 2) == 0)
                let tickH = bandW * (isMajor ? 0.42 : (isHalf ? 0.28 : 0.17))

                let base = CGPoint(x: s.x + ux * dist, y: s.y + uy * dist)
                let tip = CGPoint(x: base.x + nx * tickH, y: base.y + ny * tickH)
                ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: (isMajor ? 0.90 : 0.45) * opacity))
                ctx.setLineWidth((isMajor ? 1.3 : 0.8) * scale)
                ctx.move(to: base)
                ctx.addLine(to: tip)
                ctx.strokePath()

                if isMajor && dist < len - 14 * scale {
                    let lblPos = CGPoint(x: base.x + nx * (bandW * 0.68), y: base.y + ny * (bandW * 0.68))
                    drawCenteredLabel(
                        RulerMath.formatTickNumber(val),
                        center: lblPos,
                        fontSize: 9.5 * scale,
                        color: NSColor(white: 1.0, alpha: 0.88 * opacity)
                    )
                }
            }
        } else {
            // Dimension line end-caps
            let capH: CGFloat = 12 * scale
            ctx.setStrokeColor(strokeColor)
            ctx.setLineWidth(1.8 * scale)
            for pt in [s, e] {
                ctx.move(to: CGPoint(x: pt.x - nx * capH, y: pt.y - ny * capH))
                ctx.addLine(to: CGPoint(x: pt.x + nx * capH, y: pt.y + ny * capH))
            }
            ctx.strokePath()
        }

        // Dual-contrast primary measuring baseline
        ctx.setLineCap(.round)
        ctx.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.55))
        ctx.setLineWidth(4.2 * scale)
        ctx.move(to: s)
        ctx.addLine(to: e)
        ctx.strokePath()

        ctx.setStrokeColor(strokeColor)
        ctx.setLineWidth(2.2 * scale)
        ctx.move(to: s)
        ctx.addLine(to: e)
        ctx.strokePath()

        // Endpoint dots
        let dotR: CGFloat = 5.0 * scale
        for pt in [s, e] {
            let rect = CGRect(x: pt.x - dotR, y: pt.y - dotR, width: dotR * 2, height: dotR * 2)
            ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 0.92))
            ctx.fillEllipse(in: rect)
            ctx.setStrokeColor(strokeColor)
            ctx.setLineWidth(2.0 * scale)
            ctx.strokeEllipse(in: rect)
        }

        // Floating length pill badge offset cleanly away from the straightedge
        let mid = ruler.midpoint
        let pillOffset: CGFloat = appearance.rulerStyle == .draftingRule ? -22 * scale : -18 * scale
        let badgeCenter = CGPoint(x: mid.x + nx * pillOffset, y: mid.y + ny * pillOffset)
        let lenText = RulerMath.format(
            pixels: ruler.pixelLength,
            unit: appearance.lengthUnit,
            calibration: appearance.calibration,
            decimalPlaces: appearance.lengthDecimalPlaces
        )
        let badgeText = ruler.name.isEmpty ? lenText : "\(ruler.name)  \(lenText)"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13.0 * scale, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let attrStr = NSAttributedString(string: badgeText, attributes: attrs)
        let textSize = attrStr.size()
        let padX: CGFloat = 10 * scale
        let padY: CGFloat = 5 * scale
        let pillRect = CGRect(
            x: badgeCenter.x - textSize.width * 0.5 - padX,
            y: badgeCenter.y - textSize.height * 0.5 - padY,
            width: textSize.width + padX * 2,
            height: textSize.height + padY * 2
        )
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillRect.height * 0.5, cornerHeight: pillRect.height * 0.5, transform: nil)
        ctx.addPath(pillPath)
        ctx.setFillColor(CGColor(srgbRed: 0.07, green: 0.09, blue: 0.13, alpha: 0.88))
        ctx.fillPath()
        ctx.addPath(pillPath)
        ctx.setStrokeColor(strokeColor)
        ctx.setLineWidth(1.5 * scale)
        ctx.strokePath()
        attrStr.draw(at: CGPoint(x: pillRect.midX - textSize.width * 0.5, y: pillRect.midY - textSize.height * 0.5))

        ctx.restoreGState()
    }

    private static func drawPolygonOverlay(
        in ctx: CGContext,
        polygon: PolygonMeasurement,
        isSelected: Bool,
        appearance: ProtractorAppearance,
        scale: CGFloat
    ) {
        guard polygon.points.count >= 2 else { return }
        let c = polygon.color.rgba
        let strokeColor = CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: 0.96)

        ctx.saveGState()

        ctx.beginPath()
        ctx.move(to: polygon.points[0])
        for pt in polygon.points.dropFirst() {
            ctx.addLine(to: pt)
        }
        if polygon.isClosed && polygon.points.count >= 3 {
            ctx.closePath()
            ctx.setFillColor(CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: isSelected ? 0.22 : 0.14))
            ctx.fillPath()

            ctx.beginPath()
            ctx.move(to: polygon.points[0])
            for pt in polygon.points.dropFirst() {
                ctx.addLine(to: pt)
            }
            ctx.closePath()
        }

        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.52))
        ctx.setLineWidth(4.0 * scale)
        ctx.strokePath()

        ctx.beginPath()
        ctx.move(to: polygon.points[0])
        for pt in polygon.points.dropFirst() {
            ctx.addLine(to: pt)
        }
        if polygon.isClosed && polygon.points.count >= 3 {
            ctx.closePath()
        }
        ctx.setStrokeColor(strokeColor)
        ctx.setLineWidth(2.1 * scale)
        ctx.strokePath()

        let dotR: CGFloat = 4.5 * scale
        for pt in polygon.points {
            let rect = CGRect(x: pt.x - dotR, y: pt.y - dotR, width: dotR * 2, height: dotR * 2)
            ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 0.92))
            ctx.fillEllipse(in: rect)
            ctx.setStrokeColor(strokeColor)
            ctx.setLineWidth(1.8 * scale)
            ctx.strokeEllipse(in: rect)
        }

        // Centroid Area / Perimeter pill badge
        let badgeCenter = polygon.centroid
        let primaryText = polygon.isClosed
            ? PolygonMath.formatArea(
                pixelArea: polygon.pixelArea,
                unit: appearance.lengthUnit,
                calibration: appearance.calibration,
                decimalPlaces: appearance.lengthDecimalPlaces
            )
            : RulerMath.format(
                pixels: polygon.pixelPerimeter,
                unit: appearance.lengthUnit,
                calibration: appearance.calibration,
                decimalPlaces: appearance.lengthDecimalPlaces
            )
        let badgeText = polygon.name.isEmpty ? primaryText : "\(polygon.name)  \(primaryText)"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13.0 * scale, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let attrStr = NSAttributedString(string: badgeText, attributes: attrs)
        let textSize = attrStr.size()
        let padX: CGFloat = 10 * scale
        let padY: CGFloat = 5 * scale
        let pillRect = CGRect(
            x: badgeCenter.x - textSize.width * 0.5 - padX,
            y: badgeCenter.y - textSize.height * 0.5 - padY,
            width: textSize.width + padX * 2,
            height: textSize.height + padY * 2
        )
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillRect.height * 0.5, cornerHeight: pillRect.height * 0.5, transform: nil)
        ctx.addPath(pillPath)
        ctx.setFillColor(CGColor(srgbRed: 0.07, green: 0.09, blue: 0.13, alpha: 0.88))
        ctx.fillPath()
        ctx.addPath(pillPath)
        ctx.setStrokeColor(strokeColor)
        ctx.setLineWidth(1.5 * scale)
        ctx.strokePath()
        attrStr.draw(at: CGPoint(x: pillRect.midX - textSize.width * 0.5, y: pillRect.midY - textSize.height * 0.5))

        ctx.restoreGState()
    }

    private static func drawCenteredLabel(_ text: String, center: CGPoint, fontSize: CGFloat, color: NSColor) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .medium),
            .foregroundColor: color
        ]
        let str = NSAttributedString(string: text, attributes: attrs)
        let sz = str.size()
        str.draw(at: CGPoint(x: center.x - sz.width * 0.5, y: center.y - sz.height * 0.5))
    }
}
