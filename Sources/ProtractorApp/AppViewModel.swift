import AppKit
import CoreGraphics
import Foundation
import Observation
import PDFKit
import ProtractorCore
import SwiftUI
import UniformTypeIdentifiers

/// Which click-to-place workflow is currently active on the canvas.
enum PlacementMode: Equatable {
    case none
    case angleThreePoint
    case rulerTwoPoint
    case polygonMultiPoint
}

/// Unified hit-test target across angles, rulers, and polygons.
enum CanvasHitTarget: Equatable {
    case angle(id: UUID, handle: MeasurementHandle)
    case ruler(id: UUID, handle: RulerHandle)
    case polygon(id: UUID, handle: PolygonHandle)
}

/// Unified selection identifying an angle, ruler, or polygon measurement.
enum ActiveSelection: Equatable {
    case angle(UUID)
    case ruler(UUID)
    case polygon(UUID)
}

/// Undo/redo state snapshot covering all measurements.
struct DocumentSnapshot: Equatable {
    var measurements: [AngleMeasurement]
    var rulers: [RulerMeasurement]
    var polygons: [PolygonMeasurement]
    var turns: Int
    var calibration: ScaleCalibration
    var unit: LengthUnit
}

/// Right-hand Inspector sidebar tab.
enum InspectorTab: String, CaseIterable, Identifiable {
    case inspect = "Inspect"
    case settings = "Settings"

    var id: String { rawValue }
}

/// Active drag session tracked during pointer interaction on the canvas.
struct DragSession: Equatable {
    enum Kind: Equatable {
        case angleHandle(id: UUID, handle: MeasurementHandle)
        case rulerHandle(id: UUID, handle: RulerHandle)
        case polygonHandle(id: UUID, handle: PolygonHandle)
        case panCanvas
    }

    var recordedDrag = false
    var kind: Kind
    var startViewPoint: CGPoint
    var lastViewPoint: CGPoint
    var currentViewPoint: CGPoint
    var currentImagePoint: CGPoint
    var initialPanOffset: CGSize
    var initialMeasurement: AngleMeasurement?
    var initialRuler: RulerMeasurement?
    var initialPolygon: PolygonMeasurement?
}

@MainActor
@Observable
final class AppViewModel {
    private static let appearanceDefaultsKey = "com.caliper.macos.appearance.v1"

    // MARK: - Document / Image State
    /// Unmodified source image (used for non-destructive CoreImage adjustments & session save).
    var sourceCGImage: CGImage?
    /// Processed image displayed on the canvas (equals `sourceCGImage` when adjustments are neutral).
    var cgImage: CGImage?
    var nsImage: NSImage?
    var imageTitle: String = "No Image"
    var imageSize: CGSize = .zero

    var adjustments: ImageAdjustments = .neutral {
        didSet {
            if oldValue != adjustments {
                rebuildDisplayImage()
            }
        }
    }

    // MARK: - Viewport State
    var canvasSize: CGSize = CGSize(width: 900, height: 640)
    var zoom: CGFloat = 1.0
    var panOffset: CGSize = .zero

    // MARK: - Measurements (Angles + Rulers + Polygons) & Appearance
    var measurements: [AngleMeasurement] = []
    var rulers: [RulerMeasurement] = []
    var polygons: [PolygonMeasurement] = []
    var selection: ActiveSelection?
    var selectedAngleHandle: MeasurementHandle?
    var selectedRulerHandle: RulerHandle?
    var selectedPolygonHandle: PolygonHandle?

    var appearance: ProtractorAppearance = ProtractorAppearance() {
        didSet {
            if oldValue != appearance {
                persistAppearancePreferences()
            }
        }
    }

    // MARK: - Interactive Tool State
    var placementMode: PlacementMode = .none
    var placementPoints: [CGPoint] = []
    var hoverViewPoint: CGPoint?
    var hoverTarget: CanvasHitTarget?
    var activeDrag: DragSession?
    var activeMagneticSnap: MagneticSnapResult?
    var isSpaceHeld: Bool = false
    var isShiftHeld: Bool = false
    var isOptionHeld: Bool = false

    // MARK: - UI Chrome
    var closeApproved = false
    var isDropHighlighted = false
    var showInspector: Bool = true
    var inspectorTab: InspectorTab = .inspect
    var showImageAdjustmentsPopover: Bool = false
    var calibrationInputText = ""
    var calibrationInputUnit: LengthUnit = .meters
    var statusToast: String?
    private var toastTask: Task<Void, Never>?

    // MARK: - Undo / Redo History
    private var undoStack: [DocumentSnapshot] = []
    private var redoStack: [DocumentSnapshot] = []
    private var nextAngleCounter: Int = 1
    private var nextRulerCounter: Int = 1
    private var nextPolygonCounter: Int = 1

    var canUndo: Bool { isPlacing || !undoStack.isEmpty }
    var canRedo: Bool { !isPlacing && !redoStack.isEmpty }
    var hasImage: Bool { cgImage != nil }
    var isPlacing: Bool { placementMode != .none }
    var isMagneticSnapActive: Bool { appearance.magneticEdgeSnap || isOptionHeld }

    var viewportTransform: ViewportTransform {
        ViewportTransform(
            imageSize: imageSize,
            canvasSize: canvasSize,
            zoom: zoom,
            panOffset: panOffset
        )
    }

    // MARK: - Convenience Selection Accessors

    var selectedMeasurementID: UUID? {
        get {
            if case .angle(let id) = selection { return id }
            return nil
        }
        set {
            if let id = newValue {
                selection = .angle(id)
                selectedRulerHandle = nil
                selectedPolygonHandle = nil
            } else if case .angle = selection {
                selection = nil
                selectedAngleHandle = nil
            }
        }
    }

    var selectedRulerID: UUID? {
        get {
            if case .ruler(let id) = selection { return id }
            return nil
        }
        set {
            if let id = newValue {
                selection = .ruler(id)
                selectedAngleHandle = nil
                selectedPolygonHandle = nil
            } else if case .ruler = selection {
                selection = nil
                selectedRulerHandle = nil
            }
        }
    }

    var selectedPolygonID: UUID? {
        get {
            if case .polygon(let id) = selection { return id }
            return nil
        }
        set {
            if let id = newValue {
                selection = .polygon(id)
                selectedAngleHandle = nil
                selectedRulerHandle = nil
            } else if case .polygon = selection {
                selection = nil
                selectedPolygonHandle = nil
            }
        }
    }

    var selectedMeasurement: AngleMeasurement? {
        guard let id = selectedMeasurementID else { return nil }
        return measurements.first(where: { $0.id == id })
    }

    var selectedMeasurementIndex: Int? {
        guard let id = selectedMeasurementID else { return nil }
        return measurements.firstIndex(where: { $0.id == id })
    }

    var selectedRuler: RulerMeasurement? {
        guard let id = selectedRulerID else { return nil }
        return rulers.first(where: { $0.id == id })
    }

    var selectedRulerIndex: Int? {
        guard let id = selectedRulerID else { return nil }
        return rulers.firstIndex(where: { $0.id == id })
    }

    var selectedPolygon: PolygonMeasurement? {
        guard let id = selectedPolygonID else { return nil }
        return polygons.first(where: { $0.id == id })
    }

    var selectedPolygonIndex: Int? {
        guard let id = selectedPolygonID else { return nil }
        return polygons.firstIndex(where: { $0.id == id })
    }

    var totalItemCount: Int {
        measurements.count + rulers.count + polygons.count
    }

    /// Live reading displayed in the top header of the Magnifier Loupe while dragging or placing.
    var loupeLiveReadingText: String? {
        if let drag = activeDrag {
            switch drag.kind {
            case .angleHandle(let id, _):
                if let m = measurements.first(where: { $0.id == id }) {
                    return AngleMath.format(
                        degrees: m.displayedAngleDegrees,
                        unit: appearance.unit,
                        decimalPlaces: appearance.decimalPlaces
                    )
                }
            case .rulerHandle(let id, _):
                if let r = rulers.first(where: { $0.id == id }) {
                    return RulerMath.format(
                        pixels: r.pixelLength,
                        unit: appearance.lengthUnit,
                        calibration: appearance.calibration,
                        decimalPlaces: appearance.lengthDecimalPlaces
                    )
                }
            case .polygonHandle(let id, _):
                if let p = polygons.first(where: { $0.id == id }) {
                    return p.isClosed
                        ? PolygonMath.formatArea(pixelArea: p.pixelArea, unit: appearance.lengthUnit, calibration: appearance.calibration, decimalPlaces: appearance.lengthDecimalPlaces)
                        : RulerMath.format(pixels: p.pixelPerimeter, unit: appearance.lengthUnit, calibration: appearance.calibration, decimalPlaces: appearance.lengthDecimalPlaces)
                }
            case .panCanvas:
                return nil
            }
        }
        return nil
    }

    /// True while actively dragging a precision vertex/endpoint or clicking to place — triggers the magnifier loupe.
    var loupeTargetImagePoint: CGPoint? {
        guard appearance.showLoupe else { return nil }
        if let drag = activeDrag {
            switch drag.kind {
            case .angleHandle(let id, let handle):
                guard handle == .vertex || handle == .pointA || handle == .pointB,
                      let m = measurements.first(where: { $0.id == id }) else { return nil }
                switch handle {
                case .vertex: return m.vertex
                case .pointA: return m.pointA
                case .pointB: return m.pointB
                default: return nil
                }
            case .rulerHandle(let id, let handle):
                guard handle == .start || handle == .end,
                      let r = rulers.first(where: { $0.id == id }) else { return nil }
                return handle == .start ? r.start : r.end
            case .polygonHandle(let id, let handle):
                guard case .vertex(let vIdx) = handle,
                      let p = polygons.first(where: { $0.id == id }),
                      p.points.indices.contains(vIdx) else { return nil }
                return p.points[vIdx]
            case .panCanvas:
                return nil
            }
        }
        if isPlacing, let hover = hoverViewPoint, hasImage {
            return activeMagneticSnap?.point ?? viewportTransform.viewToImage(hover)
        }
        return nil
    }

    var loupeAnchorViewPoint: CGPoint? {
        if let drag = activeDrag {
            return drag.currentViewPoint
        }
        if isPlacing {
            return hoverViewPoint
        }
        return nil
    }

    // MARK: - Initialization & Preferences

    init() {
        loadPersistedAppearancePreferences()
    }

    private func loadPersistedAppearancePreferences() {
        guard let data = UserDefaults.standard.data(forKey: Self.appearanceDefaultsKey),
              var decoded = try? JSONDecoder().decode(ProtractorAppearance.self, from: data) else {
            return
        }
        // Always start uncalibrated for a fresh document
        decoded.calibration = .uncalibrated
        self.appearance = decoded
    }

    private func persistAppearancePreferences() {
        var toSave = appearance
        toSave.calibration = .uncalibrated
        if let data = try? JSONEncoder().encode(toSave) {
            UserDefaults.standard.set(data, forKey: Self.appearanceDefaultsKey)
        }
    }

    // MARK: - Toast Helper

    func showToast(_ message: String) {
        toastTask?.cancel()
        statusToast = message
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            self?.statusToast = nil
        }
    }

    // MARK: - History

    private var originalImage: CGImage?
    private var turns = 0
    private var savedState: DocumentSnapshot?
    private var savedAdjustments: ImageAdjustments = .neutral

    private var snapshot: DocumentSnapshot {
        DocumentSnapshot(measurements: measurements, rulers: rulers, polygons: polygons,
                         turns: turns, calibration: appearance.calibration, unit: appearance.lengthUnit)
    }

    var hasUnsavedChanges: Bool {
        hasImage && (snapshot != savedState || adjustments != savedAdjustments)
    }

    private func markSaved() {
        savedState = snapshot
        savedAdjustments = adjustments
    }

    func confirmDiscard() -> Bool {
        guard hasUnsavedChanges else { return true }
        let alert = NSAlert()
        alert.messageText = "Save changes to “\(imageTitle)”?"
        alert.informativeText = "Your measurements and image edits will be lost if you don’t save a workspace."
        alert.addButton(withTitle: "Save…")
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "Discard Changes").hasDestructiveAction = true
        switch alert.runModal() {
        case .alertFirstButtonReturn: return saveSession()
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    func recordUndoCheckpoint() {
        undoStack.append(snapshot)
        if undoStack.count > 60 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    private func restore(_ state: DocumentSnapshot) -> Bool {
        if turns != state.turns {
            guard let image = imageAtRotation(state.turns) else { return false }
            applyRotation(image, turns: state.turns)
        }
        cancelPlacement()
        activeDrag = nil
        selectedAngleHandle = nil
        selectedRulerHandle = nil
        selectedPolygonHandle = nil
        measurements = state.measurements
        rulers = state.rulers
        polygons = state.polygons
        appearance.calibration = state.calibration
        appearance.lengthUnit = state.unit
        reconcileSelection()
        return true
    }

    func undo() {
        if isPlacing { undoPlacementPoint(); return }
        let current = snapshot
        guard let previous = undoStack.last, restore(previous) else { return }
        undoStack.removeLast()
        redoStack.append(current)
        showToast("Undo")
    }

    func undoPlacementPoint() {
        if placementPoints.isEmpty { cancelPlacement() }
        else { placementPoints.removeLast() }
    }

    func redo() {
        let current = snapshot
        guard let next = redoStack.last, restore(next) else { return }
        redoStack.removeLast()
        undoStack.append(current)
        showToast("Redo")
    }

    private func reconcileSelection() {
        switch selection {
        case .angle(let id):
            if !measurements.contains(where: { $0.id == id }) {
                selection = fallbackSelection()
            }
        case .ruler(let id):
            if !rulers.contains(where: { $0.id == id }) {
                selection = fallbackSelection()
            }
        case .polygon(let id):
            if !polygons.contains(where: { $0.id == id }) {
                selection = fallbackSelection()
            }
        case .none:
            break
        }
    }

    private func fallbackSelection() -> ActiveSelection? {
        if let m = measurements.last { return .angle(m.id) }
        if let r = rulers.last { return .ruler(r.id) }
        if let p = polygons.last { return .polygon(p.id) }
        return nil
    }

    // MARK: - Non-Destructive Image Enhancement

    private func rebuildDisplayImage() {
        guard let source = sourceCGImage else {
            cgImage = nil
            nsImage = nil
            return
        }
        let processed = ImageEnhancer.apply(adjustments, to: source)
        cgImage = processed
        nsImage = NSImage(cgImage: processed, size: imageSize)
    }

    func resetAdjustments() {
        adjustments = .neutral
        showToast("Reset image adjustments")
    }

    // MARK: - Image & Session Loading / Saving

    func openImagePanel() {
        let panel = NSOpenPanel()
        panel.title = "Open Image, PDF, or Caliper Workspace"
        var types: [UTType] = [.image, .pdf]
        if let caliperType = UTType(filenameExtension: "caliper") {
            types.append(caliperType)
        }
        if let legacyType = UTType(filenameExtension: "protractor") {
            types.append(legacyType)
        }
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            loadImage(from: url)
        }
    }

    func loadImage(from url: URL) {
        let ext = url.pathExtension.lowercased()
        if ext == "caliper" || ext == "protractor" {
            loadSession(from: url)
            return
        }
        if ext == "pdf" {
            if let cg = renderPDFFirstPage(url: url) {
                if setLoadedImage(cg, title: url.lastPathComponent) { showToast("Opened page 1 of PDF") }
            } else {
                showToast("Could not open the first PDF page")
            }
            return
        }
        guard let image = NSImage(contentsOf: url),
              let cg = normalizeOrientationCGImage(from: url) ?? cgImage(from: image) else {
            showToast("Could not read file")
            return
        }
        setLoadedImage(cg, title: url.lastPathComponent)
    }

    func pasteImageFromClipboard() {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let first = urls.first {
            loadImage(from: first)
            return
        }
        if let image = NSImage(pasteboard: pb), let cg = cgImage(from: image) {
            guard setLoadedImage(cg, title: "Clipboard Image") else { return }
            showToast("Pasted image from clipboard")
            return
        }
        showToast("No image found on clipboard")
    }

    /// Launches macOS's native interactive region capture (`screencapture -i`) and loads the
    /// captured screenshot directly onto the canvas for immediate angle & ruler measurement.
    func captureScreenRegion() {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("caliper-capture-\(UUID().uuidString).png")

        Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = ["-i", "-x", tempURL.path]
            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                await MainActor.run {
                    self.showToast("Screen capture failed: \(error.localizedDescription)")
                }
                return
            }

            let exists = FileManager.default.fileExists(atPath: tempURL.path)
            await MainActor.run {
                NSApp.activate(ignoringOtherApps: true)
                guard exists else { return }
                defer { try? FileManager.default.removeItem(at: tempURL) }
                if let img = NSImage(contentsOf: tempURL), let cg = self.cgImage(from: img) {
                    guard self.setLoadedImage(cg, title: "Screen Capture") else { return }
                    self.showToast("Captured screen region")
                }
            }
        }
    }

    func loadSampleBlueprint() {
        guard let cg = SampleImageGenerator.makeBlueprintSample() else { return }
        let sampleAngle = SampleImageGenerator.sampleInitialMeasurement()
        let sampleRuler = SampleImageGenerator.sampleInitialRuler()
        guard setLoadedImage(
            cg,
            title: "Calibration Blueprint",
            initialMeasurements: [sampleAngle],
            initialRulers: [sampleRuler],
            initialPolygons: []
        ) else { return }
        calibrationInputText = "5.6"
        calibrationInputUnit = .meters
        showToast("Loaded blueprint sample (30° truss + 560 px ruler)")
    }

    @discardableResult
    func setLoadedImage(
        _ cg: CGImage,
        title: String,
        initialMeasurements: [AngleMeasurement]? = nil,
        initialRulers: [RulerMeasurement]? = nil,
        initialPolygons: [PolygonMeasurement]? = nil
    ) -> Bool {
        guard confirmDiscard() else { return false }
        calibrationInputText = ""
        originalImage = cg
        turns = 0
        self.sourceCGImage = cg
        let size = CGSize(width: cg.width, height: cg.height)
        self.imageSize = size
        self.adjustments = .neutral
        self.cgImage = cg
        self.nsImage = NSImage(cgImage: cg, size: size)
        self.imageTitle = title
        self.undoStack.removeAll()
        self.redoStack.removeAll()
        self.placementMode = .none
        self.placementPoints.removeAll()
        self.activeDrag = nil
        self.activeMagneticSnap = nil
        self.appearance.calibration = .uncalibrated

        appearance.lengthUnit = .pixels
        measurements = initialMeasurements ?? []
        nextAngleCounter = measurements.count + 1
        inspectorTab = .inspect
        if let initRulers = initialRulers {
            self.rulers = initRulers
            self.nextRulerCounter = initRulers.count + 1
        } else {
            self.rulers = []
            self.nextRulerCounter = 1
        }

        if let initPolys = initialPolygons {
            self.polygons = initPolys
            self.nextPolygonCounter = initPolys.count + 1
        } else {
            self.polygons = []
            self.nextPolygonCounter = 1
        }

        if let firstAngle = measurements.first {
            self.selection = .angle(firstAngle.id)
        } else if let firstRuler = rulers.first {
            self.selection = .ruler(firstRuler.id)
        } else if let firstPoly = polygons.first {
            self.selection = .polygon(firstPoly.id)
        } else {
            self.selection = nil
        }
        self.selectedAngleHandle = nil
        self.selectedRulerHandle = nil
        self.selectedPolygonHandle = nil
        zoomToFit()
        markSaved()
        return true
    }

    @discardableResult
    func saveSession() -> Bool {
        guard let source = sourceCGImage,
              let pngData = AnnotatedImageExporter.encode(image: source, format: .png) else {
            showToast("Nothing to save")
            return false
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "caliper") ?? .data]
        panel.title = "Save Caliper Workspace"
        let baseName = (imageTitle as NSString).deletingPathExtension
        panel.nameFieldStringValue = "\(baseName).caliper"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return false }

        let doc = ProtractorSessionDocument(
            imageTitle: imageTitle,
            imagePNGData: pngData,
            measurements: measurements,
            rulers: rulers,
            polygons: polygons,
            appearance: appearance,
            adjustments: adjustments
        )
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted]
            let data = try encoder.encode(doc)
            try data.write(to: url, options: .atomic)
            markSaved()
            showToast("Saved \(url.lastPathComponent)")
            return true
        } catch {
            showToast("Save failed: \(error.localizedDescription)")
            return false
        }
    }

    func loadSession(from url: URL) {
        do {
            let data = try Data(contentsOf: url)
            let doc = try JSONDecoder().decode(ProtractorSessionDocument.self, from: data)
            guard doc.isValid else {
                showToast("Invalid or unsupported workspace")
                return
            }
            guard let img = NSImage(data: doc.imagePNGData), let cg = cgImage(from: img) else {
                showToast("Session image corrupted")
                return
            }
            guard setLoadedImage(
                cg,
                title: doc.imageTitle,
                initialMeasurements: doc.measurements,
                initialRulers: doc.rulers,
                initialPolygons: doc.polygons
            ) else { return }
            self.appearance = doc.appearance
            if !appearance.calibration.isCalibrated { appearance.lengthUnit = .pixels }
            self.adjustments = doc.adjustments
            markSaved()
            showToast("Loaded session \(url.lastPathComponent)")
        } catch {
            showToast("Failed to load session: \(error.localizedDescription)")
        }
    }

    // Render from the original so history never retains a bitmap per rotation.
    private func imageAtRotation(_ count: Int) -> CGImage? {
        guard let source = originalImage else { return nil }
        if count == 0 { return source }
        let w = source.width, h = source.height
        let width = count.isMultiple(of: 2) ? w : h
        let height = count.isMultiple(of: 2) ? h : w
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: CGFloat(width) / 2, y: CGFloat(height) / 2)
        ctx.rotate(by: -CGFloat(count) * .pi / 2)
        ctx.interpolationQuality = .none
        ctx.draw(source, in: CGRect(x: -CGFloat(w) / 2, y: -CGFloat(h) / 2, width: CGFloat(w), height: CGFloat(h)))
        return ctx.makeImage()
    }

    private func applyRotation(_ image: CGImage, turns: Int) {
        self.turns = turns
        sourceCGImage = image
        imageSize = CGSize(width: image.width, height: image.height)
        rebuildDisplayImage()
        zoomToFit()
    }

    func rotateImage(clockwise: Bool) {
        let next = (turns + (clockwise ? 1 : 3)) % 4
        guard let source = sourceCGImage, let rotated = imageAtRotation(next) else { return }
        let oldW = source.width, oldH = source.height
        cancelPlacement()
        recordUndoCheckpoint()
        func mapPoint(_ p: CGPoint) -> CGPoint {
            if clockwise {
                return CGPoint(x: CGFloat(oldH) - p.y, y: p.x)
            } else {
                return CGPoint(x: p.y, y: CGFloat(oldW) - p.x)
            }
        }
        let deltaAngle = clockwise ? Double.pi / 2.0 : -Double.pi / 2.0
        for idx in measurements.indices {
            measurements[idx].vertex = mapPoint(measurements[idx].vertex)
            measurements[idx].pointA = mapPoint(measurements[idx].pointA)
            measurements[idx].pointB = mapPoint(measurements[idx].pointB)
            measurements[idx].customBaselineRadians += deltaAngle
        }
        for idx in rulers.indices {
            rulers[idx].start = mapPoint(rulers[idx].start)
            rulers[idx].end = mapPoint(rulers[idx].end)
        }
        for idx in polygons.indices {
            polygons[idx].points = polygons[idx].points.map(mapPoint)
        }

        applyRotation(rotated, turns: next)
        showToast(clockwise ? "Rotated 90° CW" : "Rotated 90° CCW")
    }

    // MARK: - Viewport Controls

    func updateCanvasSize(_ newSize: CGSize) {
        guard newSize.width > 10, newSize.height > 10 else { return }
        let wasFitted = panOffset == .zero && zoom == ViewportTransform.fitZoom(imageSize: imageSize, canvasSize: canvasSize, padding: 68)
        canvasSize = newSize
        if wasFitted && hasImage {
            zoomToFit()
        }
    }

    func zoomToFit() {
        guard hasImage else { return }
        zoom = ViewportTransform.fitZoom(imageSize: imageSize, canvasSize: canvasSize, padding: 68)
        panOffset = .zero
    }

    func zoomToActualSize() {
        guard hasImage else { return }
        zoom = 1.0
        panOffset = .zero
    }

    func zoomIn() {
        zoomBy(factor: 1.25, around: CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5))
    }

    func zoomOut() {
        zoomBy(factor: 0.8, around: CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5))
    }

    func zoomBy(factor: CGFloat, around viewPoint: CGPoint) {
        guard hasImage else { return }
        let updated = viewportTransform.zoomed(to: zoom * factor, around: viewPoint)
        zoom = updated.zoom
        panOffset = updated.panOffset
    }

    func panBy(delta: CGSize) {
        guard hasImage else { return }
        panOffset = CGSize(width: panOffset.width + delta.width, height: panOffset.height + delta.height)
    }

    // MARK: - Angle Management

    func addQuickProtractor() {
        guard hasImage else { return }
        recordUndoCheckpoint()
        cancelPlacement()

        let centerInView = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
        var centerInImage = viewportTransform.viewToImage(centerInView)
        centerInImage.x = min(max(centerInImage.x, 40), max(40, imageSize.width - 40))
        centerInImage.y = min(max(centerInImage.y, 40), max(40, imageSize.height - 40))

        let armLen = max(55, min(220, (appearance.dialRadius * 1.15) / max(zoom, 0.2)))
        let pA = CGPoint(x: centerInImage.x + armLen, y: centerInImage.y)
        let rad = -Double.pi / 4.0
        let pB = AngleMath.point(from: centerInImage, angle: rad, distance: armLen)

        let m = AngleMeasurement(
            name: "Angle \(nextAngleCounter)",
            vertex: centerInImage,
            pointA: pA,
            pointB: pB,
            color: MeasurementColor.paletteColor(at: nextAngleCounter - 1)
        )
        nextAngleCounter += 1
        measurements.append(m)
        selection = .angle(m.id)
        selectedAngleHandle = nil
    }

    func toggleThreePointPlacement() {
        guard hasImage else { return }
        if placementMode == .angleThreePoint {
            cancelPlacement()
        } else {
            placementMode = .angleThreePoint
            placementPoints.removeAll()
            activeDrag = nil
        }
    }

    func deleteMeasurement(id: UUID) {
        guard let idx = measurements.firstIndex(where: { $0.id == id }) else { return }
        recordUndoCheckpoint()
        measurements.remove(at: idx)
        reconcileSelection()
    }

    func toggleReflexOnSelected() {
        guard let idx = selectedMeasurementIndex else { return }
        recordUndoCheckpoint()
        measurements[idx].showReflex.toggle()
    }

    func swapRaysOnSelected() {
        guard let idx = selectedMeasurementIndex else { return }
        recordUndoCheckpoint()
        let tmp = measurements[idx].pointA
        measurements[idx].pointA = measurements[idx].pointB
        measurements[idx].pointB = tmp
    }

    func levelRayAOnSelected() {
        guard let idx = selectedMeasurementIndex, !measurements[idx].isLocked else { return }
        recordUndoCheckpoint()
        let v = measurements[idx].vertex
        let dist = max(measurements[idx].rayALength, 40)
        let goingRight = measurements[idx].pointA.x >= v.x
        measurements[idx].pointA = CGPoint(x: v.x + (goingRight ? dist : -dist), y: v.y)
        showToast("Aligned Ray A to horizontal")
    }

    // MARK: - Ruler Management

    func addQuickRuler() {
        guard hasImage else { return }
        recordUndoCheckpoint()
        cancelPlacement()

        let centerInView = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
        var centerInImage = viewportTransform.viewToImage(centerInView)
        centerInImage.x = min(max(centerInImage.x, 40), max(40, imageSize.width - 40))
        centerInImage.y = min(max(centerInImage.y, 40), max(40, imageSize.height - 40))

        let halfSpan = max(55, min(260, 140.0 / max(zoom, 0.2)))
        let r = RulerMeasurement(
            name: "Ruler \(nextRulerCounter)",
            start: CGPoint(x: centerInImage.x - halfSpan, y: centerInImage.y),
            end: CGPoint(x: centerInImage.x + halfSpan, y: centerInImage.y),
            color: MeasurementColor.paletteColor(at: nextRulerCounter)
        )
        nextRulerCounter += 1
        rulers.append(r)
        selection = .ruler(r.id)
        selectedRulerHandle = nil
    }

    func toggleTwoPointRulerPlacement() {
        guard hasImage else { return }
        if placementMode == .rulerTwoPoint {
            cancelPlacement()
        } else {
            placementMode = .rulerTwoPoint
            placementPoints.removeAll()
            activeDrag = nil
        }
    }

    func deleteRuler(id: UUID) {
        guard let idx = rulers.firstIndex(where: { $0.id == id }) else { return }
        recordUndoCheckpoint()
        rulers.remove(at: idx)
        reconcileSelection()
    }

    func flipSelectedRulerSide() {
        guard let idx = selectedRulerIndex else { return }
        recordUndoCheckpoint()
        rulers[idx].flipSide.toggle()
    }

    func levelSelectedRulerHorizontal() {
        guard let idx = selectedRulerIndex, !rulers[idx].isLocked else { return }
        recordUndoCheckpoint()
        let s = rulers[idx].start
        let len = max(CGFloat(rulers[idx].pixelLength), 20)
        let right = rulers[idx].end.x >= s.x
        rulers[idx].end = CGPoint(x: s.x + (right ? len : -len), y: s.y)
        showToast("Snapped ruler horizontal")
    }

    func levelSelectedRulerVertical() {
        guard let idx = selectedRulerIndex, !rulers[idx].isLocked else { return }
        recordUndoCheckpoint()
        let s = rulers[idx].start
        let len = max(CGFloat(rulers[idx].pixelLength), 20)
        let down = rulers[idx].end.y >= s.y
        rulers[idx].end = CGPoint(x: s.x, y: s.y + (down ? len : -len))
        showToast("Snapped ruler vertical")
    }

    func calibrateScaleFromSelectedRuler(knownValue: Double, unit: LengthUnit) {
        guard let r = selectedRuler,
              let cal = ScaleCalibration.fromReference(
                  pixelLength: r.pixelLength,
                  knownValue: knownValue,
                  unit: unit
              ) else {
            showToast("Enter a positive length & physical unit to calibrate")
            return
        }
        recordUndoCheckpoint()
        appearance.calibration = cal
        appearance.lengthUnit = unit
        showToast("Scale calibrated: \(cal.referenceDescription ?? "")")
    }

    func resetScaleCalibration() {
        recordUndoCheckpoint()
        appearance.calibration = .uncalibrated
        appearance.lengthUnit = .pixels
        showToast("Reset scale to pixels")
    }

    // MARK: - Polygon / Area Management

    func togglePolygonPlacement() {
        guard hasImage else { return }
        if placementMode == .polygonMultiPoint {
            finishPolygonPlacement(closed: true)
        } else {
            placementMode = .polygonMultiPoint
            placementPoints.removeAll()
            activeDrag = nil
        }
    }

    func finishPolygonPlacement(closed: Bool) {
        guard placementMode == .polygonMultiPoint else { return }
        guard placementPoints.count >= (closed ? 3 : 2) else {
            cancelPlacement()
            return
        }
        recordUndoCheckpoint()
        let p = PolygonMeasurement(
            name: closed ? "Area \(nextPolygonCounter)" : "Path \(nextPolygonCounter)",
            points: placementPoints,
            isClosed: closed,
            color: MeasurementColor.paletteColor(at: nextPolygonCounter + 2)
        )
        nextPolygonCounter += 1
        polygons.append(p)
        selection = .polygon(p.id)
        selectedPolygonHandle = nil
        cancelPlacement()
        if closed {
            let areaStr = PolygonMath.formatArea(
                pixelArea: p.pixelArea,
                unit: appearance.lengthUnit,
                calibration: appearance.calibration,
                decimalPlaces: appearance.lengthDecimalPlaces
            )
            showToast("Measured area \(areaStr)")
        } else {
            let perimStr = RulerMath.format(
                pixels: p.pixelPerimeter,
                unit: appearance.lengthUnit,
                calibration: appearance.calibration,
                decimalPlaces: appearance.lengthDecimalPlaces
            )
            showToast("Measured path \(perimStr)")
        }
    }

    func deletePolygon(id: UUID) {
        guard let idx = polygons.firstIndex(where: { $0.id == id }) else { return }
        recordUndoCheckpoint()
        polygons.remove(at: idx)
        reconcileSelection()
    }

    // MARK: - Unified Selection Operations

    func cancelPlacement() {
        placementMode = .none
        placementPoints.removeAll()
        activeMagneticSnap = nil
    }

    func deleteSelectedItem() {
        switch selection {
        case .angle(let id):
            deleteMeasurement(id: id)
        case .ruler(let id):
            deleteRuler(id: id)
        case .polygon(let id):
            deletePolygon(id: id)
        case .none:
            break
        }
    }

    func duplicateSelectedItem() {
        let offset = max(24, 30 / max(zoom, 0.25))
        switch selection {
        case .angle(let id):
            guard var copy = measurements.first(where: { $0.id == id }) else { return }
            recordUndoCheckpoint()
            copy.id = UUID()
            copy.name = "Angle \(nextAngleCounter)"
            copy.color = MeasurementColor.paletteColor(at: nextAngleCounter - 1)
            copy.isLocked = false
            copy.translate(by: CGSize(width: offset, height: offset))
            nextAngleCounter += 1
            measurements.append(copy)
            selection = .angle(copy.id)

        case .ruler(let id):
            guard var copy = rulers.first(where: { $0.id == id }) else { return }
            recordUndoCheckpoint()
            copy.id = UUID()
            copy.name = "Ruler \(nextRulerCounter)"
            copy.color = MeasurementColor.paletteColor(at: nextRulerCounter)
            copy.isLocked = false
            copy.translate(by: CGSize(width: offset, height: offset))
            nextRulerCounter += 1
            rulers.append(copy)
            selection = .ruler(copy.id)

        case .polygon(let id):
            guard var copy = polygons.first(where: { $0.id == id }) else { return }
            recordUndoCheckpoint()
            copy.id = UUID()
            copy.name = "Area \(nextPolygonCounter)"
            copy.color = MeasurementColor.paletteColor(at: nextPolygonCounter + 2)
            copy.isLocked = false
            copy.translate(by: CGSize(width: offset, height: offset))
            nextPolygonCounter += 1
            polygons.append(copy)
            selection = .polygon(copy.id)

        case .none:
            break
        }
    }

    func clearAllMeasurements() {
        guard totalItemCount > 0 else { return }
        recordUndoCheckpoint()
        measurements.removeAll()
        rulers.removeAll()
        polygons.removeAll()
        selection = nil
        selectedAngleHandle = nil
        selectedRulerHandle = nil
        selectedPolygonHandle = nil
    }

    func nudgeSelected(dx: CGFloat, dy: CGFloat) {
        switch selection {
        case .angle:
            guard let idx = selectedMeasurementIndex, !measurements[idx].isLocked else { return }
            recordUndoCheckpoint()
            switch selectedAngleHandle {
            case .vertex:
                measurements[idx].vertex.x += dx
                measurements[idx].vertex.y += dy
            case .pointA:
                measurements[idx].pointA.x += dx
                measurements[idx].pointA.y += dy
            case .pointB:
                measurements[idx].pointB.x += dx
                measurements[idx].pointB.y += dy
            case .body, .rotationHandle, .none:
                measurements[idx].translate(by: CGSize(width: dx, height: dy))
            }

        case .ruler:
            guard let idx = selectedRulerIndex, !rulers[idx].isLocked else { return }
            recordUndoCheckpoint()
            switch selectedRulerHandle {
            case .start:
                rulers[idx].start.x += dx
                rulers[idx].start.y += dy
            case .end:
                rulers[idx].end.x += dx
                rulers[idx].end.y += dy
            case .body, .none:
                rulers[idx].translate(by: CGSize(width: dx, height: dy))
            }

        case .polygon:
            guard let idx = selectedPolygonIndex, !polygons[idx].isLocked else { return }
            recordUndoCheckpoint()
            if case .vertex(let vIdx) = selectedPolygonHandle, polygons[idx].points.indices.contains(vIdx) {
                polygons[idx].points[vIdx].x += dx
                polygons[idx].points[vIdx].y += dy
            } else {
                polygons[idx].translate(by: CGSize(width: dx, height: dy))
            }

        case .none:
            break
        }
    }

    // MARK: - Magnetic Edge/Corner Snapping Helper

    private func applyMagneticSnapIfEnabled(rawImagePoint: CGPoint) -> CGPoint {
        guard isMagneticSnapActive, let img = cgImage else {
            activeMagneticSnap = nil
            return rawImagePoint
        }
        // Adapt search radius slightly to zoom so magnetic feel is consistent on screen
        let radiusPx = max(6, min(20, Int((14.0 / max(zoom, 0.35)).rounded())))
        if let snap = ImageEdgeSnapper.snap(near: rawImagePoint, in: img, searchRadius: radiusPx) {
            activeMagneticSnap = snap
            return snap.point
        }
        activeMagneticSnap = nil
        return rawImagePoint
    }

    // MARK: - Pointer & Gesture Handling

    func handleMouseMoved(viewPoint: CGPoint) {
        hoverViewPoint = viewPoint
        guard hasImage else {
            hoverTarget = nil
            activeMagneticSnap = nil
            return
        }
        if isPlacing {
            hoverTarget = nil
            let rawImg = viewportTransform.viewToImage(viewPoint)
            _ = applyMagneticSnapIfEnabled(rawImagePoint: rawImg)
            return
        }
        activeMagneticSnap = nil
        hoverTarget = hitTestTopTarget(at: viewPoint)
    }

    func handleMouseExited() {
        hoverViewPoint = nil
        hoverTarget = nil
        activeMagneticSnap = nil
    }

    func handleMouseDown(viewPoint: CGPoint, modifierFlags: NSEvent.ModifierFlags, clickCount: Int) {
        guard hasImage else { return }
        isShiftHeld = modifierFlags.contains(.shift)
        isOptionHeld = modifierFlags.contains(.option)

        // Spacebar held -> pan canvas
        if isSpaceHeld {
            activeDrag = DragSession(
                kind: .panCanvas,
                startViewPoint: viewPoint,
                lastViewPoint: viewPoint,
                currentViewPoint: viewPoint,
                currentImagePoint: viewportTransform.viewToImage(viewPoint),
                initialPanOffset: panOffset,
                initialMeasurement: nil,
                initialRuler: nil,
                initialPolygon: nil
            )
            return
        }

        // 1. Click-to-place workflows
        switch placementMode {
        case .angleThreePoint:
            let rawImagePt = applyMagneticSnapIfEnabled(rawImagePoint: viewportTransform.viewToImage(viewPoint))
            let finalImagePt: CGPoint
            if placementPoints.count >= 1, let snapDeg = effectiveSnapDegrees(shiftHeld: isShiftHeld) {
                let ref = placementPoints.count == 2
                    ? AngleMath.screenAngle(from: placementPoints[0], to: placementPoints[1])
                    : 0
                finalImagePt = AngleMath.snapPoint(rawImagePt, around: placementPoints[0], incrementDegrees: snapDeg, referenceRadians: ref)
            } else {
                finalImagePt = rawImagePt
            }

            placementPoints.append(finalImagePt)
            if placementPoints.count == 3 {
                recordUndoCheckpoint()
                let m = AngleMeasurement(
                    name: "Angle \(nextAngleCounter)",
                    vertex: placementPoints[0],
                    pointA: placementPoints[1],
                    pointB: placementPoints[2],
                    color: MeasurementColor.paletteColor(at: nextAngleCounter - 1)
                )
                nextAngleCounter += 1
                measurements.append(m)
                selection = .angle(m.id)
                selectedAngleHandle = .pointB
                cancelPlacement()
                showToast("Measured \(AngleMath.format(degrees: m.displayedAngleDegrees, unit: appearance.unit, decimalPlaces: appearance.decimalPlaces))")
            }
            return

        case .rulerTwoPoint:
            let rawImagePt = applyMagneticSnapIfEnabled(rawImagePoint: viewportTransform.viewToImage(viewPoint))
            let finalImagePt: CGPoint
            if placementPoints.count == 1, let snapDeg = effectiveSnapDegrees(shiftHeld: isShiftHeld) {
                finalImagePt = AngleMath.snapPoint(rawImagePt, around: placementPoints[0], incrementDegrees: snapDeg, referenceRadians: 0)
            } else {
                finalImagePt = rawImagePt
            }

            placementPoints.append(finalImagePt)
            if placementPoints.count == 2 {
                recordUndoCheckpoint()
                let r = RulerMeasurement(
                    name: "Ruler \(nextRulerCounter)",
                    start: placementPoints[0],
                    end: placementPoints[1],
                    color: MeasurementColor.paletteColor(at: nextRulerCounter)
                )
                nextRulerCounter += 1
                rulers.append(r)
                selection = .ruler(r.id)
                selectedRulerHandle = .end
                cancelPlacement()
                let formatted = RulerMath.format(
                    pixels: r.pixelLength,
                    unit: appearance.lengthUnit,
                    calibration: appearance.calibration,
                    decimalPlaces: appearance.lengthDecimalPlaces
                )
                showToast("Measured \(formatted)")
            }
            return

        case .polygonMultiPoint:
            // Clicking near the starting point with >= 3 vertices closes the polygon
            if placementPoints.count >= 3 {
                let firstView = viewportTransform.imageToView(placementPoints[0])
                if AngleMath.distance(viewPoint, firstView) <= 16 {
                    finishPolygonPlacement(closed: true)
                    return
                }
            }
            if clickCount == 2 && placementPoints.count >= 3 {
                finishPolygonPlacement(closed: true)
                return
            }

            let rawImagePt = applyMagneticSnapIfEnabled(rawImagePoint: viewportTransform.viewToImage(viewPoint))
            let finalImagePt: CGPoint
            if let lastPt = placementPoints.last, let snapDeg = effectiveSnapDegrees(shiftHeld: isShiftHeld) {
                finalImagePt = AngleMath.snapPoint(rawImagePt, around: lastPt, incrementDegrees: snapDeg, referenceRadians: 0)
            } else {
                finalImagePt = rawImagePt
            }
            placementPoints.append(finalImagePt)
            return

        case .none:
            break
        }

        // 3. Hit-test measurements (selected takes priority)
        if let hit = hitTestTopTarget(at: viewPoint) {
            switch hit {
            case .angle(let id, let handle):
                guard let m = measurements.first(where: { $0.id == id }) else { return }
                selection = .angle(id)
                selectedAngleHandle = handle
                selectedRulerHandle = nil
                selectedPolygonHandle = nil
                if !m.isLocked {
                    activeDrag = DragSession(
                        kind: .angleHandle(id: id, handle: handle),
                        startViewPoint: viewPoint,
                        lastViewPoint: viewPoint,
                        currentViewPoint: viewPoint,
                        currentImagePoint: viewportTransform.viewToImage(viewPoint),
                        initialPanOffset: panOffset,
                        initialMeasurement: m,
                        initialRuler: nil,
                        initialPolygon: nil
                    )
                } else {
                    showToast("\(m.name) is locked")
                }

            case .ruler(let id, let handle):
                guard let r = rulers.first(where: { $0.id == id }) else { return }
                selection = .ruler(id)
                selectedRulerHandle = handle
                selectedAngleHandle = nil
                selectedPolygonHandle = nil
                if !r.isLocked {
                    activeDrag = DragSession(
                        kind: .rulerHandle(id: id, handle: handle),
                        startViewPoint: viewPoint,
                        lastViewPoint: viewPoint,
                        currentViewPoint: viewPoint,
                        currentImagePoint: viewportTransform.viewToImage(viewPoint),
                        initialPanOffset: panOffset,
                        initialMeasurement: nil,
                        initialRuler: r,
                        initialPolygon: nil
                    )
                } else {
                    showToast("\(r.name) is locked")
                }

            case .polygon(let id, let handle):
                guard let p = polygons.first(where: { $0.id == id }) else { return }
                selection = .polygon(id)
                selectedPolygonHandle = handle
                selectedAngleHandle = nil
                selectedRulerHandle = nil
                if !p.isLocked {
                    activeDrag = DragSession(
                        kind: .polygonHandle(id: id, handle: handle),
                        startViewPoint: viewPoint,
                        lastViewPoint: viewPoint,
                        currentViewPoint: viewPoint,
                        currentImagePoint: viewportTransform.viewToImage(viewPoint),
                        initialPanOffset: panOffset,
                        initialMeasurement: nil,
                        initialRuler: nil,
                        initialPolygon: p
                    )
                } else {
                    showToast("\(p.name) is locked")
                }
            }
            return
        }

        // 4. Double-click empty area -> fit image to window
        if clickCount == 2 {
            zoomToFit()
            return
        }

        // 5. Drag empty area -> pan canvas
        activeDrag = DragSession(
            kind: .panCanvas,
            startViewPoint: viewPoint,
            lastViewPoint: viewPoint,
            currentViewPoint: viewPoint,
            currentImagePoint: viewportTransform.viewToImage(viewPoint),
            initialPanOffset: panOffset,
            initialMeasurement: nil,
            initialRuler: nil,
            initialPolygon: nil
        )
    }

    func handleMouseDragged(viewPoint: CGPoint, modifierFlags: NSEvent.ModifierFlags) {
        isShiftHeld = modifierFlags.contains(.shift)
        isOptionHeld = modifierFlags.contains(.option)
        hoverViewPoint = viewPoint
        guard var session = activeDrag else { return }

        let rawImagePt = viewportTransform.viewToImage(viewPoint)
        if session.kind != .panCanvas && !session.recordedDrag {
            recordUndoCheckpoint()
            session.recordedDrag = true
        }
        session.currentViewPoint = viewPoint
        session.currentImagePoint = rawImagePt

        switch session.kind {
        case .panCanvas:
            activeMagneticSnap = nil
            let dx = viewPoint.x - session.startViewPoint.x
            let dy = viewPoint.y - session.startViewPoint.y
            panOffset = CGSize(
                width: session.initialPanOffset.width + dx,
                height: session.initialPanOffset.height + dy
            )

        case .angleHandle(let measurementID, let handle):
            guard let idx = measurements.firstIndex(where: { $0.id == measurementID }),
                  let initial = session.initialMeasurement else { break }

            let snapDeg = effectiveSnapDegrees(shiftHeld: isShiftHeld)

            switch handle {
            case .vertex:
                measurements[idx].vertex = applyMagneticSnapIfEnabled(rawImagePoint: rawImagePt)

            case .pointA:
                let snappedPt = applyMagneticSnapIfEnabled(rawImagePoint: rawImagePt)
                let vertex = measurements[idx].vertex
                if let snapDeg {
                    let ref = measurements[idx].baselineMode == .horizontal ? 0 : measurements[idx].rayBAngleRadians
                    measurements[idx].pointA = AngleMath.snapPoint(snappedPt, around: vertex, incrementDegrees: snapDeg, referenceRadians: ref)
                } else {
                    measurements[idx].pointA = snappedPt
                }

            case .pointB:
                let snappedPt = applyMagneticSnapIfEnabled(rawImagePoint: rawImagePt)
                let vertex = measurements[idx].vertex
                if let snapDeg {
                    let ref = measurements[idx].effectiveBaselineRadians
                    measurements[idx].pointB = AngleMath.snapPoint(snappedPt, around: vertex, incrementDegrees: snapDeg, referenceRadians: ref)
                } else {
                    measurements[idx].pointB = snappedPt
                }

            case .rotationHandle:
                activeMagneticSnap = nil
                let vertex = measurements[idx].vertex
                var angle = AngleMath.screenAngle(from: vertex, to: rawImagePt)
                if let snapDeg {
                    let incRad = snapDeg * .pi / 180.0
                    angle = (angle / incRad).rounded() * incRad
                }
                measurements[idx].baselineMode = .custom
                measurements[idx].customBaselineRadians = angle

            case .body:
                activeMagneticSnap = nil
                let startImage = viewportTransform.viewToImage(session.startViewPoint)
                let delta = CGSize(width: rawImagePt.x - startImage.x, height: rawImagePt.y - startImage.y)
                var moved = initial
                moved.translate(by: delta)
                measurements[idx] = moved
            }

        case .rulerHandle(let rulerID, let handle):
            guard let idx = rulers.firstIndex(where: { $0.id == rulerID }),
                  let initial = session.initialRuler else { break }

            let snapDeg = effectiveSnapDegrees(shiftHeld: isShiftHeld)

            switch handle {
            case .start:
                let snappedPt = applyMagneticSnapIfEnabled(rawImagePoint: rawImagePt)
                let anchor = rulers[idx].end
                if let snapDeg {
                    rulers[idx].start = AngleMath.snapPoint(snappedPt, around: anchor, incrementDegrees: snapDeg, referenceRadians: 0)
                } else {
                    rulers[idx].start = snappedPt
                }

            case .end:
                let snappedPt = applyMagneticSnapIfEnabled(rawImagePoint: rawImagePt)
                let anchor = rulers[idx].start
                if let snapDeg {
                    rulers[idx].end = AngleMath.snapPoint(snappedPt, around: anchor, incrementDegrees: snapDeg, referenceRadians: 0)
                } else {
                    rulers[idx].end = snappedPt
                }

            case .body:
                activeMagneticSnap = nil
                let startImage = viewportTransform.viewToImage(session.startViewPoint)
                let delta = CGSize(width: rawImagePt.x - startImage.x, height: rawImagePt.y - startImage.y)
                var moved = initial
                moved.translate(by: delta)
                rulers[idx] = moved
            }

        case .polygonHandle(let polyID, let handle):
            guard let idx = polygons.firstIndex(where: { $0.id == polyID }),
                  let initial = session.initialPolygon else { break }

            switch handle {
            case .vertex(let vIdx):
                guard polygons[idx].points.indices.contains(vIdx) else { break }
                polygons[idx].points[vIdx] = applyMagneticSnapIfEnabled(rawImagePoint: rawImagePt)

            case .body:
                activeMagneticSnap = nil
                let startImage = viewportTransform.viewToImage(session.startViewPoint)
                let delta = CGSize(width: rawImagePt.x - startImage.x, height: rawImagePt.y - startImage.y)
                var moved = initial
                moved.translate(by: delta)
                polygons[idx] = moved
            }
        }

        session.lastViewPoint = viewPoint
        activeDrag = session
    }

    func handleMouseUp() {
        activeDrag = nil
        if !isPlacing {
            activeMagneticSnap = nil
        }
    }

    private func effectiveSnapDegrees(shiftHeld: Bool) -> Double? {
        if shiftHeld {
            return appearance.snapIncrement == .off ? 5.0 : appearance.snapIncrement.rawValue
        }
        return appearance.snapIncrement == .off ? nil : appearance.snapIncrement.rawValue
    }

    func hitTestTopTarget(at viewPoint: CGPoint) -> CanvasHitTarget? {
        let tf = viewportTransform

        // 1. Currently selected item takes top priority
        switch selection {
        case .angle(let id):
            if let selected = measurements.first(where: { $0.id == id }),
               let handle = AngleMath.hitTest(
                   viewPoint: viewPoint,
                   measurement: selected,
                   isSelected: true,
                   transform: tf,
                   dialRadius: appearance.dialRadius,
                   dialStyle: appearance.dialStyle
               ) {
                return .angle(id: id, handle: handle)
            }
        case .ruler(let id):
            if let selected = rulers.first(where: { $0.id == id }),
               let handle = RulerMath.hitTest(
                   viewPoint: viewPoint,
                   ruler: selected,
                   isSelected: true,
                   transform: tf,
                   bandWidth: appearance.rulerBandWidth,
                   style: appearance.rulerStyle
               ) {
                return .ruler(id: id, handle: handle)
            }
        case .polygon(let id):
            if let selected = polygons.first(where: { $0.id == id }),
               let handle = PolygonMath.hitTest(viewPoint: viewPoint, polygon: selected, transform: tf) {
                return .polygon(id: id, handle: handle)
            }
        case .none:
            break
        }

        // 2. Check other rulers
        for r in rulers.reversed() where r.id != selectedRulerID {
            if let handle = RulerMath.hitTest(
                viewPoint: viewPoint,
                ruler: r,
                isSelected: false,
                transform: tf,
                bandWidth: appearance.rulerBandWidth,
                style: appearance.rulerStyle
            ) {
                return .ruler(id: r.id, handle: handle)
            }
        }

        // 3. Check other angles
        for m in measurements.reversed() where m.id != selectedMeasurementID {
            if let handle = AngleMath.hitTest(
                viewPoint: viewPoint,
                measurement: m,
                isSelected: false,
                transform: tf,
                dialRadius: appearance.dialRadius,
                dialStyle: appearance.dialStyle
            ) {
                return .angle(id: m.id, handle: handle)
            }
        }

        // 4. Check other polygons
        for p in polygons.reversed() where p.id != selectedPolygonID {
            if let handle = PolygonMath.hitTest(viewPoint: viewPoint, polygon: p, transform: tf) {
                return .polygon(id: p.id, handle: handle)
            }
        }

        return nil
    }

    // MARK: - Clipboard, Report & Image Export

    func copySelectedReadingToClipboard() {
        let formatted: String
        switch selection {
        case .angle:
            guard let m = selectedMeasurement else { return }
            formatted = AngleMath.format(
                degrees: m.displayedAngleDegrees,
                unit: appearance.unit,
                decimalPlaces: appearance.decimalPlaces
            )
        case .ruler:
            guard let r = selectedRuler else { return }
            formatted = RulerMath.format(
                pixels: r.pixelLength,
                unit: appearance.lengthUnit,
                calibration: appearance.calibration,
                decimalPlaces: appearance.lengthDecimalPlaces
            )
        case .polygon:
            guard let p = selectedPolygon else { return }
            formatted = p.isClosed
                ? PolygonMath.formatArea(pixelArea: p.pixelArea, unit: appearance.lengthUnit, calibration: appearance.calibration, decimalPlaces: appearance.lengthDecimalPlaces)
                : RulerMath.format(pixels: p.pixelPerimeter, unit: appearance.lengthUnit, calibration: appearance.calibration, decimalPlaces: appearance.lengthDecimalPlaces)
        case .none:
            return
        }

        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(formatted, forType: .string)
        showToast("Copied \(formatted)")
    }

    func copyMarkdownReportToClipboard() {
        guard totalItemCount > 0 else {
            showToast("No measurements to report")
            return
        }
        let md = MeasurementReportExporter.makeMarkdown(
            imageTitle: imageTitle,
            measurements: measurements,
            rulers: rulers,
            polygons: polygons,
            appearance: appearance
        )
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(md, forType: .string)
        showToast("Copied Markdown report to clipboard")
    }

    func exportCSVReport() {
        guard totalItemCount > 0 else {
            showToast("No measurements to export")
            return
        }
        let panel = NSSavePanel()
        panel.title = "Export Measurement Report (CSV)"
        let baseName = (imageTitle as NSString).deletingPathExtension
        panel.nameFieldStringValue = "\(baseName)-measurements.csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let csv = MeasurementReportExporter.makeCSV(
            imageTitle: imageTitle,
            measurements: measurements,
            rulers: rulers,
            polygons: polygons,
            appearance: appearance
        )
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            showToast("Exported \(url.lastPathComponent)")
        } catch {
            showToast("CSV export error: \(error.localizedDescription)")
        }
    }

    func copyAnnotatedImageToClipboard() {
        guard let source = cgImage,
              let rendered = AnnotatedImageExporter.renderAnnotatedImage(
                  baseImage: source,
                  measurements: measurements,
                  selectedMeasurementID: selectedMeasurementID,
                  rulers: rulers,
                  selectedRulerID: selectedRulerID,
                  polygons: polygons,
                  selectedPolygonID: selectedPolygonID,
                  appearance: appearance
              ),
              let pngData = AnnotatedImageExporter.encode(image: rendered, format: .png) else {
            showToast("Failed to render image")
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(pngData, forType: .png)
        showToast("Copied annotated image")
    }

    func exportAnnotatedImage() {
        guard let source = cgImage else { return }
        let panel = NSSavePanel()
        panel.title = "Export Annotated Image"
        let baseName = (imageTitle as NSString).deletingPathExtension
        panel.nameFieldStringValue = "\(baseName)-measured.png"
        panel.allowedContentTypes = [.png, .jpeg]
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let url = panel.url else { return }
        let ext = url.pathExtension.lowercased()
        let format: ExportFormat = (ext == "jpg" || ext == "jpeg") ? .jpeg : .png

        guard let rendered = AnnotatedImageExporter.renderAnnotatedImage(
            baseImage: source,
            measurements: measurements,
            selectedMeasurementID: selectedMeasurementID,
            rulers: rulers,
            selectedRulerID: selectedRulerID,
            polygons: polygons,
            selectedPolygonID: selectedPolygonID,
            appearance: appearance
        ),
        let data = AnnotatedImageExporter.encode(image: rendered, format: format) else {
            showToast("Export failed")
            return
        }

        do {
            try data.write(to: url, options: .atomic)
            showToast("Saved \(url.lastPathComponent)")
        } catch {
            showToast("Save error: \(error.localizedDescription)")
        }
    }

    // MARK: - Image Decoding Helpers

    private func normalizeOrientationCGImage(from url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let w = props[kCGImagePropertyPixelWidth] as? Int,
           let h = props[kCGImagePropertyPixelHeight] as? Int {
            var fullOpts = options
            fullOpts[kCGImageSourceThumbnailMaxPixelSize] = max(w, h)
            if let oriented = CGImageSourceCreateThumbnailAtIndex(source, 0, fullOpts as CFDictionary) {
                return oriented
            }
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private func cgImage(from nsImage: NSImage) -> CGImage? {
        var rect = CGRect(origin: .zero, size: nsImage.size)
        return nsImage.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    private func renderPDFFirstPage(url: URL) -> CGImage? {
        guard let doc = PDFDocument(url: url),
              let page = doc.page(at: 0) else { return nil }
        let bounds = page.bounds(for: .mediaBox)
        guard bounds.width.isFinite, bounds.height.isFinite, bounds.width > 0, bounds.height > 0 else { return nil }
        let scale = min(2.5, 8192 / max(bounds.width, bounds.height))
        let width = max(1, Int(bounds.width * scale))
        let height = max(1, Int(bounds.height * scale))
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.scaleBy(x: scale, y: scale)
        page.draw(with: .mediaBox, to: ctx)
        return ctx.makeImage()
    }
}
