#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Generates a crisp macOS squircle app icon (.iconset) for Protractor.
let outputDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "build/AppIcon.iconset"
let fm = FileManager.default
try? fm.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> CGImage? {
    let s = CGFloat(pixelSize)
    guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(
              data: nil,
              width: pixelSize,
              height: pixelSize,
              bitsPerComponent: 8,
              bytesPerRow: 0,
              space: cs,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          ) else { return nil }

    // Top-left coordinate system
    ctx.translateBy(x: 0, y: s)
    ctx.scaleBy(x: 1, y: -1)

    // macOS icon rounded-square inset
    let inset = s * 0.08
    let iconRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = iconRect.width * 0.225
    let squircle = CGPath(roundedRect: iconRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Rich slate-blueprint gradient background
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()
    let bgColors = [
        CGColor(srgbRed: 0.11, green: 0.17, blue: 0.28, alpha: 1.0),
        CGColor(srgbRed: 0.06, green: 0.09, blue: 0.15, alpha: 1.0)
    ] as CFArray
    if let grad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0, 1]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: inset), end: CGPoint(x: s, y: s - inset), options: [])
    }

    // Subtle blueprint grid lines inside icon
    ctx.setStrokeColor(CGColor(srgbRed: 0.40, green: 0.72, blue: 1.0, alpha: 0.09))
    ctx.setLineWidth(max(1, s * 0.004))
    let gridStep = iconRect.width / 8.0
    for i in 1..<8 {
        let gx = iconRect.minX + CGFloat(i) * gridStep
        let gy = iconRect.minY + CGFloat(i) * gridStep
        ctx.move(to: CGPoint(x: gx, y: iconRect.minY))
        ctx.addLine(to: CGPoint(x: gx, y: iconRect.maxY))
        ctx.move(to: CGPoint(x: iconRect.minX, y: gy))
        ctx.addLine(to: CGPoint(x: iconRect.maxX, y: gy))
    }
    ctx.strokePath()

    // Semicircular glass protractor
    let center = CGPoint(x: s * 0.50, y: s * 0.67)
    let outerR = s * 0.33
    let innerR = s * 0.12

    ctx.beginPath()
    ctx.addArc(center: center, radius: outerR, startAngle: 0, endAngle: .pi, clockwise: true)
    ctx.addArc(center: center, radius: innerR, startAngle: .pi, endAngle: 0, clockwise: false)
    ctx.closePath()
    ctx.setFillColor(CGColor(srgbRed: 0.16, green: 0.84, blue: 0.96, alpha: 0.18))
    ctx.fillPath(using: .evenOdd)

    // Protractor outer & base outline
    ctx.beginPath()
    ctx.addArc(center: center, radius: outerR, startAngle: 0, endAngle: .pi, clockwise: true)
    ctx.closePath()
    ctx.setStrokeColor(CGColor(srgbRed: 0.85, green: 0.96, blue: 1.0, alpha: 0.92))
    ctx.setLineWidth(max(1.2, s * 0.016))
    ctx.strokePath()

    // Degree tick marks around top semicircle (-pi..0 in flipped coords)
    for deg in stride(from: 0, through: 180, by: 5) {
        let rad = -Double(deg) * .pi / 180.0
        let isMajor = deg % 30 == 0
        let isMid = deg % 15 == 0
        let len = outerR * (isMajor ? 0.18 : (isMid ? 0.12 : 0.07))
        let p0 = CGPoint(x: center.x + outerR * CGFloat(cos(rad)), y: center.y + outerR * CGFloat(sin(rad)))
        let p1 = CGPoint(x: center.x + (outerR - len) * CGFloat(cos(rad)), y: center.y + (outerR - len) * CGFloat(sin(rad)))
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: isMajor ? 0.95 : 0.55))
        ctx.setLineWidth(max(0.8, s * (isMajor ? 0.011 : 0.006)))
        ctx.move(to: p0)
        ctx.addLine(to: p1)
        ctx.strokePath()
    }

    // Highlighted 55° measured angle wedge + rays
    let angleRad = -55.0 * .pi / 180.0
    let wedgeR = outerR * 0.70
    ctx.beginPath()
    ctx.move(to: center)
    ctx.addArc(center: center, radius: wedgeR, startAngle: 0, endAngle: angleRad, clockwise: true)
    ctx.closePath()
    ctx.setFillColor(CGColor(srgbRed: 1.0, green: 0.72, blue: 0.16, alpha: 0.34))
    ctx.fillPath()

    ctx.beginPath()
    ctx.addArc(center: center, radius: wedgeR, startAngle: 0, endAngle: angleRad, clockwise: true)
    ctx.setStrokeColor(CGColor(srgbRed: 1.0, green: 0.76, blue: 0.22, alpha: 1.0))
    ctx.setLineWidth(max(1.2, s * 0.016))
    ctx.strokePath()

    // Measuring ray
    let rayEnd = CGPoint(
        x: center.x + outerR * 1.10 * CGFloat(cos(angleRad)),
        y: center.y + outerR * 1.10 * CGFloat(sin(angleRad))
    )
    ctx.setLineCap(.round)
    ctx.setStrokeColor(CGColor(srgbRed: 1.0, green: 0.76, blue: 0.22, alpha: 1.0))
    ctx.setLineWidth(max(1.5, s * 0.024))
    ctx.move(to: center)
    ctx.addLine(to: rayEnd)
    ctx.strokePath()

    // Center vertex ring
    let vr = s * 0.036
    ctx.setFillColor(CGColor(srgbRed: 0.06, green: 0.09, blue: 0.15, alpha: 1.0))
    ctx.fillEllipse(in: CGRect(x: center.x - vr, y: center.y - vr, width: vr * 2, height: vr * 2))
    ctx.setStrokeColor(CGColor(srgbRed: 0.20, green: 0.88, blue: 1.0, alpha: 1.0))
    ctx.setLineWidth(max(1.2, s * 0.016))
    ctx.strokeEllipse(in: CGRect(x: center.x - vr, y: center.y - vr, width: vr * 2, height: vr * 2))

    // Caliper linear scale bar below the arc
    let barY = s * 0.785
    let barLeft = s * 0.17
    let barRight = s * 0.83
    ctx.setStrokeColor(CGColor(srgbRed: 0.20, green: 0.88, blue: 1.0, alpha: 0.85))
    ctx.setLineWidth(max(1.2, s * 0.015))
    ctx.setLineCap(.round)
    ctx.move(to: CGPoint(x: barLeft, y: barY))
    ctx.addLine(to: CGPoint(x: barRight, y: barY))
    ctx.strokePath()

    let numRuleTicks = 12
    for i in 0...numRuleTicks {
        let t = CGFloat(i) / CGFloat(numRuleTicks)
        let tx = barLeft + t * (barRight - barLeft)
        let isMajor = i % 3 == 0
        let tickH = s * (isMajor ? 0.048 : 0.026)
        ctx.setStrokeColor(CGColor(srgbRed: 0.85, green: 0.96, blue: 1.0, alpha: isMajor ? 0.92 : 0.55))
        ctx.setLineWidth(max(0.8, s * (isMajor ? 0.011 : 0.006)))
        ctx.move(to: CGPoint(x: tx, y: barY))
        ctx.addLine(to: CGPoint(x: tx, y: barY + tickH))
        ctx.strokePath()
    }

    ctx.restoreGState()

    // Subtle glass border on squircle
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.22))
    ctx.setLineWidth(max(1, s * 0.008))
    ctx.strokePath()

    return ctx.makeImage()
}

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in sizes {
    guard let img = renderIcon(pixelSize: px) else { continue }
    let rep = NSBitmapImageRep(cgImage: img)
    if let data = rep.representation(using: .png, properties: [:]) {
        try? data.write(to: URL(fileURLWithPath: "\(outputDir)/\(filename)"))
    }
}
print("Generated iconset at \(outputDir)")
