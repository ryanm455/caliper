import CoreGraphics
import Testing
import ProtractorCore
@testable import ProtractorApp

@MainActor
@Suite("Workspace editing")
struct WorkspaceTests {
    private func workspace() throws -> AppViewModel {
        let model = AppViewModel()
        let image = try #require(SampleImageGenerator.makeBlueprintSample())
        model.setLoadedImage(image, title: "Test")
        return model
    }

    @Test func rotationHistory() throws {
        let model = try workspace()
        #expect(model.totalItemCount == 0)
        #expect(!model.hasUnsavedChanges)
        model.addQuickRuler()
        let ruler = try #require(model.selectedRuler)
        let size = model.imageSize
        model.rotateImage(clockwise: true)
        #expect(model.imageSize.width == size.height)
        #expect(model.selectedRuler?.start == CGPoint(x: size.height - ruler.start.y, y: ruler.start.x))
        model.undo()
        #expect(model.imageSize == size)
        #expect(model.selectedRuler == ruler)
        #expect(model.cgImage?.width == Int(size.width))
        model.undo()
        #expect(!model.hasUnsavedChanges)
        model.redo()
        model.redo()
        #expect(model.cgImage?.width == Int(size.height))
        #expect(model.hasUnsavedChanges)
    }

    @Test func calibrationHistory() throws {
        let model = try workspace()
        model.addQuickRuler()
        model.calibrateScaleFromSelectedRuler(knownValue: 5, unit: .meters)
        #expect(model.appearance.calibration.isCalibrated)
        model.undo()
        #expect(!model.appearance.calibration.isCalibrated)
        #expect(model.appearance.lengthUnit == .pixels)
        model.redo()
        #expect(model.appearance.lengthUnit == .meters)
        #expect(ScaleCalibration.fromReference(pixelLength: 50, knownValue: .infinity, unit: .meters) == nil)
        model.resetScaleCalibration()
    }

    @Test func undoDuringPlacement() throws {
        let model = try workspace()
        model.addQuickRuler()
        model.toggleThreePointPlacement()
        model.handleMouseDown(viewPoint: CGPoint(x: 180, y: 240), modifierFlags: [], clickCount: 1)
        model.undo()
        #expect(model.placementPoints.isEmpty)
        #expect(model.isPlacing)
        model.undo()
        #expect(!model.isPlacing)
        #expect(model.rulers.count == 1)
    }
}
