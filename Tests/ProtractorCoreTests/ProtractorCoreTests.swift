import CoreGraphics
import Foundation
import Testing
@testable import ProtractorCore

@Suite("ProtractorCore Geometry & Export Tests")
struct ProtractorCoreTests {

    @Test("Calculates exact right, acute, obtuse, straight, and zero angles")
    func basicAngles() {
        let v = CGPoint(x: 100, y: 100)

        let right = AngleMeasurement(vertex: v, pointA: CGPoint(x: 200, y: 100), pointB: CGPoint(x: 100, y: 0))
        #expect(abs(right.interiorAngleDegrees - 90.0) < 1e-6)
        #expect(abs(right.reflexAngleDegrees - 270.0) < 1e-6)
        #expect(abs(right.supplementaryAngleDegrees - 90.0) < 1e-6)
        #expect(abs((right.complementaryAngleDegrees ?? -1) - 0.0) < 1e-6)

        let acute45 = AngleMeasurement(vertex: v, pointA: CGPoint(x: 200, y: 100), pointB: CGPoint(x: 200, y: 0))
        #expect(abs(acute45.interiorAngleDegrees - 45.0) < 1e-6)
        #expect(abs((acute45.complementaryAngleDegrees ?? -1) - 45.0) < 1e-6)

        let obtuse135 = AngleMeasurement(vertex: v, pointA: CGPoint(x: 200, y: 100), pointB: CGPoint(x: 0, y: 0))
        #expect(abs(obtuse135.interiorAngleDegrees - 135.0) < 1e-6)
        #expect(obtuse135.complementaryAngleDegrees == nil)
        #expect(abs(obtuse135.supplementaryAngleDegrees - 45.0) < 1e-6)

        let straight = AngleMeasurement(vertex: v, pointA: CGPoint(x: 200, y: 100), pointB: CGPoint(x: 0, y: 100))
        #expect(abs(straight.interiorAngleDegrees - 180.0) < 1e-6)

        let zero = AngleMeasurement(vertex: v, pointA: CGPoint(x: 200, y: 100), pointB: CGPoint(x: 250, y: 100))
        #expect(abs(zero.interiorAngleDegrees - 0.0) < 1e-6)
    }

    @Test("Handles sweep wrap-around cleanly across ±π for interior and reflex modes")
    func sweepWrapAround() {
        // Ray A at +170° (down-left) and Ray B at -170° (up-left) -> shortest interior sweep is +20°
        let angleA = 170.0 * .pi / 180.0
        let angleB = -170.0 * .pi / 180.0
        let interiorSweep = AngleMath.displayedSweepRadians(from: angleA, to: angleB, showReflex: false)
        #expect(abs(interiorSweep * 180.0 / .pi - 20.0) < 1e-6)

        let reflexSweep = AngleMath.displayedSweepRadians(from: angleA, to: angleB, showReflex: true)
        #expect(abs(abs(reflexSweep * 180.0 / .pi) - 340.0) < 1e-6)
    }

    @Test("Formats degrees, radians, DMS, and slope accurately")
    func unitFormatting() {
        #expect(AngleMath.formatDegrees(30.04, decimalPlaces: 1) == "30.0°")
        #expect(AngleMath.formatDegrees(30.256, decimalPlaces: 2) == "30.26°")
        #expect(AngleMath.formatRadians(180.0) == "3.142 rad")
        #expect(AngleMath.formatDMS(45.5) == "45° 30' 00\"")
        // Test rounding carry from 59.9999 seconds
        #expect(AngleMath.formatDMS(10.0 + 59.9999 / 3600.0) == "10° 01' 00\"")
        #expect(AngleMath.formatSlope(45.0) == "100.0% (12.0:12)")
        #expect(AngleMath.formatSlope(90.0) == "∞ (Vertical)")
    }

    @Test("Snapping preserves ray length and aligns angle to increment")
    func angleSnapping() {
        let vertex = CGPoint(x: 50, y: 50)
        // ~43° with distance 100
        let rawAngle = -43.0 * .pi / 180.0
        let rawPt = AngleMath.point(from: vertex, angle: rawAngle, distance: 100)
        let snapped = AngleMath.snapPoint(rawPt, around: vertex, incrementDegrees: 15.0, referenceRadians: 0)

        #expect(abs(AngleMath.distance(vertex, snapped) - 100.0) < 1e-5)
        let snappedDeg = AngleMath.mathAngleDegrees(from: vertex, to: snapped)
        #expect(abs(snappedDeg - 45.0) < 1e-5)
    }

    @Test("ViewportTransform round-trip and cursor-anchored zoom invariance")
    func viewportTransforms() {
        let tf = ViewportTransform(
            imageSize: CGSize(width: 1600, height: 1000),
            canvasSize: CGSize(width: 900, height: 700),
            zoom: 0.5,
            panOffset: CGSize(width: 25, height: -15)
        )

        let imgPt = CGPoint(x: 420, y: 310)
        let viewPt = tf.imageToView(imgPt)
        let back = tf.viewToImage(viewPt)
        #expect(abs(back.x - imgPt.x) < 1e-6)
        #expect(abs(back.y - imgPt.y) < 1e-6)

        // Zooming around an anchor view point keeps the same image pixel under the anchor
        let anchor = CGPoint(x: 612, y: 288)
        let imageUnderAnchorBefore = tf.viewToImage(anchor)
        let zoomedTf = tf.zoomed(to: 2.25, around: anchor)
        let imageUnderAnchorAfter = zoomedTf.viewToImage(anchor)

        #expect(abs(imageUnderAnchorAfter.x - imageUnderAnchorBefore.x) < 1e-5)
        #expect(abs(imageUnderAnchorAfter.y - imageUnderAnchorBefore.y) < 1e-5)
    }

    @Test("Hit-testing prioritizes vertex and ray handles before rim and body")
    func hitTestingPriority() {
        let tf = ViewportTransform(
            imageSize: CGSize(width: 800, height: 600),
            canvasSize: CGSize(width: 800, height: 600),
            zoom: 1.0,
            panOffset: .zero
        )
        var m = AngleMeasurement(
            vertex: CGPoint(x: 300, y: 300),
            pointA: CGPoint(x: 500, y: 300),
            pointB: CGPoint(x: 300, y: 100),
            baselineMode: .custom,
            customBaselineRadians: 0
        )
        m.isVisible = true

        let hitV = AngleMath.hitTest(viewPoint: CGPoint(x: 302, y: 299), measurement: m, isSelected: true, transform: tf, dialRadius: 150, dialStyle: .semicircle180)
        #expect(hitV == .vertex)

        let hitA = AngleMath.hitTest(viewPoint: CGPoint(x: 500, y: 302), measurement: m, isSelected: true, transform: tf, dialRadius: 150, dialStyle: .semicircle180)
        #expect(hitA == .pointA)

        let hitB = AngleMath.hitTest(viewPoint: CGPoint(x: 298, y: 102), measurement: m, isSelected: true, transform: tf, dialRadius: 150, dialStyle: .semicircle180)
        #expect(hitB == .pointB)

        let rotPt = AngleMath.rotationHandleInView(measurement: m, transform: tf, dialRadius: 150)
        let hitRot = AngleMath.hitTest(viewPoint: rotPt, measurement: m, isSelected: true, transform: tf, dialRadius: 150, dialStyle: .semicircle180)
        #expect(hitRot == .rotationHandle)

        // Point along Ray A midpoint hits body
        let hitBody = AngleMath.hitTest(viewPoint: CGPoint(x: 400, y: 300), measurement: m, isSelected: true, transform: tf, dialRadius: 150, dialStyle: .semicircle180)
        #expect(hitBody == .body)
    }

    @Test("Ruler geometry, scale calibration, and unit conversions")
    func rulerCalibrationAndMath() {
        var r = RulerMeasurement(
            name: "Diagonal",
            start: CGPoint(x: 100, y: 200),
            end: CGPoint(x: 400, y: 600)
        )
        // 3-4-5 right triangle -> 500 px exact
        #expect(abs(r.pixelLength - 500.0) < 1e-6)
        #expect(abs(r.deltaX - 300.0) < 1e-6)
        #expect(abs(r.deltaY - 400.0) < 1e-6)

        // Calibrate: 500 px = 5.0 m => 100 px = 1.0 m
        let cal = ScaleCalibration.fromReference(pixelLength: r.pixelLength, knownValue: 5.0, unit: .meters)
        #expect(cal != nil)
        #expect(cal?.isCalibrated == true)

        if let cal {
            #expect(abs(RulerMath.convert(pixels: 100.0, to: .meters, calibration: cal) - 1.0) < 1e-6)
            #expect(abs(RulerMath.convert(pixels: 100.0, to: .centimeters, calibration: cal) - 100.0) < 1e-6)
            #expect(abs(RulerMath.convert(pixels: 100.0, to: .millimeters, calibration: cal) - 1000.0) < 1e-6)
            #expect(abs(RulerMath.convert(pixels: 254.0, to: .inches, calibration: cal) - 100.0) < 1e-6)
            #expect(RulerMath.format(pixels: 500.0, unit: .meters, calibration: cal, decimalPlaces: 2) == "5.00 m")
        }

        // Translation preserves length
        r.translate(by: CGSize(width: 25, height: -40))
        #expect(abs(r.pixelLength - 500.0) < 1e-6)
        #expect(r.start == CGPoint(x: 125, y: 160))
    }

    @Test("Ruler tick spacing and hit-testing")
    func rulerTicksAndHitTest() {
        let (majorPx, subsPx) = RulerMath.tickSpacing(totalLengthInUnits: 500, viewPixelLength: 500, unit: .pixels)
        #expect(majorPx == 100.0)
        #expect(subsPx == 10)

        let (majorIn, subsIn) = RulerMath.tickSpacing(totalLengthInUnits: 6.0, viewPixelLength: 420, unit: .inches)
        #expect(majorIn == 1.0)
        #expect(subsIn == 8)

        let tf = ViewportTransform(
            imageSize: CGSize(width: 800, height: 600),
            canvasSize: CGSize(width: 800, height: 600),
            zoom: 1.0,
            panOffset: .zero
        )
        let r = RulerMeasurement(
            start: CGPoint(x: 100, y: 300),
            end: CGPoint(x: 500, y: 300),
            flipSide: false
        )
        #expect(RulerMath.hitTest(viewPoint: CGPoint(x: 102, y: 301), ruler: r, isSelected: true, transform: tf, bandWidth: 40, style: .draftingRule) == .start)
        #expect(RulerMath.hitTest(viewPoint: CGPoint(x: 499, y: 298), ruler: r, isSelected: true, transform: tf, bandWidth: 40, style: .draftingRule) == .end)
        // Inside straightedge band (normal for +X right with flipSide=false is +Y down)
        #expect(RulerMath.hitTest(viewPoint: CGPoint(x: 300, y: 325), ruler: r, isSelected: true, transform: tf, bandWidth: 40, style: .draftingRule) == .body)
        // Far away misses
        #expect(RulerMath.hitTest(viewPoint: CGPoint(x: 300, y: 120), ruler: r, isSelected: true, transform: tf, bandWidth: 40, style: .draftingRule) == nil)
    }

    @Test("Polygon Shoelace area, perimeter, calibrated area units, and hit-testing")
    func polygonAreaAndHitTest() {
        // 200 x 100 rectangle -> area 20,000 px², perimeter 600 px
        let poly = PolygonMeasurement(
            name: "Room A",
            points: [
                CGPoint(x: 100, y: 100),
                CGPoint(x: 300, y: 100),
                CGPoint(x: 300, y: 200),
                CGPoint(x: 100, y: 200)
            ],
            isClosed: true
        )
        #expect(abs(poly.pixelArea - 20_000.0) < 1e-6)
        #expect(abs(poly.pixelPerimeter - 600.0) < 1e-6)
        #expect(abs(poly.centroid.x - 200.0) < 1e-6)
        #expect(abs(poly.centroid.y - 150.0) < 1e-6)

        // With 100 px = 1.0 m calibration -> 2.0 m x 1.0 m = 2.0 m²
        let cal = ScaleCalibration.fromReference(pixelLength: 100.0, knownValue: 1.0, unit: .meters)!
        #expect(abs(PolygonMath.convertArea(pixelArea: poly.pixelArea, to: .meters, calibration: cal) - 2.0) < 1e-6)
        #expect(PolygonMath.formatArea(pixelArea: poly.pixelArea, unit: .meters, calibration: cal, decimalPlaces: 2) == "2.00 m²")

        let tf = ViewportTransform(
            imageSize: CGSize(width: 600, height: 600),
            canvasSize: CGSize(width: 600, height: 600),
            zoom: 1.0,
            panOffset: .zero
        )
        #expect(PolygonMath.hitTest(viewPoint: CGPoint(x: 101, y: 99), polygon: poly, transform: tf) == .vertex(0))
        #expect(PolygonMath.hitTest(viewPoint: CGPoint(x: 200, y: 150), polygon: poly, transform: tf) == .body)
        #expect(PolygonMath.hitTest(viewPoint: CGPoint(x: 40, y: 40), polygon: poly, transform: tf) == nil)
    }

    @Test("Magnetic edge snapper detects crisp corners and edges accurately")
    func magneticEdgeAndCornerSnap() {
        // Synthesize a 200x200 image with a sharp white rectangle from (60, 60) to (140, 140)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(
            data: nil,
            width: 200,
            height: 200,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.translateBy(x: 0, y: 200)
        ctx.scaleBy(x: 1, y: -1)
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 60, y: 60, width: 80, height: 80))
        let img = ctx.makeImage()!

        // Near corner (60, 60) -> should snap closely to corner and classify as `.corner`
        let cornerSnap = ImageEdgeSnapper.snap(near: CGPoint(x: 64, y: 57), in: img, searchRadius: 12)
        #expect(cornerSnap != nil)
        #expect(cornerSnap?.kind == .corner)
        if let pt = cornerSnap?.point {
            #expect(AngleMath.distance(pt, CGPoint(x: 60, y: 60)) < 2.5)
        }

        // Near top edge midpoint (100, 60) -> should snap onto y ≈ 60 and classify as `.edge`
        let edgeSnap = ImageEdgeSnapper.snap(near: CGPoint(x: 100, y: 55), in: img, searchRadius: 12)
        #expect(edgeSnap != nil)
        #expect(edgeSnap?.kind == .edge)
        if let pt = edgeSnap?.point {
            #expect(abs(pt.y - 60.0) < 2.0)
        }

        // Uniform flat background -> no snap
        let flatSnap = ImageEdgeSnapper.snap(near: CGPoint(x: 15, y: 15), in: img, searchRadius: 10)
        #expect(flatSnap == nil)
    }

    @Test("CoreImage enhancements, CSV/Markdown reports, and session round-trip")
    @MainActor
    func enhancementsReportsAndSession() throws {
        let base = SampleImageGenerator.makeBlueprintSample(size: CGSize(width: 640, height: 420))!
        let enhanced = ImageEnhancer.apply(
            ImageAdjustments(brightness: 0.1, contrast: 1.3, invertColors: true, highlightEdges: true),
            to: base
        )
        #expect(enhanced.width == 640)
        #expect(enhanced.height == 420)

        let angle = SampleImageGenerator.sampleInitialMeasurement()
        let ruler = SampleImageGenerator.sampleInitialRuler()
        let poly = PolygonMeasurement(
            name: "Roof Face",
            points: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 50)],
            isClosed: true
        )
        var appearance = ProtractorAppearance()
        appearance.calibration = ScaleCalibration.fromReference(pixelLength: 100, knownValue: 1.0, unit: .meters)!
        appearance.lengthUnit = .meters

        let csv = MeasurementReportExporter.makeCSV(
            imageTitle: "Test Blueprint",
            measurements: [angle],
            rulers: [ruler],
            polygons: [poly],
            appearance: appearance
        )
        #expect(csv.contains("Angle,Roof Pitch"))
        #expect(csv.contains("Ruler,Ramp Run"))
        #expect(csv.contains("Area,Roof Face"))

        let md = MeasurementReportExporter.makeMarkdown(
            imageTitle: "Test Blueprint",
            measurements: [angle],
            rulers: [ruler],
            polygons: [poly],
            appearance: appearance
        )
        #expect(md.contains("## Angles"))
        #expect(md.contains("## Rulers"))
        #expect(md.contains("## Areas & Polylines"))

        let pngData = AnnotatedImageExporter.encode(image: base, format: .png)!
        let session = ProtractorSessionDocument(
            imageTitle: "Test Blueprint",
            imagePNGData: pngData,
            measurements: [angle],
            rulers: [ruler],
            polygons: [poly],
            appearance: appearance,
            adjustments: ImageAdjustments(invertColors: true)
        )
        let encoded = try JSONEncoder().encode(session)
        let decoded = try JSONDecoder().decode(ProtractorSessionDocument.self, from: encoded)
        #expect(decoded.isValid)
        var invalid = decoded
        invalid.version = 99
        #expect(!invalid.isValid)
        invalid = decoded
        invalid.rulers.append(ruler)
        #expect(!invalid.isValid)
        invalid = decoded
        invalid.appearance.dialRadius = 1e100
        #expect(!invalid.isValid)
        #expect(decoded.imageTitle == "Test Blueprint")
        #expect(decoded.measurements.count == 1)
        #expect(decoded.rulers.count == 1)
        #expect(decoded.polygons.count == 1)
        #expect(decoded.adjustments.invertColors == true)
    }

    @Test("Measurement labels stay inside their report cells")
    func reportLabels() {
        var ruler = SampleImageGenerator.sampleInitialRuler()
        ruler.name = "=1+2"
        let csv = MeasurementReportExporter.makeCSV(imageTitle: "Demo", measurements: [], rulers: [ruler],
                                                     polygons: [], appearance: .init())
        #expect(csv.contains("Ruler,'=1+2,"))
        ruler.name = "Left|Right\nRun"
        let table = MeasurementReportExporter.makeMarkdown(imageTitle: "Demo", measurements: [], rulers: [ruler],
                                                            polygons: [], appearance: .init())
        #expect(table.contains("Left\\|Right Run"))
    }

    @Test("Sample blueprint generates valid image with 30° truss, 560 px ruler, and annotated export")
    func sampleBlueprintAndExport() {
        let sample = SampleImageGenerator.makeBlueprintSample(size: CGSize(width: 800, height: 525))
        #expect(sample != nil)
        #expect(sample?.width == 800)
        #expect(sample?.height == 525)

        let m = SampleImageGenerator.sampleInitialMeasurement()
        #expect(abs(m.interiorAngleDegrees - 30.0) < 1e-6)

        let r = SampleImageGenerator.sampleInitialRuler()
        #expect(abs(r.pixelLength - 560.0) < 1e-6)

        let poly = PolygonMeasurement(
            name: "Wedge",
            points: [CGPoint(x: 160, y: 890), CGPoint(x: 720, y: 890), CGPoint(x: 720, y: 658)],
            isClosed: true
        )

        if let base = sample {
            let exported = AnnotatedImageExporter.renderAnnotatedImage(
                baseImage: base,
                measurements: [m],
                selectedMeasurementID: m.id,
                rulers: [r],
                selectedRulerID: r.id,
                polygons: [poly],
                selectedPolygonID: poly.id,
                appearance: ProtractorAppearance()
            )
            #expect(exported != nil)
            #expect(exported?.width == 800)
            #expect(exported?.height == 525)

            if let rendered = exported {
                let png = AnnotatedImageExporter.encode(image: rendered, format: .png)
                let jpg = AnnotatedImageExporter.encode(image: rendered, format: .jpeg)
                #expect((png?.count ?? 0) > 1000)
                #expect((jpg?.count ?? 0) > 1000)
            }
        }
    }
}
