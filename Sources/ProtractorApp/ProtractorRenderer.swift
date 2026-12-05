import CoreGraphics
import ProtractorCore
import SwiftUI

extension MeasurementColor {
    var swiftUIColor: Color {
        let c = rgba
        return Color(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a)
    }
}

/// High-precision SwiftUI Canvas renderer for the image, protractor dial,
/// angle measurements, 3-point placement preview, and magnifier loupe.
@MainActor
enum ProtractorRenderer {

    static func render(
        context: inout GraphicsContext,
        size: CGSize,
        viewModel: AppViewModel
    ) {
        let tf = viewModel.viewportTransform

        // 1. Subtle workbench canvas background (checker / neutral dark drafting surface)
        drawWorkbenchBackground(context: &context, size: size)

        guard let cgImage = viewModel.cgImage else { return }

        // 2. Source Image with subtle drop shadow
        let imageRect = tf.imageRectInView
        context.drawLayer { layer in
            layer.addFilter(.shadow(color: .black.opacity(0.45), radius: 18, x: 0, y: 8))
            let img = Image(decorative: cgImage, scale: 1.0)
            layer.draw(img, in: imageRect)
        }

        // Crisp 1px image border
        context.stroke(
            Path(imageRect),
            with: .color(.white.opacity(0.14)),
            lineWidth: 1
        )

        // 3. Optional reference grid & horizon line clipped to image bounds
        if viewModel.appearance.showGrid || viewModel.appearance.showHorizonLine {
            var clipped = context
            clipped.clip(to: Path(imageRect))
            if viewModel.appearance.showGrid {
                drawReferenceGrid(context: &clipped, imageRect: imageRect)
            }
            if viewModel.appearance.showHorizonLine {
                let anchorPt: CGPoint? = viewModel.selectedMeasurement.map { tf.imageToView($0.vertex) }
                    ?? viewModel.selectedRuler.map { tf.imageToView($0.start) }
                drawHorizonLine(
                    context: &clipped,
                    imageRect: imageRect,
                    selectedVertexView: anchorPt
                )
            }
        }

        // 4. Draw inactive polygons, angles, and rulers first, then active selected item on top
        let selectedAngleID = viewModel.selectedMeasurementID
        let selectedRulerID = viewModel.selectedRulerID
        let selectedPolygonID = viewModel.selectedPolygonID

        for p in viewModel.polygons where p.isVisible && p.id != selectedPolygonID {
            drawPolygon(
                context: &context,
                polygon: p,
                isSelected: false,
                viewModel: viewModel,
                transform: tf
            )
        }

        for m in viewModel.measurements where m.isVisible && m.id != selectedAngleID {
            drawMeasurement(
                context: &context,
                measurement: m,
                isSelected: false,
                viewModel: viewModel,
                transform: tf
            )
        }

        for r in viewModel.rulers where r.isVisible && r.id != selectedRulerID {
            drawRuler(
                context: &context,
                ruler: r,
                isSelected: false,
                viewModel: viewModel,
                transform: tf
            )
        }

        if let selectedPoly = viewModel.selectedPolygon, selectedPoly.isVisible {
            drawPolygon(
                context: &context,
                polygon: selectedPoly,
                isSelected: true,
                viewModel: viewModel,
                transform: tf
            )
        }

        if let selected = viewModel.selectedMeasurement, selected.isVisible {
            let hoveredAngleHandle: MeasurementHandle? = {
                if case .angle(let id, let h) = viewModel.hoverTarget, id == selected.id { return h }
                return nil
            }()
            if viewModel.appearance.dialStyle != .minimalArc {
                drawProtractorDial(
                    context: &context,
                    measurement: selected,
                    appearance: viewModel.appearance,
                    transform: tf,
                    hoveredHandle: hoveredAngleHandle
                )
            }
            drawMeasurement(
                context: &context,
                measurement: selected,
                isSelected: true,
                viewModel: viewModel,
                transform: tf
            )
        }

        if let selectedRuler = viewModel.selectedRuler, selectedRuler.isVisible {
            drawRuler(
                context: &context,
                ruler: selectedRuler,
                isSelected: true,
                viewModel: viewModel,
                transform: tf
            )
        }

        // 5. Click-to-Place Live Preview (3-Point Angle, 2-Point Ruler, or Polygon)
        if viewModel.isPlacing {
            drawPlacementPreview(context: &context, viewModel: viewModel, transform: tf)
        }

        // 5b. Magnetic Corner / Edge Lock Reticle
        if let snap = viewModel.activeMagneticSnap {
            drawMagneticSnapIndicator(context: &context, snap: snap, transform: tf)
        }

        // 6. Precision Pixel Magnifier Loupe
        if let imagePt = viewModel.loupeTargetImagePoint,
           let anchorPt = viewModel.loupeAnchorViewPoint {
            let accentColor: Color = viewModel.selectedMeasurement?.color.swiftUIColor
                ?? viewModel.selectedRuler?.color.swiftUIColor
                ?? viewModel.selectedPolygon?.color.swiftUIColor
                ?? .cyan
            drawMagnifierLoupe(
                context: &context,
                canvasSize: size,
                cgImage: cgImage,
                targetImagePoint: imagePt,
                anchorViewPoint: anchorPt,
                ringColor: accentColor,
                liveReading: viewModel.loupeLiveReadingText,
                magneticSnapKind: viewModel.activeMagneticSnap?.kind
            )
        }
    }

    // MARK: - Background & Guides

    private static func drawWorkbenchBackground(context: inout GraphicsContext, size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)
        context.fill(Path(rect), with: .color(Color(red: 0.11, green: 0.12, blue: 0.14)))

        // Subtle drafting dot grid
        let spacing: CGFloat = 24
        var dots = Path()
        for x in stride(from: spacing, to: size.width, by: spacing) {
            for y in stride(from: spacing, to: size.height, by: spacing) {
                dots.addRect(CGRect(x: x - 0.5, y: y - 0.5, width: 1.0, height: 1.0))
            }
        }
        context.fill(dots, with: .color(.white.opacity(0.06)))
    }

    private static func drawReferenceGrid(context: inout GraphicsContext, imageRect: CGRect) {
        let divisions = 8
        let stepX = imageRect.width / CGFloat(divisions)
        let stepY = imageRect.height / CGFloat(divisions)
        var grid = Path()
        for i in 1..<divisions {
            let x = imageRect.minX + CGFloat(i) * stepX
            grid.move(to: CGPoint(x: x, y: imageRect.minY))
            grid.addLine(to: CGPoint(x: x, y: imageRect.maxY))
            let y = imageRect.minY + CGFloat(i) * stepY
            grid.move(to: CGPoint(x: imageRect.minX, y: y))
            grid.addLine(to: CGPoint(x: imageRect.maxX, y: y))
        }
        context.stroke(grid, with: .color(.black.opacity(0.28)), lineWidth: 1.6)
        context.stroke(grid, with: .color(.white.opacity(0.28)), lineWidth: 0.75)
    }

    private static func drawHorizonLine(
        context: inout GraphicsContext,
        imageRect: CGRect,
        selectedVertexView: CGPoint?
    ) {
        let y = selectedVertexView?.y ?? imageRect.midY
        var line = Path()
        line.move(to: CGPoint(x: imageRect.minX, y: y))
        line.addLine(to: CGPoint(x: imageRect.maxX, y: y))
        context.stroke(
            line,
            with: .color(.black.opacity(0.45)),
            style: StrokeStyle(lineWidth: 2.2, dash: [6, 5])
        )
        context.stroke(
            line,
            with: .color(Color.yellow.opacity(0.85)),
            style: StrokeStyle(lineWidth: 1.0, dash: [6, 5])
        )
    }

    // MARK: - Optical Protractor Dial

    private static func drawProtractorDial(
        context: inout GraphicsContext,
        measurement: AngleMeasurement,
        appearance: ProtractorAppearance,
        transform: ViewportTransform,
        hoveredHandle: MeasurementHandle?
    ) {
        let v = transform.imageToView(measurement.vertex)
        let radius = appearance.dialRadius
        let innerCutout = radius * 0.23
        let baseline = measurement.effectiveBaselineRadians
        let isFull = (appearance.dialStyle == .fullCircle360) || measurement.showReflex
        let dir = AngleMath.semicircleDirection(measurement: measurement)
        let op = appearance.opacity
        let accent = measurement.color.swiftUIColor

        // 1. Translucent frosted glass dial body with center sight cutout
        var bodyPath = Path()
        if isFull {
            bodyPath.addArc(center: v, radius: radius, startAngle: .radians(0), endAngle: .radians(.pi * 2), clockwise: false)
            bodyPath.addArc(center: v, radius: innerCutout, startAngle: .radians(.pi * 2), endAngle: .radians(0), clockwise: true)
            bodyPath.closeSubpath()
        } else {
            let startA = Angle.radians(baseline)
            let endA = Angle.radians(baseline + dir * .pi)
            let cw = dir < 0
            bodyPath.addArc(center: v, radius: radius, startAngle: startA, endAngle: endA, clockwise: cw)
            bodyPath.addArc(center: v, radius: innerCutout, startAngle: endA, endAngle: startA, clockwise: !cw)
            bodyPath.closeSubpath()
        }
        context.fill(bodyPath, with: .color(Color(red: 0.05, green: 0.07, blue: 0.11).opacity(0.22 * op)), style: FillStyle(eoFill: true))

        // Subtle inner graduation track band
        let innerTrackR = radius * 0.76
        var trackArc = Path()
        if isFull {
            trackArc.addArc(center: v, radius: innerTrackR, startAngle: .radians(0), endAngle: .radians(.pi * 2), clockwise: false)
        } else {
            trackArc.addArc(
                center: v,
                radius: innerTrackR,
                startAngle: .radians(baseline),
                endAngle: .radians(baseline + dir * .pi),
                clockwise: dir < 0
            )
        }
        context.stroke(trackArc, with: .color(.white.opacity(0.12 * op)), lineWidth: 0.75)

        // Outer metallic bezel rim
        var outerPath = Path()
        if isFull {
            outerPath.addArc(center: v, radius: radius, startAngle: .radians(0), endAngle: .radians(.pi * 2), clockwise: false)
        } else {
            outerPath.addArc(
                center: v,
                radius: radius,
                startAngle: .radians(baseline),
                endAngle: .radians(baseline + dir * .pi),
                clockwise: dir < 0
            )
            outerPath.closeSubpath()
        }
        context.stroke(outerPath, with: .color(.black.opacity(0.35 * op)), lineWidth: 2.0)
        context.stroke(outerPath, with: .color(.white.opacity(0.60 * op)), lineWidth: 1.0)

        // Inner sight ring
        var sightRing = Path()
        sightRing.addArc(center: v, radius: innerCutout, startAngle: .radians(0), endAngle: .radians(.pi * 2), clockwise: false)
        context.stroke(sightRing, with: .color(.white.opacity(0.28 * op)), lineWidth: 0.9)

        // 0°–180° baseline axis + 90° center meridian
        var axisPath = Path()
        let p0 = AngleMath.point(from: v, angle: baseline, distance: radius)
        let p180 = AngleMath.point(from: v, angle: baseline + .pi, distance: radius)
        axisPath.move(to: p180)
        axisPath.addLine(to: p0)
        if !isFull {
            let p90 = AngleMath.point(from: v, angle: baseline + dir * .pi * 0.5, distance: radius)
            axisPath.move(to: AngleMath.point(from: v, angle: baseline + dir * .pi * 0.5, distance: innerCutout))
            axisPath.addLine(to: p90)
        } else {
            let p90a = AngleMath.point(from: v, angle: baseline + .pi * 0.5, distance: radius)
            let p90b = AngleMath.point(from: v, angle: baseline - .pi * 0.5, distance: radius)
            axisPath.move(to: p90a)
            axisPath.addLine(to: p90b)
        }
        context.stroke(axisPath, with: .color(accent.opacity(0.45 * op)), style: StrokeStyle(lineWidth: 1.0, dash: [4, 4]))

        // 2. Crisp Degree Ticks & Numbers
        var fineTicks = Path()
        var midTicks = Path()
        var majorTicks = Path()
        let maxDeg = isFull ? 359 : 180

        for deg in 0...maxDeg {
            let radOffset = Double(deg) * .pi / 180.0
            let angle = isFull ? (baseline - radOffset) : (baseline + dir * radOffset)
            let isMajor = deg % 10 == 0
            let isMid = deg % 5 == 0
            let tickLen: CGFloat = isMajor ? 14 : (isMid ? 9 : 4.5)

            let outerPt = AngleMath.point(from: v, angle: angle, distance: radius)
            let innerPt = AngleMath.point(from: v, angle: angle, distance: radius - tickLen)

            if isMajor {
                majorTicks.move(to: outerPt)
                majorTicks.addLine(to: innerPt)
            } else if isMid {
                midTicks.move(to: outerPt)
                midTicks.addLine(to: innerPt)
            } else {
                fineTicks.move(to: outerPt)
                fineTicks.addLine(to: innerPt)
            }

            if appearance.showDegreeNumbers && isMajor {
                let outerStep = isFull ? (radius < 140 ? 30 : 20) : (radius < 140 ? 30 : 10)
                if deg % outerStep == 0 {
                    let labelR = radius - 22
                    let labelPt = AngleMath.point(from: v, angle: angle, distance: labelR)
                    let text = Text("\(deg)")
                        .font(.system(size: radius < 130 ? 8.5 : 9.0, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.88 * op))
                    context.draw(text, at: labelPt, anchor: .center)

                    // Inner complementary scale (180 -> 0) on semicircle protractor
                    if !isFull && appearance.showDualScale && radius >= 125 && deg > 0 && deg < 180 && deg % 20 == 0 {
                        let compDeg = 180 - deg
                        let innerLabelR = radius - 40
                        let innerPt = AngleMath.point(from: v, angle: angle, distance: innerLabelR)
                        let compText = Text("\(compDeg)")
                            .font(.system(size: 8.0, weight: .medium, design: .monospaced))
                            .foregroundStyle(accent.opacity(0.75 * op))
                        context.draw(compText, at: innerPt, anchor: .center)
                    }
                }
            }
        }

        context.stroke(fineTicks, with: .color(.white.opacity(0.32 * op)), lineWidth: 0.7)
        context.stroke(midTicks, with: .color(.white.opacity(0.64 * op)), lineWidth: 1.0)
        context.stroke(majorTicks, with: .color(.white.opacity(0.92 * op)), lineWidth: 1.35)

        // 3. Rotation Handle (shown when baselineMode == .custom)
        if measurement.baselineMode == .custom {
            let rotPt = AngleMath.rotationHandleInView(
                measurement: measurement,
                transform: transform,
                dialRadius: radius
            )
            var stem = Path()
            stem.move(to: p0)
            stem.addLine(to: rotPt)
            context.stroke(stem, with: .color(accent.opacity(0.8)), lineWidth: 1.5)

            let isHovered = hoveredHandle == .rotationHandle
            let r: CGFloat = isHovered ? 9.5 : 8.0
            let circle = Path(ellipseIn: CGRect(x: rotPt.x - r, y: rotPt.y - r, width: r * 2, height: r * 2))
            context.fill(circle, with: .color(Color(red: 0.08, green: 0.10, blue: 0.14)))
            context.stroke(circle, with: .color(accent), lineWidth: 2.0)

            let icon = Text("↻")
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.white)
            context.draw(icon, at: rotPt, anchor: .center)
        }
    }

    // MARK: - Angle Measurement Rays, Arc, Handles & Readout Badge

    private static func drawMeasurement(
        context: inout GraphicsContext,
        measurement: AngleMeasurement,
        isSelected: Bool,
        viewModel: AppViewModel,
        transform: ViewportTransform
    ) {
        let v = transform.imageToView(measurement.vertex)
        let a = transform.imageToView(measurement.pointA)
        let b = transform.imageToView(measurement.pointB)
        let accent = measurement.color.swiftUIColor
        let appearance = viewModel.appearance

        let rayALenView = AngleMath.distance(v, a)
        let rayBLenView = AngleMath.distance(v, b)
        let arcRadius = min(max(min(rayALenView, rayBLenView) * 0.44, 34), appearance.dialRadius * 0.62)

        let startA = measurement.rayAAngleRadians
        let sweep = measurement.displayedSweepRadians
        let endA = startA + sweep
        let cw = sweep < 0

        let isRightAngle = !measurement.showReflex && abs(measurement.interiorAngleDegrees - 90.0) < 0.18

        // 1. Shaded angle sector wedge (or crisp architectural right-angle square at 90°)
        if isRightAngle {
            let sqSize = min(arcRadius * 0.56, 30)
            let pA = AngleMath.point(from: v, angle: startA, distance: sqSize)
            let pB = AngleMath.point(from: v, angle: endA, distance: sqSize)
            let corner = CGPoint(x: pA.x + (pB.x - v.x), y: pA.y + (pB.y - v.y))

            var sqFill = Path()
            sqFill.move(to: v)
            sqFill.addLine(to: pA)
            sqFill.addLine(to: corner)
            sqFill.addLine(to: pB)
            sqFill.closeSubpath()
            context.fill(sqFill, with: .color(accent.opacity(isSelected ? 0.28 : 0.16)))

            var sqStroke = Path()
            sqStroke.move(to: pA)
            sqStroke.addLine(to: corner)
            sqStroke.addLine(to: pB)
            context.stroke(sqStroke, with: .color(.black.opacity(0.45)), lineWidth: isSelected ? 3.8 : 2.8)
            context.stroke(sqStroke, with: .color(accent.opacity(isSelected ? 0.98 : 0.80)), lineWidth: isSelected ? 2.2 : 1.6)
        } else {
            var wedge = Path()
            wedge.move(to: v)
            wedge.addArc(center: v, radius: arcRadius, startAngle: .radians(startA), endAngle: .radians(endA), clockwise: cw)
            wedge.closeSubpath()
            context.fill(wedge, with: .color(accent.opacity(isSelected ? 0.22 : 0.12)))

            // Crisp highlighted arc rim
            var arc = Path()
            arc.addArc(center: v, radius: arcRadius, startAngle: .radians(startA), endAngle: .radians(endA), clockwise: cw)
            context.stroke(arc, with: .color(.black.opacity(0.45)), lineWidth: isSelected ? 3.8 : 2.8)
            context.stroke(arc, with: .color(accent.opacity(isSelected ? 0.98 : 0.78)), lineWidth: isSelected ? 2.2 : 1.6)
        }

        // 2. Dashed ray extensions across protractor rim for exact tick verification
        if isSelected && appearance.showRayExtensions && appearance.dialStyle != .minimalArc {
            let extLen = appearance.dialRadius + 14
            var ext = Path()
            if rayALenView < extLen {
                ext.move(to: a)
                ext.addLine(to: AngleMath.point(from: v, angle: measurement.rayAAngleRadians, distance: extLen))
            }
            if rayBLenView < extLen {
                ext.move(to: b)
                ext.addLine(to: AngleMath.point(from: v, angle: measurement.rayBAngleRadians, distance: extLen))
            }
            context.stroke(ext, with: .color(accent.opacity(0.50)), style: StrokeStyle(lineWidth: 1.1, dash: [4, 4]))
        }

        // 3. Dual-contrast measurement rays (dark halo + vibrant accent line)
        var rays = Path()
        rays.move(to: v)
        rays.addLine(to: a)
        rays.move(to: v)
        rays.addLine(to: b)

        context.stroke(
            rays,
            with: .color(.black.opacity(0.60)),
            style: StrokeStyle(lineWidth: isSelected ? 4.4 : 3.2, lineCap: .round)
        )
        context.stroke(
            rays,
            with: .color(accent.opacity(isSelected ? 1.0 : 0.82)),
            style: StrokeStyle(lineWidth: isSelected ? 2.2 : 1.6, lineCap: .round)
        )

        // 4. Interactive Handles
        let hoveredHandle: MeasurementHandle? = {
            if case .angle(let id, let h) = viewModel.hoverTarget, id == measurement.id { return h }
            return nil
        }()
        let selectedHandle: MeasurementHandle? = isSelected ? viewModel.selectedAngleHandle : nil

        // Vertex hollow precision reticle (never obscures the corner pixel!)
        drawVertexReticle(
            context: &context,
            at: v,
            color: accent,
            isSelected: isSelected,
            isHighlighted: hoveredHandle == .vertex || selectedHandle == .vertex,
            isLocked: measurement.isLocked
        )

        // Ray A & Ray B endpoint handles
        drawEndpointHandle(
            context: &context,
            at: a,
            label: "A",
            color: accent,
            isSelected: isSelected,
            isHighlighted: hoveredHandle == .pointA || selectedHandle == .pointA,
            isLocked: measurement.isLocked
        )
        drawEndpointHandle(
            context: &context,
            at: b,
            label: "B",
            color: accent,
            isSelected: isSelected,
            isHighlighted: hoveredHandle == .pointB || selectedHandle == .pointB,
            isLocked: measurement.isLocked
        )

        // 5. Floating Glassmorphic Readout Pill along the arc bisector
        let bisector = AngleMath.bisectorAngleRadians(measurement: measurement)
        let badgeDist = arcRadius + 28
        let badgeCenter = AngleMath.point(from: v, angle: bisector, distance: badgeDist)
        let formatted = AngleMath.format(
            degrees: measurement.displayedAngleDegrees,
            unit: appearance.unit,
            decimalPlaces: appearance.decimalPlaces
        )
        let pillLabel = isSelected ? formatted : (measurement.name.isEmpty ? formatted : "\(measurement.name) · \(formatted)")
        drawReadoutPill(
            context: &context,
            text: pillLabel,
            center: badgeCenter,
            accent: accent,
            isSelected: isSelected
        )
    }

    private static func drawVertexReticle(
        context: inout GraphicsContext,
        at point: CGPoint,
        color: Color,
        isSelected: Bool,
        isHighlighted: Bool,
        isLocked: Bool
    ) {
        let r: CGFloat = isHighlighted ? 11 : (isSelected ? 9 : 6.5)
        let ring = Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2))
        context.stroke(ring, with: .color(.black.opacity(0.65)), lineWidth: 3.4)
        context.stroke(ring, with: .color(isLocked ? .gray : color), lineWidth: isHighlighted ? 2.2 : 1.7)

        // Precision gap crosshair (open center so exact pixel stays visible)
        let gap: CGFloat = 3.5
        let arm: CGFloat = r + 4.5
        var cross = Path()
        cross.move(to: CGPoint(x: point.x - arm, y: point.y))
        cross.addLine(to: CGPoint(x: point.x - gap, y: point.y))
        cross.move(to: CGPoint(x: point.x + gap, y: point.y))
        cross.addLine(to: CGPoint(x: point.x + arm, y: point.y))
        cross.move(to: CGPoint(x: point.x, y: point.y - arm))
        cross.addLine(to: CGPoint(x: point.x, y: point.y - gap))
        cross.move(to: CGPoint(x: point.x, y: point.y + gap))
        cross.addLine(to: CGPoint(x: point.x, y: point.y + arm))
        context.stroke(cross, with: .color(.black.opacity(0.6)), lineWidth: 2.2)
        context.stroke(cross, with: .color(.white.opacity(0.95)), lineWidth: 1.0)
    }

    private static func drawEndpointHandle(
        context: inout GraphicsContext,
        at point: CGPoint,
        label: String,
        color: Color,
        isSelected: Bool,
        isHighlighted: Bool,
        isLocked: Bool
    ) {
        let r: CGFloat = isHighlighted ? 9.5 : (isSelected ? 7.5 : 5.5)
        let circle = Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2))

        if isHighlighted {
            let glow = Path(ellipseIn: CGRect(x: point.x - r - 4, y: point.y - r - 4, width: (r + 4) * 2, height: (r + 4) * 2))
            context.fill(glow, with: .color(color.opacity(0.28)))
        }

        context.fill(circle, with: .color(Color(red: 0.08, green: 0.10, blue: 0.14).opacity(0.92)))
        context.stroke(circle, with: .color(.black.opacity(0.6)), lineWidth: 3.2)
        context.stroke(circle, with: .color(isLocked ? .gray : color), lineWidth: 2.0)

        if isSelected {
            let txt = Text(label)
                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            context.draw(txt, at: point, anchor: .center)
        }
    }

    private static func drawReadoutPill(
        context: inout GraphicsContext,
        text: String,
        center: CGPoint,
        accent: Color,
        isSelected: Bool
    ) {
        let styled = Text(text)
            .font(.system(size: isSelected ? 12.5 : 11.0, weight: .semibold, design: .monospaced))
            .foregroundStyle(.white)
        let resolved = context.resolve(styled)
        let sz = resolved.measure(in: CGSize(width: 260, height: 40))
        let padX: CGFloat = 9
        let padY: CGFloat = 4
        let rect = CGRect(
            x: center.x - sz.width * 0.5 - padX,
            y: center.y - sz.height * 0.5 - padY,
            width: sz.width + padX * 2,
            height: sz.height + padY * 2
        )
        let pill = Path(roundedRect: rect, cornerRadius: rect.height * 0.5)
        context.fill(pill, with: .color(Color(red: 0.07, green: 0.09, blue: 0.13).opacity(isSelected ? 0.92 : 0.78)))
        context.stroke(pill, with: .color(accent.opacity(isSelected ? 0.95 : 0.55)), lineWidth: isSelected ? 1.4 : 1.0)
        context.draw(resolved, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
    }

    // MARK: - Optical Straightedge Ruler & CAD Dimension Line

    private static func drawRuler(
        context: inout GraphicsContext,
        ruler: RulerMeasurement,
        isSelected: Bool,
        viewModel: AppViewModel,
        transform: ViewportTransform
    ) {
        let s = transform.imageToView(ruler.start)
        let e = transform.imageToView(ruler.end)
        let viewLen = AngleMath.distance(s, e)
        let accent = ruler.color.swiftUIColor
        let appearance = viewModel.appearance
        let op = appearance.opacity

        // Unit direction & normal perpendicular to start -> end
        let ux: CGFloat = viewLen > 1e-4 ? (e.x - s.x) / viewLen : 1
        let uy: CGFloat = viewLen > 1e-4 ? (e.y - s.y) / viewLen : 0
        let side: CGFloat = ruler.flipSide ? -1.0 : 1.0
        let nx = -uy * side
        let ny = ux * side
        let bandW = appearance.rulerBandWidth

        // 1. Optional ΔX / ΔY right-triangle component legs
        if ruler.showDeltaComponents && viewLen > 12 {
            let corner = CGPoint(x: e.x, y: s.y)
            var legs = Path()
            legs.move(to: s)
            legs.addLine(to: corner)
            legs.addLine(to: e)
            context.stroke(legs, with: .color(.black.opacity(0.45)), style: StrokeStyle(lineWidth: 2.2, dash: [5, 4]))
            context.stroke(legs, with: .color(accent.opacity(0.68)), style: StrokeStyle(lineWidth: 1.1, dash: [5, 4]))

            let dxStr = "ΔX " + RulerMath.format(
                pixels: abs(ruler.deltaX),
                unit: appearance.lengthUnit,
                calibration: appearance.calibration,
                decimalPlaces: appearance.lengthDecimalPlaces
            )
            let dyStr = "ΔY " + RulerMath.format(
                pixels: abs(ruler.deltaY),
                unit: appearance.lengthUnit,
                calibration: appearance.calibration,
                decimalPlaces: appearance.lengthDecimalPlaces
            )
            if abs(e.x - s.x) > 48 {
                let yShift: CGFloat = (e.y >= s.y) ? -12 : 12
                drawMiniComponentTag(context: &context, text: dxStr, center: CGPoint(x: (s.x + e.x) * 0.5, y: s.y + yShift), accent: accent)
            }
            if abs(e.y - s.y) > 36 {
                let xShift: CGFloat = (e.x >= s.x) ? 38 : -38
                drawMiniComponentTag(context: &context, text: dyStr, center: CGPoint(x: e.x + xShift, y: (s.y + e.y) * 0.5), accent: accent)
            }
        }

        // 2. Translucent Optical-Glass Straightedge Body (ONLY on selected ruler when Drafting Rule is enabled)
        if isSelected && appearance.rulerStyle == .draftingRule && viewLen > 6 {
            let p0 = s
            let p1 = e
            let p2 = CGPoint(x: e.x + nx * bandW, y: e.y + ny * bandW)
            let p3 = CGPoint(x: s.x + nx * bandW, y: s.y + ny * bandW)

            var body = Path()
            body.move(to: p0)
            body.addLine(to: p1)
            body.addLine(to: p2)
            body.addLine(to: p3)
            body.closeSubpath()

            context.fill(body, with: .color(Color(red: 0.05, green: 0.07, blue: 0.11).opacity(0.32 * op)))
            context.stroke(body, with: .color(.black.opacity(0.34 * op)), lineWidth: 1.6)
            context.stroke(body, with: .color(.white.opacity(0.55 * op)), lineWidth: 0.9)

            // Graduated scale ticks along the measuring edge
            let totalUnits = RulerMath.convert(
                pixels: ruler.pixelLength,
                to: appearance.lengthUnit,
                calibration: appearance.calibration
            )
            let (majorStep, subs) = RulerMath.tickSpacing(
                totalLengthInUnits: totalUnits,
                viewPixelLength: viewLen,
                unit: appearance.lengthUnit
            )
            let minorStep = majorStep / Double(max(1, subs))
            let totalSteps = min(Int(floor(totalUnits / max(minorStep, 1e-9))), 800)

            var minorTicks = Path()
            var midTicks = Path()
            var majorTicks = Path()

            for i in 0...totalSteps {
                let val = Double(i) * minorStep
                let frac = CGFloat(val / max(totalUnits, 1e-9))
                if frac > 1.0001 { break }
                let dist = frac * viewLen
                let isMajor = (i % subs == 0)
                let isHalf = (subs % 2 == 0) && (i % (subs / 2) == 0)
                let tickH = bandW * (isMajor ? 0.42 : (isHalf ? 0.28 : 0.16))

                let base = CGPoint(x: s.x + ux * dist, y: s.y + uy * dist)
                let tip = CGPoint(x: base.x + nx * tickH, y: base.y + ny * tickH)
                if isMajor {
                    majorTicks.move(to: base)
                    majorTicks.addLine(to: tip)
                } else if isHalf {
                    midTicks.move(to: base)
                    midTicks.addLine(to: tip)
                } else {
                    minorTicks.move(to: base)
                    minorTicks.addLine(to: tip)
                }

                if isSelected && isMajor && dist < viewLen - 16 {
                    let lblPt = CGPoint(x: base.x + nx * (bandW * 0.68), y: base.y + ny * (bandW * 0.68))
                    let tickLabel = Text(RulerMath.formatTickNumber(val))
                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.90 * op))
                    context.draw(tickLabel, at: lblPt, anchor: .center)
                }
            }

            context.stroke(minorTicks, with: .color(.white.opacity(0.32 * op)), lineWidth: 0.7)
            context.stroke(midTicks, with: .color(.white.opacity(0.60 * op)), lineWidth: 0.95)
            context.stroke(majorTicks, with: .color(.white.opacity(0.92 * op)), lineWidth: 1.25)
        } else if viewLen > 6 {
            // CAD Dimension Line perpendicular witness end-caps + arrowheads
            let capH: CGFloat = isSelected ? 12 : 9
            var caps = Path()
            for pt in [s, e] {
                caps.move(to: CGPoint(x: pt.x - nx * capH, y: pt.y - ny * capH))
                caps.addLine(to: CGPoint(x: pt.x + nx * capH, y: pt.y + ny * capH))
            }
            context.stroke(caps, with: .color(.black.opacity(0.55)), lineWidth: 3.2)
            context.stroke(caps, with: .color(accent.opacity(isSelected ? 0.96 : 0.78)), lineWidth: 1.6)

            if viewLen > 34 {
                let arrowLen: CGFloat = 9
                let arrowHalfW: CGFloat = 4
                var arrows = Path()
                // Start arrow pointing toward start
                arrows.move(to: CGPoint(x: s.x + ux * arrowLen + nx * arrowHalfW, y: s.y + uy * arrowLen + ny * arrowHalfW))
                arrows.addLine(to: s)
                arrows.addLine(to: CGPoint(x: s.x + ux * arrowLen - nx * arrowHalfW, y: s.y + uy * arrowLen - ny * arrowHalfW))
                // End arrow pointing toward end
                arrows.move(to: CGPoint(x: e.x - ux * arrowLen + nx * arrowHalfW, y: e.y - uy * arrowLen + ny * arrowHalfW))
                arrows.addLine(to: e)
                arrows.addLine(to: CGPoint(x: e.x - ux * arrowLen - nx * arrowHalfW, y: e.y - uy * arrowLen - ny * arrowHalfW))
                context.stroke(arrows, with: .color(accent), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            }
        }

        // 3. Dual-contrast primary measuring line
        var line = Path()
        line.move(to: s)
        line.addLine(to: e)
        context.stroke(line, with: .color(.black.opacity(0.60)), style: StrokeStyle(lineWidth: isSelected ? 4.2 : 3.0, lineCap: .round))
        context.stroke(line, with: .color(accent.opacity(isSelected ? 1.0 : 0.84)), style: StrokeStyle(lineWidth: isSelected ? 2.1 : 1.5, lineCap: .round))

        // 4. Interactive Endpoint Handles
        let hoveredHandle: RulerHandle? = {
            if case .ruler(let id, let h) = viewModel.hoverTarget, id == ruler.id { return h }
            return nil
        }()
        let selectedHandle: RulerHandle? = isSelected ? viewModel.selectedRulerHandle : nil

        drawEndpointHandle(
            context: &context,
            at: s,
            label: "1",
            color: accent,
            isSelected: isSelected,
            isHighlighted: hoveredHandle == .start || selectedHandle == .start,
            isLocked: ruler.isLocked
        )
        drawEndpointHandle(
            context: &context,
            at: e,
            label: "2",
            color: accent,
            isSelected: isSelected,
            isHighlighted: hoveredHandle == .end || selectedHandle == .end,
            isLocked: ruler.isLocked
        )

        // 5. Floating Glassmorphic Length Pill offset cleanly from the measuring line
        let mid = CGPoint(x: (s.x + e.x) * 0.5, y: (s.y + e.y) * 0.5)
        let pillOffset: CGFloat = appearance.rulerStyle == .draftingRule ? -22 : -18
        let badgeCenter = CGPoint(x: mid.x + nx * pillOffset, y: mid.y + ny * pillOffset)
        let formatted = RulerMath.format(
            pixels: ruler.pixelLength,
            unit: appearance.lengthUnit,
            calibration: appearance.calibration,
            decimalPlaces: appearance.lengthDecimalPlaces
        )
        let pillLabel = isSelected ? formatted : (ruler.name.isEmpty ? formatted : "\(ruler.name) · \(formatted)")
        drawReadoutPill(
            context: &context,
            text: pillLabel,
            center: badgeCenter,
            accent: accent,
            isSelected: isSelected
        )
    }

    private static func drawMiniComponentTag(
        context: inout GraphicsContext,
        text: String,
        center: CGPoint,
        accent: Color
    ) {
        let styled = Text(text)
            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
            .foregroundStyle(.white.opacity(0.92))
        let resolved = context.resolve(styled)
        let sz = resolved.measure(in: CGSize(width: 180, height: 24))
        let rect = CGRect(x: center.x - sz.width * 0.5 - 5, y: center.y - sz.height * 0.5 - 2, width: sz.width + 10, height: sz.height + 4)
        let pill = Path(roundedRect: rect, cornerRadius: 4)
        context.fill(pill, with: .color(Color(red: 0.07, green: 0.09, blue: 0.13).opacity(0.84)))
        context.stroke(pill, with: .color(accent.opacity(0.55)), lineWidth: 0.8)
        context.draw(resolved, at: center, anchor: .center)
    }

    // MARK: - Polygon / Area & Perimeter Overlay

    private static func drawPolygon(
        context: inout GraphicsContext,
        polygon: PolygonMeasurement,
        isSelected: Bool,
        viewModel: AppViewModel,
        transform: ViewportTransform
    ) {
        guard polygon.points.count >= 2 else { return }
        let viewPts = polygon.points.map { transform.imageToView($0) }
        let accent = polygon.color.swiftUIColor
        let appearance = viewModel.appearance

        var path = Path()
        path.move(to: viewPts[0])
        for pt in viewPts.dropFirst() {
            path.addLine(to: pt)
        }
        if polygon.isClosed && viewPts.count >= 3 {
            path.closeSubpath()
            context.fill(path, with: .color(accent.opacity(isSelected ? 0.22 : 0.12)))
        }

        // Dual-contrast polygon perimeter stroke
        context.stroke(path, with: .color(.black.opacity(0.55)), style: StrokeStyle(lineWidth: isSelected ? 4.0 : 3.0, lineCap: .round, lineJoin: .round))
        context.stroke(path, with: .color(accent.opacity(isSelected ? 0.98 : 0.78)), style: StrokeStyle(lineWidth: isSelected ? 2.1 : 1.5, lineCap: .round, lineJoin: .round))

        // Optional edge length mini-pills
        if polygon.showEdgeLengths && isSelected {
            let edgeCount = polygon.isClosed ? viewPts.count : (viewPts.count - 1)
            for i in 0..<edgeCount {
                let p0 = viewPts[i]
                let p1 = viewPts[(i + 1) % viewPts.count]
                let viewEdgeLen = AngleMath.distance(p0, p1)
                if viewEdgeLen > 52 {
                    let imgLen = Double(AngleMath.distance(polygon.points[i], polygon.points[(i + 1) % polygon.points.count]))
                    let txt = RulerMath.format(
                        pixels: imgLen,
                        unit: appearance.lengthUnit,
                        calibration: appearance.calibration,
                        decimalPlaces: appearance.lengthDecimalPlaces
                    )
                    let mid = CGPoint(x: (p0.x + p1.x) * 0.5, y: (p0.y + p1.y) * 0.5)
                    drawMiniComponentTag(context: &context, text: txt, center: mid, accent: accent)
                }
            }
        }

        // Interactive vertex handles
        let hoveredHandle: PolygonHandle? = {
            if case .polygon(let id, let h) = viewModel.hoverTarget, id == polygon.id { return h }
            return nil
        }()
        let selectedHandle: PolygonHandle? = isSelected ? viewModel.selectedPolygonHandle : nil

        for (idx, vp) in viewPts.enumerated() {
            let isHL = hoveredHandle == .vertex(idx) || selectedHandle == .vertex(idx)
            drawEndpointHandle(
                context: &context,
                at: vp,
                label: "\(idx + 1)",
                color: accent,
                isSelected: isSelected,
                isHighlighted: isHL,
                isLocked: polygon.isLocked
            )
        }

        // Centroid Area / Perimeter pill badge
        let centroidView = transform.imageToView(polygon.centroid)
        let primary = polygon.isClosed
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
        let badgeLabel = isSelected ? primary : (polygon.name.isEmpty ? primary : "\(polygon.name) · \(primary)")
        drawReadoutPill(context: &context, text: badgeLabel, center: centroidView, accent: accent, isSelected: isSelected)
    }

    // MARK: - Magnetic Corner / Edge Lock Reticle

    private static func drawMagneticSnapIndicator(
        context: inout GraphicsContext,
        snap: MagneticSnapResult,
        transform: ViewportTransform
    ) {
        let vp = transform.imageToView(snap.point)
        let color: Color = snap.kind == .corner ? Color.yellow : Color.mint
        let r: CGFloat = snap.kind == .corner ? 10.5 : 8.5

        if snap.kind == .corner {
            // Crisp diamond reticle for corner lock
            var diamond = Path()
            diamond.move(to: CGPoint(x: vp.x, y: vp.y - r))
            diamond.addLine(to: CGPoint(x: vp.x + r, y: vp.y))
            diamond.addLine(to: CGPoint(x: vp.x, y: vp.y + r))
            diamond.addLine(to: CGPoint(x: vp.x - r, y: vp.y))
            diamond.closeSubpath()
            context.stroke(diamond, with: .color(.black.opacity(0.65)), lineWidth: 3.0)
            context.stroke(diamond, with: .color(color), lineWidth: 1.6)
        } else {
            // Crisp circle ring for edge lock
            let ring = Path(ellipseIn: CGRect(x: vp.x - r, y: vp.y - r, width: r * 2, height: r * 2))
            context.stroke(ring, with: .color(.black.opacity(0.65)), lineWidth: 2.8)
            context.stroke(ring, with: .color(color), lineWidth: 1.4)
        }
    }

    // MARK: - Click-to-Place Preview (3-Point Angle, 2-Point Ruler & Polygon)

    private static func drawPlacementPreview(
        context: inout GraphicsContext,
        viewModel: AppViewModel,
        transform: ViewportTransform
    ) {
        let pts = viewModel.placementPoints
        let effectiveHoverImg: CGPoint? = {
            if let snap = viewModel.activeMagneticSnap { return snap.point }
            if let hover = viewModel.hoverViewPoint { return transform.viewToImage(hover) }
            return nil
        }()
        let effectiveHoverView: CGPoint? = effectiveHoverImg.map { transform.imageToView($0) }

        if viewModel.placementMode == .polygonMultiPoint {
            let accent = Color.mint
            let viewPts = pts.map { transform.imageToView($0) }
            if !viewPts.isEmpty {
                var path = Path()
                path.move(to: viewPts[0])
                for pt in viewPts.dropFirst() {
                    path.addLine(to: pt)
                }
                if let hover = effectiveHoverView {
                    path.addLine(to: hover)
                    if viewPts.count >= 2 {
                        var closeFill = path
                        closeFill.closeSubpath()
                        context.fill(closeFill, with: .color(accent.opacity(0.14)))
                    }
                }
                context.stroke(path, with: .color(.black.opacity(0.55)), style: StrokeStyle(lineWidth: 3.4, lineCap: .round, lineJoin: .round))
                context.stroke(path, with: .color(accent), style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round, dash: [6, 4]))

                // Highlight closing ring on vertex 1 when ready to close
                if viewPts.count >= 3, let hover = effectiveHoverView, AngleMath.distance(hover, viewPts[0]) <= 18 {
                    let closeRing = Path(ellipseIn: CGRect(x: viewPts[0].x - 14, y: viewPts[0].y - 14, width: 28, height: 28))
                    context.stroke(closeRing, with: .color(.yellow), lineWidth: 2.0)
                }

                for (idx, vp) in viewPts.enumerated() {
                    drawEndpointHandle(context: &context, at: vp, label: "\(idx + 1)", color: accent, isSelected: true, isHighlighted: idx == 0 && viewPts.count >= 3, isLocked: false)
                }

                if let hoverImg = effectiveHoverImg, pts.count >= 2 {
                    let previewPoly = PolygonMeasurement(points: pts + [hoverImg], isClosed: true, color: .emerald)
                    let areaStr = PolygonMath.formatArea(
                        pixelArea: previewPoly.pixelArea,
                        unit: viewModel.appearance.lengthUnit,
                        calibration: viewModel.appearance.calibration,
                        decimalPlaces: viewModel.appearance.lengthDecimalPlaces
                    )
                    drawReadoutPill(context: &context, text: areaStr, center: transform.imageToView(previewPoly.centroid), accent: accent, isSelected: true)
                }
            }
            return
        }

        if viewModel.placementMode == .rulerTwoPoint {
            let accent = Color.orange
            if let firstImg = pts.first {
                let s = transform.imageToView(firstImg)
                drawEndpointHandle(context: &context, at: s, label: "1", color: accent, isSelected: true, isHighlighted: true, isLocked: false)
                if let hover = effectiveHoverView, let hoverImg = effectiveHoverImg {
                    let preview = RulerMeasurement(name: "", start: firstImg, end: hoverImg, color: .amber)
                    var line = Path()
                    line.move(to: s)
                    line.addLine(to: hover)
                    context.stroke(line, with: .color(.black.opacity(0.55)), style: StrokeStyle(lineWidth: 3.6, lineCap: .round))
                    context.stroke(line, with: .color(accent), style: StrokeStyle(lineWidth: 2.0, lineCap: .round, dash: [6, 4]))

                    let lenText = RulerMath.format(
                        pixels: preview.pixelLength,
                        unit: viewModel.appearance.lengthUnit,
                        calibration: viewModel.appearance.calibration,
                        decimalPlaces: viewModel.appearance.lengthDecimalPlaces
                    )
                    let mid = CGPoint(x: (s.x + hover.x) * 0.5, y: (s.y + hover.y) * 0.5 - 20)
                    drawReadoutPill(context: &context, text: lenText, center: mid, accent: accent, isSelected: true)
                }
            }
            return
        }

        // 3-Point Angle Preview
        let accent = Color.cyan
        for (idx, imgPt) in pts.enumerated() {
            let vp = transform.imageToView(imgPt)
            if idx == 0 {
                drawVertexReticle(context: &context, at: vp, color: accent, isSelected: true, isHighlighted: true, isLocked: false)
            } else {
                drawEndpointHandle(context: &context, at: vp, label: "A", color: accent, isSelected: true, isHighlighted: false, isLocked: false)
            }
        }

        guard let hover = effectiveHoverView, let hoverImg = effectiveHoverImg else { return }

        if pts.count == 1 {
            let v = transform.imageToView(pts[0])
            var line = Path()
            line.move(to: v)
            line.addLine(to: hover)
            context.stroke(line, with: .color(accent), style: StrokeStyle(lineWidth: 2.0, dash: [6, 4]))
        } else if pts.count == 2 {
            let v = transform.imageToView(pts[0])
            let a = transform.imageToView(pts[1])
            let preview = AngleMeasurement(
                name: "",
                vertex: pts[0],
                pointA: pts[1],
                pointB: hoverImg,
                color: .cyan
            )

            var rays = Path()
            rays.move(to: v)
            rays.addLine(to: a)
            rays.move(to: v)
            rays.addLine(to: hover)
            context.stroke(rays, with: .color(accent), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))

            let arcR = min(max(min(AngleMath.distance(v, a), AngleMath.distance(v, hover)) * 0.42, 30), 110)
            let startA = preview.rayAAngleRadians
            let sweep = preview.displayedSweepRadians
            var arc = Path()
            arc.addArc(center: v, radius: arcR, startAngle: .radians(startA), endAngle: .radians(startA + sweep), clockwise: sweep < 0)
            context.stroke(arc, with: .color(accent), lineWidth: 2.0)

            let label = AngleMath.format(
                degrees: preview.displayedAngleDegrees,
                unit: viewModel.appearance.unit,
                decimalPlaces: viewModel.appearance.decimalPlaces
            )
            let bisector = AngleMath.bisectorAngleRadians(measurement: preview)
            drawReadoutPill(
                context: &context,
                text: label,
                center: AngleMath.point(from: v, angle: bisector, distance: arcR + 28),
                accent: accent,
                isSelected: true
            )
        }
    }

    // MARK: - Precision Pixel Magnifier Loupe (Pixel Grid + Live Reading + Magnet Badge)

    private static func drawMagnifierLoupe(
        context: inout GraphicsContext,
        canvasSize: CGSize,
        cgImage: CGImage,
        targetImagePoint: CGPoint,
        anchorViewPoint: CGPoint,
        ringColor: Color,
        liveReading: String?,
        magneticSnapKind: MagneticFeatureKind?
    ) {
        let loupeDiameter: CGFloat = 152
        let loupeRadius = loupeDiameter * 0.5
        let offsetDist: CGFloat = 102

        var cx = anchorViewPoint.x + offsetDist
        var cy = anchorViewPoint.y - offsetDist
        if cx + loupeRadius + 16 > canvasSize.width {
            cx = anchorViewPoint.x - offsetDist
        }
        if cy - loupeRadius - 16 < 0 {
            cy = anchorViewPoint.y + offsetDist
        }
        cx = min(max(cx, loupeRadius + 12), canvasSize.width - loupeRadius - 12)
        cy = min(max(cy, loupeRadius + 12), canvasSize.height - loupeRadius - 12)

        let center = CGPoint(x: cx, y: cy)
        let loupeRect = CGRect(x: cx - loupeRadius, y: cy - loupeRadius, width: loupeDiameter, height: loupeDiameter)
        let circlePath = Path(ellipseIn: loupeRect)

        // Outer drop shadow
        context.drawLayer { layer in
            layer.addFilter(.shadow(color: .black.opacity(0.58), radius: 16, x: 0, y: 6))
            layer.fill(circlePath, with: .color(Color(red: 0.08, green: 0.09, blue: 0.12)))
        }

        // Crop magnified patch (30 image px across 152pt -> ~5x magnification)
        let patchSizePx: CGFloat = 30
        let halfPatch = patchSizePx * 0.5
        let srcRect = CGRect(
            x: targetImagePoint.x - halfPatch,
            y: targetImagePoint.y - halfPatch,
            width: patchSizePx,
            height: patchSizePx
        )

        var clipped = context
        clipped.clip(to: circlePath)
        clipped.fill(circlePath, with: .color(Color(red: 0.09, green: 0.10, blue: 0.13)))

        let scale = loupeDiameter / patchSizePx
        let imgBounds = CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height)
        let validCrop = srcRect.intersection(imgBounds)
        if !validCrop.isEmpty, let cropped = cgImage.cropping(to: validCrop.integral) {
            let destRect = CGRect(
                x: loupeRect.minX + (validCrop.integral.minX - srcRect.minX) * scale,
                y: loupeRect.minY + (validCrop.integral.minY - srcRect.minY) * scale,
                width: validCrop.integral.width * scale,
                height: validCrop.integral.height * scale
            )
            clipped.draw(Image(decorative: cropped, scale: 1.0), in: destRect)
        }

        // Subtle 1-pixel optical grid aligned to image pixel boundaries
        var pixelGrid = Path()
        let firstGridX = ceil(srcRect.minX)
        let firstGridY = ceil(srcRect.minY)
        for gx in stride(from: firstGridX, through: srcRect.maxX, by: 1.0) {
            let vx = loupeRect.minX + (gx - srcRect.minX) * scale
            pixelGrid.move(to: CGPoint(x: vx, y: loupeRect.minY))
            pixelGrid.addLine(to: CGPoint(x: vx, y: loupeRect.maxY))
        }
        for gy in stride(from: firstGridY, through: srcRect.maxY, by: 1.0) {
            let vy = loupeRect.minY + (gy - srcRect.minY) * scale
            pixelGrid.move(to: CGPoint(x: loupeRect.minX, y: vy))
            pixelGrid.addLine(to: CGPoint(x: loupeRect.maxX, y: vy))
        }
        clipped.stroke(pixelGrid, with: .color(.white.opacity(0.08)), lineWidth: 0.5)

        // Crisp center target crosshair inside loupe
        let reticleColor: Color = magneticSnapKind == .corner ? .yellow : (magneticSnapKind == .edge ? .mint : .cyan)
        var cross = Path()
        cross.move(to: CGPoint(x: loupeRect.minX, y: center.y))
        cross.addLine(to: CGPoint(x: center.x - 6, y: center.y))
        cross.move(to: CGPoint(x: center.x + 6, y: center.y))
        cross.addLine(to: CGPoint(x: loupeRect.maxX, y: center.y))
        cross.move(to: CGPoint(x: center.x, y: loupeRect.minY))
        cross.addLine(to: CGPoint(x: center.x, y: center.y - 6))
        cross.move(to: CGPoint(x: center.x, y: center.y + 6))
        cross.addLine(to: CGPoint(x: center.x, y: loupeRect.maxY))
        clipped.stroke(cross, with: .color(.black.opacity(0.68)), lineWidth: 2.0)
        clipped.stroke(cross, with: .color(reticleColor.opacity(0.95)), lineWidth: 0.9)

        let centerDot = Path(ellipseIn: CGRect(x: center.x - 2.5, y: center.y - 2.5, width: 5, height: 5))
        clipped.stroke(centerDot, with: .color(.white), lineWidth: 1.0)

        // Top info strip inside loupe: live reading or magnetic snap lock
        if let topText = liveReading ?? (magneticSnapKind.map { $0 == .corner ? "CORNER LOCK" : "EDGE LOCK" }) {
            let topRect = CGRect(x: loupeRect.minX, y: loupeRect.minY, width: loupeDiameter, height: 24)
            clipped.fill(Path(topRect), with: .color(.black.opacity(0.76)))
            let txt = Text(topText)
                .font(.system(size: 10.0, weight: .bold, design: .monospaced))
                .foregroundStyle(magneticSnapKind != nil ? reticleColor : .white)
            clipped.draw(txt, at: CGPoint(x: center.x, y: loupeRect.minY + 13), anchor: .center)
        }

        // Bottom info strip inside loupe: pixel coordinates
        let infoRect = CGRect(x: loupeRect.minX, y: loupeRect.maxY - 24, width: loupeDiameter, height: 24)
        clipped.fill(Path(infoRect), with: .color(.black.opacity(0.76)))
        let coordStr = String(format: "%.1f, %.1f px", targetImagePoint.x, targetImagePoint.y)
        let coordText = Text(coordStr)
            .font(.system(size: 9.0, weight: .semibold, design: .monospaced))
            .foregroundStyle(.white.opacity(0.92))
        clipped.draw(coordText, at: CGPoint(x: center.x, y: loupeRect.maxY - 13), anchor: .center)

        // Metallic outer rim around loupe (highlights yellow/mint when magnetically locked)
        let effectiveRim = magneticSnapKind != nil ? reticleColor : ringColor
        context.stroke(circlePath, with: .color(.white.opacity(0.85)), lineWidth: 2.2)
        context.stroke(circlePath, with: .color(effectiveRim.opacity(0.95)), lineWidth: 1.4)
    }
}
