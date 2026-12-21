import AppKit
import ProtractorCore
import SwiftUI
import UniformTypeIdentifiers

/// Transparent native AppKit interaction layer over the SwiftUI Canvas.
/// Provides silky trackpad pinch-to-zoom, two-finger pan, mouse-wheel zoom,
/// live hover tracking, pixel-nudge arrow keys, context menus, and file drag-and-drop.
struct CanvasInteractionOverlay: NSViewRepresentable {
    var viewModel: AppViewModel

    func makeNSView(context: Context) -> ProtractorInteractionNSView {
        let view = ProtractorInteractionNSView(frame: .zero)
        view.viewModel = viewModel
        return view
    }

    func updateNSView(_ nsView: ProtractorInteractionNSView, context: Context) {
        nsView.viewModel = viewModel
        nsView.window?.isDocumentEdited = viewModel.hasUnsavedChanges
        nsView.updateCursor()
    }
}

final class ProtractorInteractionNSView: NSView {
    weak var viewModel: AppViewModel?
    private let closeGuard = WorkspaceCloseGuard()

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window, window.delegate !== closeGuard else { return }
        closeGuard.original = window.delegate
        closeGuard.model = viewModel
        window.delegate = closeGuard
    }

    private var trackingArea: NSTrackingArea?
    private var middlePanLastPoint: CGPoint?


    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL, .tiff, .png])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL, .tiff, .png])
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    // MARK: - Pointer Events

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        viewModel?.handleMouseMoved(viewPoint: pt)
        updateCursor()
    }

    override func mouseExited(with event: NSEvent) {
        viewModel?.handleMouseExited()
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let pt = convert(event.locationInWindow, from: nil)
        viewModel?.handleMouseDown(
            viewPoint: pt,
            modifierFlags: event.modifierFlags,
            clickCount: event.clickCount
        )
        updateCursor()
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        viewModel?.handleMouseDragged(viewPoint: pt, modifierFlags: event.modifierFlags)
        updateCursor()
    }

    override func mouseUp(with event: NSEvent) {
        viewModel?.handleMouseUp()
        updateCursor()
    }

    // Middle mouse button pan
    override func otherMouseDown(with event: NSEvent) {
        middlePanLastPoint = convert(event.locationInWindow, from: nil)
        NSCursor.closedHand.set()
    }

    override func otherMouseDragged(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if let last = middlePanLastPoint {
            viewModel?.panBy(delta: CGSize(width: pt.x - last.x, height: pt.y - last.y))
        }
        middlePanLastPoint = pt
    }

    override func otherMouseUp(with event: NSEvent) {
        middlePanLastPoint = nil
        updateCursor()
    }

    // MARK: - Trackpad Pinch & Scroll Zoom / Pan

    override func magnify(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let factor = max(0.5, min(2.0, 1.0 + event.magnification))
        viewModel?.zoomBy(factor: factor, around: pt)
    }

    override func scrollWheel(with event: NSEvent) {
        guard let vm = viewModel, vm.hasImage else { return }
        let pt = convert(event.locationInWindow, from: nil)

        let isZoomGesture = event.modifierFlags.contains(.command)
            || event.modifierFlags.contains(.option)
            || !event.hasPreciseScrollingDeltas

        if isZoomGesture {
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.01 : event.scrollingDeltaY * 0.08
            let factor = pow(1.8, delta)
            vm.zoomBy(factor: factor, around: pt)
        } else {
            // Smooth two-finger trackpad panning
            vm.panBy(delta: CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY))
        }
    }

    // MARK: - Keyboard Interaction (Canvas Focused)

    override func keyDown(with event: NSEvent) {
        guard let vm = viewModel else {
            super.keyDown(with: event)
            return
        }

        // Escape cancels placement mode
        if event.keyCode == 53 {
            if vm.isPlacing {
                vm.cancelPlacement()
                updateCursor()
                return
            }
        }

        // Return / Enter finishes polygon/area placement
        if event.keyCode == 36 || event.keyCode == 76 {
            if vm.placementMode == .polygonMultiPoint {
                vm.finishPolygonPlacement(closed: vm.placementPoints.count >= 3)
                updateCursor()
                return
            }
        }

        // Single-key tool shortcuts when no modifier is held
        if event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
           let chars = event.charactersIgnoringModifiers?.lowercased() {
            switch chars {
            case "m":
                vm.appearance.magneticEdgeSnap.toggle()
                vm.showToast(vm.appearance.magneticEdgeSnap ? "Magnetic Edge Snap ON" : "Magnetic Edge Snap OFF")
                return
            case "v":
                if vm.isPlacing {
                    vm.cancelPlacement()
                    updateCursor()
                    return
                }
            default:
                break
            }
        }

        // Spacebar activates temporary pan mode
        if event.keyCode == 49 && !event.isARepeat {
            vm.isSpaceHeld = true
            updateCursor()
            return
        }

        // Delete / Forward Delete removes selected angle, ruler, or polygon
        if event.keyCode == 51 || event.keyCode == 117 {
            if vm.isPlacing {
                vm.undoPlacementPoint()
                return
            }
            if vm.selection != nil {
                vm.deleteSelectedItem()
                return
            }
        }

        // Arrow keys nudge selected handle or measurement by 1px (Shift = 10px)
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10.0 : 1.0
        switch event.keyCode {
        case 123: // Left
            vm.nudgeSelected(dx: -step, dy: 0)
            return
        case 124: // Right
            vm.nudgeSelected(dx: step, dy: 0)
            return
        case 125: // Down
            vm.nudgeSelected(dx: 0, dy: step)
            return
        case 126: // Up
            vm.nudgeSelected(dx: 0, dy: -step)
            return
        default:
            break
        }

        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 {
            viewModel?.isSpaceHeld = false
            updateCursor()
            return
        }
        super.keyUp(with: event)
    }

    override func flagsChanged(with event: NSEvent) {
        viewModel?.isShiftHeld = event.modifierFlags.contains(.shift)
        viewModel?.isOptionHeld = event.modifierFlags.contains(.option)
        super.flagsChanged(with: event)
    }

    // MARK: - Right-Click Context Menu

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let vm = viewModel, vm.hasImage else { return nil }
        let pt = convert(event.locationInWindow, from: nil)
        if let hit = vm.hitTestTopTarget(at: pt) {
            switch hit {
            case .angle(let id, let handle):
                vm.selection = .angle(id)
                vm.selectedAngleHandle = handle
                vm.selectedRulerHandle = nil
                vm.selectedPolygonHandle = nil
            case .ruler(let id, let handle):
                vm.selection = .ruler(id)
                vm.selectedRulerHandle = handle
                vm.selectedAngleHandle = nil
                vm.selectedPolygonHandle = nil
            case .polygon(let id, let handle):
                vm.selection = .polygon(id)
                vm.selectedPolygonHandle = handle
                vm.selectedAngleHandle = nil
                vm.selectedRulerHandle = nil
            }
        }

        let menu = NSMenu(title: "Caliper")

        menu.addItem(makeMenuItem("Add Protractor", action: #selector(ctxAddProtractor)))
        menu.addItem(makeMenuItem("3-Point Angle Measurement", action: #selector(ctxStartThreePoint)))
        menu.addItem(makeMenuItem("Add Ruler", action: #selector(ctxAddRuler)))
        menu.addItem(makeMenuItem("2-Point Ruler Measurement", action: #selector(ctxStartTwoPointRuler)))
        menu.addItem(makeMenuItem("Polygon / Area Measurement", action: #selector(ctxStartPolygon)))

        if let m = vm.selectedMeasurement {
            menu.addItem(.separator())
            let angleText = AngleMath.format(
                degrees: m.displayedAngleDegrees,
                unit: vm.appearance.unit,
                decimalPlaces: vm.appearance.decimalPlaces
            )
            menu.addItem(makeMenuItem("Copy Angle (\(angleText))", action: #selector(ctxCopyReading)))
            menu.addItem(makeMenuItem(m.showReflex ? "Show Interior Angle" : "Show Reflex Angle (360° − θ)", action: #selector(ctxToggleReflex)))
            menu.addItem(makeMenuItem("Align Ray A to Horizontal", action: #selector(ctxLevelRayA)))
            menu.addItem(makeMenuItem("Swap Ray A & Ray B", action: #selector(ctxSwapRays)))
            menu.addItem(makeMenuItem("Duplicate \"\(m.name)\"", action: #selector(ctxDuplicate)))
            menu.addItem(.separator())
            menu.addItem(makeMenuItem("Delete \"\(m.name)\"", action: #selector(ctxDelete)))
        } else if let r = vm.selectedRuler {
            menu.addItem(.separator())
            let lenText = RulerMath.format(
                pixels: r.pixelLength,
                unit: vm.appearance.lengthUnit,
                calibration: vm.appearance.calibration,
                decimalPlaces: vm.appearance.lengthDecimalPlaces
            )
            menu.addItem(makeMenuItem("Copy Length (\(lenText))", action: #selector(ctxCopyReading)))
            menu.addItem(makeMenuItem("Flip Straightedge Side", action: #selector(ctxFlipRulerSide)))
            menu.addItem(makeMenuItem("Snap Horizontal", action: #selector(ctxLevelRulerH)))
            menu.addItem(makeMenuItem("Snap Vertical", action: #selector(ctxLevelRulerV)))
            menu.addItem(makeMenuItem("Duplicate \"\(r.name)\"", action: #selector(ctxDuplicate)))
            menu.addItem(.separator())
            menu.addItem(makeMenuItem("Delete \"\(r.name)\"", action: #selector(ctxDelete)))
        } else if let p = vm.selectedPolygon {
            menu.addItem(.separator())
            let areaText = p.isClosed
                ? PolygonMath.formatArea(pixelArea: p.pixelArea, unit: vm.appearance.lengthUnit, calibration: vm.appearance.calibration, decimalPlaces: vm.appearance.lengthDecimalPlaces)
                : RulerMath.format(pixels: p.pixelPerimeter, unit: vm.appearance.lengthUnit, calibration: vm.appearance.calibration, decimalPlaces: vm.appearance.lengthDecimalPlaces)
            menu.addItem(makeMenuItem("Copy Reading (\(areaText))", action: #selector(ctxCopyReading)))
            menu.addItem(makeMenuItem("Duplicate \"\(p.name)\"", action: #selector(ctxDuplicate)))
            menu.addItem(.separator())
            menu.addItem(makeMenuItem("Delete \"\(p.name)\"", action: #selector(ctxDelete)))
        }

        menu.addItem(.separator())
        menu.addItem(makeMenuItem("Fit Image to Window", action: #selector(ctxFit)))
        menu.addItem(makeMenuItem("Actual Size (100%)", action: #selector(ctxActualSize)))

        return menu
    }

    private func makeMenuItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func ctxAddProtractor() { viewModel?.addQuickProtractor() }
    @objc private func ctxStartThreePoint() { viewModel?.toggleThreePointPlacement() }
    @objc private func ctxAddRuler() { viewModel?.addQuickRuler() }
    @objc private func ctxStartTwoPointRuler() { viewModel?.toggleTwoPointRulerPlacement() }
    @objc private func ctxStartPolygon() { viewModel?.togglePolygonPlacement() }
    @objc private func ctxCopyReading() { viewModel?.copySelectedReadingToClipboard() }
    @objc private func ctxToggleReflex() { viewModel?.toggleReflexOnSelected() }
    @objc private func ctxLevelRayA() { viewModel?.levelRayAOnSelected() }
    @objc private func ctxSwapRays() { viewModel?.swapRaysOnSelected() }
    @objc private func ctxFlipRulerSide() { viewModel?.flipSelectedRulerSide() }
    @objc private func ctxLevelRulerH() { viewModel?.levelSelectedRulerHorizontal() }
    @objc private func ctxLevelRulerV() { viewModel?.levelSelectedRulerVertical() }
    @objc private func ctxDuplicate() { viewModel?.duplicateSelectedItem() }
    @objc private func ctxDelete() { viewModel?.deleteSelectedItem() }
    @objc private func ctxFit() { viewModel?.zoomToFit() }
    @objc private func ctxActualSize() { viewModel?.zoomToActualSize() }

    // MARK: - Drag and Drop Image Files

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if canAcceptDrop(sender) {
            viewModel?.isDropHighlighted = true
            return .copy
        }
        return []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        viewModel?.isDropHighlighted = false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        viewModel?.isDropHighlighted = false
        let pb = sender.draggingPasteboard
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let first = urls.first {
            viewModel?.loadImage(from: first)
            return true
        }
        if let img = NSImage(pasteboard: pb) {
            var rect = CGRect(origin: .zero, size: img.size)
            if let cg = img.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
                viewModel?.setLoadedImage(cg, title: "Dropped Image")
                return true
            }
        }
        return false
    }

    private func canAcceptDrop(_ sender: NSDraggingInfo) -> Bool {
        let pb = sender.draggingPasteboard
        if pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) {
            return true
        }
        return pb.canReadObject(forClasses: [NSImage.self], options: nil)
    }

    // MARK: - Dynamic Cursor

    func updateCursor() {
        guard let vm = viewModel else { return }
        if vm.isPlacing {
            NSCursor.crosshair.set()
        } else if let drag = vm.activeDrag {
            switch drag.kind {
            case .panCanvas:
                NSCursor.closedHand.set()
            case .angleHandle(_, let h):
                if h == .body {
                    NSCursor.closedHand.set()
                } else {
                    NSCursor.crosshair.set()
                }
            case .rulerHandle(_, let h):
                if h == .body {
                    NSCursor.closedHand.set()
                } else {
                    NSCursor.crosshair.set()
                }
            case .polygonHandle(_, let h):
                if h == .body {
                    NSCursor.closedHand.set()
                } else {
                    NSCursor.crosshair.set()
                }
            }
        } else if vm.isSpaceHeld {
            NSCursor.openHand.set()
        } else if let hover = vm.hoverTarget {
            switch hover {
            case .angle(_, let h):
                if h == .body {
                    NSCursor.openHand.set()
                } else {
                    NSCursor.pointingHand.set()
                }
            case .ruler(_, let h):
                if h == .body {
                    NSCursor.openHand.set()
                } else {
                    NSCursor.pointingHand.set()
                }
            case .polygon(_, let h):
                if h == .body {
                    NSCursor.openHand.set()
                } else {
                    NSCursor.pointingHand.set()
                }
            }
        } else {
            NSCursor.arrow.set()
        }
    }
}

// Keep SwiftUI's window delegate in charge of all other window behavior.
@MainActor
private final class WorkspaceCloseGuard: NSObject, NSWindowDelegate {
    nonisolated(unsafe) weak var original: NSWindowDelegate?
    weak var model: AppViewModel?

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard original?.windowShouldClose?(sender) ?? true,
              model?.confirmDiscard() ?? true else { return false }
        model?.closeApproved = true
        return true
    }

    nonisolated override func responds(to selector: Selector!) -> Bool {
        if super.responds(to: selector) { return true }
        return original?.responds(to: selector) ?? false
    }

    nonisolated override func forwardingTarget(for selector: Selector!) -> Any? {
        original
    }
}
