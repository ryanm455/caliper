import AppKit
import CoreGraphics
import Foundation

/// Generates a crisp high-resolution architectural & mechanical blueprint sample image
/// containing exact known angles (30°, 45°, 60°, 120°, 22.5°) for immediate testing and calibration.
public enum SampleImageGenerator {
    public static func makeBlueprintSample(size: CGSize = CGSize(width: 1600, height: 1050)) -> CGImage? {
        let width = Int(size.width)
        let height = Int(size.height)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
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

        // Flip to top-left origin so drawing matches image pixel coordinates
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)

        // Deep architectural blueprint gradient background
        let bgColors = [
            CGColor(srgbRed: 0.08, green: 0.13, blue: 0.22, alpha: 1.0),
            CGColor(srgbRed: 0.05, green: 0.09, blue: 0.16, alpha: 1.0)
        ] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0, 1]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: 0, y: 0),
                end: CGPoint(x: size.width, y: size.height),
                options: []
            )
        }

        // Subtle engineering grid
        ctx.saveGState()
        let minorStep: CGFloat = 25
        let majorStep: CGFloat = 100
        for x in stride(from: CGFloat(0), through: size.width, by: minorStep) {
            let isMajor = Int(x) % Int(majorStep) == 0
            ctx.setStrokeColor(CGColor(srgbRed: 0.45, green: 0.68, blue: 0.95, alpha: isMajor ? 0.16 : 0.06))
            ctx.setLineWidth(isMajor ? 1.0 : 0.5)
            ctx.move(to: CGPoint(x: x, y: 0))
            ctx.addLine(to: CGPoint(x: x, y: size.height))
            ctx.strokePath()
        }
        for y in stride(from: CGFloat(0), through: size.height, by: minorStep) {
            let isMajor = Int(y) % Int(majorStep) == 0
            ctx.setStrokeColor(CGColor(srgbRed: 0.45, green: 0.68, blue: 0.95, alpha: isMajor ? 0.16 : 0.06))
            ctx.setLineWidth(isMajor ? 1.0 : 0.5)
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: size.width, y: y))
            ctx.strokePath()
        }
        ctx.restoreGState()

        // Outer technical drawing border
        ctx.setStrokeColor(CGColor(srgbRed: 0.70, green: 0.85, blue: 1.0, alpha: 0.45))
        ctx.setLineWidth(2.0)
        ctx.stroke(CGRect(x: 32, y: 32, width: size.width - 64, height: size.height - 64))

        // 1) Architectural Roof Truss (exact 30° pitch, 120° apex)
        let trussLeft = CGPoint(x: 130, y: 460)
        let trussSpan: CGFloat = 680
        let trussRight = CGPoint(x: trussLeft.x + trussSpan, y: trussLeft.y)
        let trussHeight = (trussSpan * 0.5) * tan(30.0 * .pi / 180.0)
        let trussApex = CGPoint(x: trussLeft.x + trussSpan * 0.5, y: trussLeft.y - trussHeight)

        // Subtle truss fill
        ctx.saveGState()
        ctx.setFillColor(CGColor(srgbRed: 0.30, green: 0.58, blue: 0.90, alpha: 0.10))
        ctx.move(to: trussLeft)
        ctx.addLine(to: trussApex)
        ctx.addLine(to: trussRight)
        ctx.closePath()
        ctx.fillPath()

        // Truss main chords
        ctx.setStrokeColor(CGColor(srgbRed: 0.90, green: 0.96, blue: 1.0, alpha: 0.95))
        ctx.setLineWidth(3.5)
        ctx.setLineJoin(.miter)
        ctx.move(to: trussLeft)
        ctx.addLine(to: trussApex)
        ctx.addLine(to: trussRight)
        ctx.closePath()
        ctx.strokePath()

        // Internal king post & web struts
        let midBase = CGPoint(x: trussApex.x, y: trussLeft.y)
        let leftChordMid = CGPoint(x: (trussLeft.x + trussApex.x) * 0.5, y: (trussLeft.y + trussApex.y) * 0.5)
        let rightChordMid = CGPoint(x: (trussRight.x + trussApex.x) * 0.5, y: (trussRight.y + trussApex.y) * 0.5)
        ctx.setLineWidth(2.0)
        ctx.setStrokeColor(CGColor(srgbRed: 0.72, green: 0.88, blue: 1.0, alpha: 0.72))
        ctx.move(to: trussApex)
        ctx.addLine(to: midBase)
        ctx.move(to: midBase)
        ctx.addLine(to: leftChordMid)
        ctx.move(to: midBase)
        ctx.addLine(to: rightChordMid)
        ctx.strokePath()
        ctx.restoreGState()

        // 2) Mechanical Articulated Arm (exact 135° / 45° bend)
        let armOrigin = CGPoint(x: 960, y: 450)
        let armJoint = CGPoint(x: 1180, y: 450)
        let armTipAngle = -45.0 * .pi / 180.0
        let armTip = CGPoint(
            x: armJoint.x + 250 * cos(armTipAngle),
            y: armJoint.y + 250 * sin(armTipAngle)
        )

        ctx.saveGState()
        ctx.setStrokeColor(CGColor(srgbRed: 0.92, green: 0.96, blue: 1.0, alpha: 0.92))
        ctx.setLineWidth(4.0)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.move(to: armOrigin)
        ctx.addLine(to: armJoint)
        ctx.addLine(to: armTip)
        ctx.strokePath()

        // Dashed horizontal reference extension past joint
        ctx.setLineDash(phase: 0, lengths: [8, 6])
        ctx.setLineWidth(1.5)
        ctx.setStrokeColor(CGColor(srgbRed: 0.55, green: 0.78, blue: 1.0, alpha: 0.55))
        ctx.move(to: armJoint)
        ctx.addLine(to: CGPoint(x: armJoint.x + 260, y: armJoint.y))
        ctx.strokePath()
        ctx.setLineDash(phase: 0, lengths: [])

        // Pivot circles
        for pt in [armOrigin, armJoint, armTip] {
            ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.13, blue: 0.22, alpha: 1.0))
            ctx.fillEllipse(in: CGRect(x: pt.x - 10, y: pt.y - 10, width: 20, height: 20))
            ctx.setStrokeColor(CGColor(srgbRed: 0.85, green: 0.95, blue: 1.0, alpha: 0.95))
            ctx.setLineWidth(2.5)
            ctx.strokeEllipse(in: CGRect(x: pt.x - 10, y: pt.y - 10, width: 20, height: 20))
        }
        ctx.restoreGState()

        // 3) Sloped Ramp Elevation (exact 22.5° incline)
        let rampBase = CGPoint(x: 160, y: 890)
        let rampRun: CGFloat = 560
        let rampRise = rampRun * tan(22.5 * .pi / 180.0)
        let rampRight = CGPoint(x: rampBase.x + rampRun, y: rampBase.y)
        let rampTop = CGPoint(x: rampRight.x, y: rampRight.y - rampRise)

        ctx.saveGState()
        ctx.setFillColor(CGColor(srgbRed: 0.25, green: 0.72, blue: 0.65, alpha: 0.12))
        ctx.move(to: rampBase)
        ctx.addLine(to: rampRight)
        ctx.addLine(to: rampTop)
        ctx.closePath()
        ctx.fillPath()

        ctx.setStrokeColor(CGColor(srgbRed: 0.88, green: 0.98, blue: 0.95, alpha: 0.92))
        ctx.setLineWidth(3.5)
        ctx.move(to: rampBase)
        ctx.addLine(to: rampRight)
        ctx.addLine(to: rampTop)
        ctx.closePath()
        ctx.strokePath()

        // Right-angle square marker at rampRight
        let sq: CGFloat = 22
        ctx.setLineWidth(1.5)
        ctx.setStrokeColor(CGColor(srgbRed: 0.70, green: 0.90, blue: 0.88, alpha: 0.7))
        ctx.move(to: CGPoint(x: rampRight.x - sq, y: rampRight.y))
        ctx.addLine(to: CGPoint(x: rampRight.x - sq, y: rampRight.y - sq))
        ctx.addLine(to: CGPoint(x: rampRight.x, y: rampRight.y - sq))
        ctx.strokePath()
        ctx.restoreGState()

        // 4) Structural Star / Hexagonal Wedge (exact 60° sectors)
        let hexCenter = CGPoint(x: 1180, y: 780)
        let hexRadius: CGFloat = 150
        ctx.saveGState()
        ctx.setStrokeColor(CGColor(srgbRed: 0.85, green: 0.92, blue: 1.0, alpha: 0.85))
        ctx.setLineWidth(2.5)
        for i in 0..<6 {
            let a0 = Double(i) * (.pi / 3.0)
            let a1 = Double(i + 1) * (.pi / 3.0)
            let p0 = AngleMath.point(from: hexCenter, angle: a0, distance: hexRadius)
            let p1 = AngleMath.point(from: hexCenter, angle: a1, distance: hexRadius)
            ctx.move(to: p0)
            ctx.addLine(to: p1)
            ctx.move(to: hexCenter)
            ctx.addLine(to: p0)
        }
        ctx.strokePath()
        ctx.restoreGState()

        // 5) Linear Scale Calibration Bar (exact 500 px = 5.0 m)
        let barStart = CGPoint(x: 960, y: 112)
        let barLen: CGFloat = 500
        let barEnd = CGPoint(x: barStart.x + barLen, y: barStart.y)
        ctx.saveGState()
        for i in 0..<5 {
            let segRect = CGRect(x: barStart.x + CGFloat(i) * 100, y: barStart.y - 6, width: 100, height: 12)
            ctx.setFillColor(i % 2 == 0
                ? CGColor(srgbRed: 0.85, green: 0.94, blue: 1.0, alpha: 0.80)
                : CGColor(srgbRed: 0.14, green: 0.24, blue: 0.38, alpha: 0.85))
            ctx.fill(segRect)
            ctx.setStrokeColor(CGColor(srgbRed: 0.85, green: 0.94, blue: 1.0, alpha: 0.85))
            ctx.setLineWidth(1.5)
            ctx.stroke(segRect)
        }
        ctx.restoreGState()

        // Crisp Blueprint Annotations using NSGraphicsContext (flipped = true)
        NSGraphicsContext.saveGraphicsState()
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.current = nsCtx

        drawText("CALIPER CALIBRATION SHEET  •  TEST GEOMETRY", at: CGPoint(x: 56, y: 52), size: 16, weight: .semibold, alpha: 0.80)
        drawText("SCALE BAR: 500 px  (100 px = 1.0 m)", at: CGPoint(x: barStart.x, y: barStart.y + 14), size: 13, weight: .medium, alpha: 0.72)
        drawText("0", at: CGPoint(x: barStart.x - 4, y: barStart.y - 26), size: 12, weight: .medium, alpha: 0.70)
        drawText("500 px", at: CGPoint(x: barEnd.x - 40, y: barStart.y - 26), size: 12, weight: .medium, alpha: 0.70)
        drawText("A. GABLE ROOF TRUSS  (30.0° PITCH / 120.0° APEX)", at: CGPoint(x: 130, y: 486), size: 14, weight: .medium, alpha: 0.65)
        drawText("B. ARTICULATED BRACKET  (45.0° / 135.0°)", at: CGPoint(x: 960, y: 486), size: 14, weight: .medium, alpha: 0.65)
        drawText("C. RAMP ELEVATION  (22.5° INCLINE / 90.0°)", at: CGPoint(x: 160, y: 916), size: 14, weight: .medium, alpha: 0.65)
        drawText("D. HEXAGONAL SECTORS  (60.0°)", at: CGPoint(x: 1055, y: 952), size: 14, weight: .medium, alpha: 0.65)

        NSGraphicsContext.restoreGraphicsState()

        return ctx.makeImage()
    }

    private static func drawText(_ string: String, at point: CGPoint, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: size, weight: weight),
            .foregroundColor: NSColor(calibratedRed: 0.78, green: 0.90, blue: 1.0, alpha: alpha)
        ]
        NSAttributedString(string: string, attributes: attrs).draw(at: point)
    }

    /// Suggested default measurements matching the blueprint sample so the user immediately sees
    /// the protractor snapped onto the 30° roof truss!
    public static func sampleInitialMeasurement() -> AngleMeasurement {
        let trussLeft = CGPoint(x: 130, y: 460)
        let trussSpan: CGFloat = 680
        let trussHeight = (trussSpan * 0.5) * tan(30.0 * .pi / 180.0)
        let trussApex = CGPoint(x: trussLeft.x + trussSpan * 0.5, y: trussLeft.y - trussHeight)
        let trussBaseRef = CGPoint(x: trussLeft.x + 360, y: trussLeft.y)
        return AngleMeasurement(
            name: "Roof Pitch",
            vertex: trussLeft,
            pointA: trussBaseRef,
            pointB: trussApex,
            color: .cyan
        )
    }

    /// Suggested default ruler aligned to the 560 px ramp base so users can test linear
    /// measurement and real-world scale calibration immediately.
    public static func sampleInitialRuler() -> RulerMeasurement {
        RulerMeasurement(
            name: "Ramp Run",
            start: CGPoint(x: 160, y: 890),
            end: CGPoint(x: 720, y: 890),
            color: .amber,
            showDeltaComponents: false,
            flipSide: false
        )
    }
}
