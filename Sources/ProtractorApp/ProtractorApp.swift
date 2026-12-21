import AppKit
import ProtractorCore
import SwiftUI

@MainActor
final class ProtractorAppDelegate: NSObject, NSApplicationDelegate {
    weak var model: AppViewModel? {
        didSet {
            if let url = pendingURLs.first {
                pendingURLs.removeAll()
                model?.loadImage(from: url)
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model, !model.closeApproved else { return .terminateNow }
        return model.confirmDiscard() ? .terminateNow : .terminateCancel
    }
    private var pendingURLs: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let model, let first = urls.first {
            model.loadImage(from: first)
        } else {
            pendingURLs.append(contentsOf: urls)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct ProtractorMacApp: App {
    @NSApplicationDelegateAdaptor(ProtractorAppDelegate.self) private var appDelegate
    private let viewModel = AppViewModel()

    var body: some Scene {
        Window("Caliper", id: "workspace") {
            ContentView(viewModel: viewModel)
                .onAppear {
                    guard appDelegate.model == nil else { return }
                    appDelegate.model = viewModel
                    // Also support passing an image file path as a CLI argument
                    let args = CommandLine.arguments.dropFirst()
                    if let pathArg = args.first(where: { !$0.hasPrefix("-") }),
                       FileManager.default.fileExists(atPath: pathArg) {
                        viewModel.loadImage(from: URL(fileURLWithPath: pathArg))
                    }
                }
        }
        .windowToolbarStyle(.unified(showsTitle: true))
        .defaultSize(width: 1180, height: 760)
        .commands {
            // File Menu
            CommandGroup(replacing: .newItem) {
                Button("Open Image or Workspace…") {
                    viewModel.openImagePanel()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Capture Screen Region…") {
                    viewModel.captureScreenRegion()
                }
                .keyboardShortcut("4", modifiers: [.command, .option])

                Button("Load Calibration Blueprint Sample") {
                    viewModel.loadSampleBlueprint()
                }
                .keyboardShortcut("b", modifiers: [.command, .shift])

                Divider()

                Button("Save Workspace (.caliper)…") {
                    viewModel.saveSession()
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!viewModel.hasImage)

                Divider()

                Button("Export Annotated Image…") {
                    viewModel.exportAnnotatedImage()
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(!viewModel.hasImage)

                Button("Export CSV Measurement Report…") {
                    viewModel.exportCSVReport()
                }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(viewModel.totalItemCount == 0)

                Button("Copy Markdown Measurement Table") {
                    viewModel.copyMarkdownReportToClipboard()
                }
                .keyboardShortcut("t", modifiers: [.command, .option])
                .disabled(viewModel.totalItemCount == 0)
            }

            // Edit Menu (Undo / Redo / Copy / Paste)
            CommandGroup(replacing: .undoRedo) {
                Button("Undo") {
                    viewModel.undo()
                }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!viewModel.canUndo)

                Button("Redo") {
                    viewModel.redo()
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!viewModel.canRedo)
            }

            CommandGroup(replacing: .pasteboard) {
                Button("Copy Selected Reading") {
                    viewModel.copySelectedReadingToClipboard()
                }
                .keyboardShortcut("c", modifiers: .command)
                .disabled(viewModel.selection == nil)

                Button("Copy Annotated Image") {
                    viewModel.copyAnnotatedImageToClipboard()
                }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .disabled(!viewModel.hasImage)

                Button("Paste Image from Clipboard") {
                    viewModel.pasteImageFromClipboard()
                }
                .keyboardShortcut("v", modifiers: .command)
            }

            // Measure Menu
            CommandMenu("Measure") {
                Button("Add Protractor") {
                    viewModel.addQuickProtractor()
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(!viewModel.hasImage)

                Button(viewModel.placementMode == .angleThreePoint ? "Cancel 3-Point Angle" : "3-Point Angle Measurement") {
                    viewModel.toggleThreePointPlacement()
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(!viewModel.hasImage)

                Divider()

                Button("Add Ruler") {
                    viewModel.addQuickRuler()
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(!viewModel.hasImage)

                Button(viewModel.placementMode == .rulerTwoPoint ? "Cancel 2-Point Ruler" : "2-Point Ruler Measurement") {
                    viewModel.toggleTwoPointRulerPlacement()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(!viewModel.hasImage)

                Button(viewModel.placementMode == .polygonMultiPoint ? "Finish Polygon Area" : "Polygon / Area Measurement") {
                    viewModel.togglePolygonPlacement()
                }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(!viewModel.hasImage)

                Divider()

                Toggle("Magnetic Corner & Edge Snap", isOn: Binding(
                    get: { viewModel.appearance.magneticEdgeSnap },
                    set: { viewModel.appearance.magneticEdgeSnap = $0 }
                ))
                .keyboardShortcut("m", modifiers: [.command, .option])

                Divider()

                Button("Toggle Reflex Angle (360° − θ)") {
                    viewModel.toggleReflexOnSelected()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(viewModel.selectedMeasurement == nil)

                Button("Align Ray A to Horizontal") {
                    viewModel.levelRayAOnSelected()
                }
                .keyboardShortcut("h", modifiers: [.command, .shift])
                .disabled(viewModel.selectedMeasurement == nil)

                Button("Swap Ray A & Ray B") {
                    viewModel.swapRaysOnSelected()
                }
                .disabled(viewModel.selectedMeasurement == nil)

                Divider()

                Button("Flip Ruler Straightedge Side") {
                    viewModel.flipSelectedRulerSide()
                }
                .disabled(viewModel.selectedRuler == nil)

                Button("Snap Ruler Horizontal") {
                    viewModel.levelSelectedRulerHorizontal()
                }
                .disabled(viewModel.selectedRuler == nil)

                Button("Snap Ruler Vertical") {
                    viewModel.levelSelectedRulerVertical()
                }
                .disabled(viewModel.selectedRuler == nil)

                Button("Reset Scale Calibration") {
                    viewModel.resetScaleCalibration()
                }
                .disabled(!viewModel.appearance.calibration.isCalibrated)

                Divider()

                Button("Duplicate Selected") {
                    viewModel.duplicateSelectedItem()
                }
                .keyboardShortcut("d", modifiers: .command)
                .disabled(viewModel.selection == nil)

                Button("Delete Selected") {
                    viewModel.deleteSelectedItem()
                }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(viewModel.selection == nil)

                Button("Clear All Measurements") {
                    viewModel.clearAllMeasurements()
                }
                .disabled(viewModel.totalItemCount == 0)
            }

            // View Menu
            CommandGroup(before: .toolbar) {
                Button("Zoom In") {
                    viewModel.zoomIn()
                }
                .keyboardShortcut("+", modifiers: .command)
                .disabled(!viewModel.hasImage)

                Button("Zoom Out") {
                    viewModel.zoomOut()
                }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(!viewModel.hasImage)

                Button("Fit Image to Window") {
                    viewModel.zoomToFit()
                }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(!viewModel.hasImage)

                Button("Actual Size (100%)") {
                    viewModel.zoomToActualSize()
                }
                .keyboardShortcut("1", modifiers: .command)
                .disabled(!viewModel.hasImage)

                Divider()

                Toggle("Show Reference Grid", isOn: Binding(
                    get: { viewModel.appearance.showGrid },
                    set: { viewModel.appearance.showGrid = $0 }
                ))
                .keyboardShortcut("g", modifiers: [.command, .option])

                Toggle("Show Horizon Guide", isOn: Binding(
                    get: { viewModel.appearance.showHorizonLine },
                    set: { viewModel.appearance.showHorizonLine = $0 }
                ))

                Toggle("Show Magnifier Loupe", isOn: Binding(
                    get: { viewModel.appearance.showLoupe },
                    set: { viewModel.appearance.showLoupe = $0 }
                ))
                .keyboardShortcut("l", modifiers: [.command, .option])

                Divider()

                Button(viewModel.showInspector ? "Hide Inspector" : "Show Inspector") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        viewModel.showInspector.toggle()
                    }
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(!viewModel.hasImage)
            }
        }
    }
}
