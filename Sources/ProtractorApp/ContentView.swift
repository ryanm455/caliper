import ProtractorCore
import SwiftUI

struct ContentView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        HStack(spacing: 0) {
            ProtractorCanvasView(viewModel: viewModel)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if viewModel.hasImage && viewModel.showInspector {
                Divider()
                InspectorSidebarView(viewModel: viewModel)
                    .transition(.move(edge: .trailing))
            }
        }
        .navigationTitle(viewModel.hasImage ? viewModel.imageTitle : "Caliper")
        .navigationSubtitle(subtitleText)
        .toolbar {
            if viewModel.hasImage {
                ToolbarItemGroup(placement: .navigation) {
                    Button {
                        viewModel.openImagePanel()
                    } label: {
                        Label("Open", systemImage: "folder")
                    }
                    .help("Open Image, PDF, or Session (⌘O)")

                    Button {
                        viewModel.pasteImageFromClipboard()
                    } label: {
                        Label("Paste", systemImage: "doc.on.clipboard")
                    }
                    .help("Paste Image from Clipboard (⌘V)")
                }

                ToolbarItemGroup(placement: .principal) {
                    // Contextual Visual Overlay Style Picker (Clean CAD default first, physical overlay opt-in)
                    if viewModel.selectedRuler != nil {
                        Picker("Ruler Style", selection: $viewModel.appearance.rulerStyle) {
                            Image(systemName: "arrow.left.and.right")
                                .tag(RulerStyle.dimensionLine)
                                .help("Clean Dimension Line")
                            Image(systemName: "ruler.fill")
                                .tag(RulerStyle.draftingRule)
                                .help("Drafting Straightedge Overlay")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 78)
                        .disabled(!viewModel.hasImage)
                    } else if viewModel.selectedMeasurement != nil {
                        Picker("Protractor Style", selection: $viewModel.appearance.dialStyle) {
                            Image(systemName: "angle")
                                .tag(ProtractorDialStyle.minimalArc)
                                .help("Clean Minimal Arc")
                            Image(systemName: "circle.tophalf.filled")
                                .tag(ProtractorDialStyle.semicircle180)
                                .help("180° Protractor Overlay")
                            Image(systemName: "safari")
                                .tag(ProtractorDialStyle.fullCircle360)
                                .help("360° Compass Overlay")
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 112)
                        .disabled(!viewModel.hasImage)
                    }

                    Button {
                        viewModel.rotateImage(clockwise: false)
                    } label: {
                        Label("Rotate Left", systemImage: "rotate.left")
                    }
                    .disabled(!viewModel.hasImage)
                    .help("Rotate Image 90° Counter-Clockwise")

                    Button {
                        viewModel.rotateImage(clockwise: true)
                    } label: {
                        Label("Rotate Right", systemImage: "rotate.right")
                    }
                    .disabled(!viewModel.hasImage)
                    .help("Rotate Image 90° Clockwise")
                }

                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        viewModel.saveSession()
                    } label: {
                        Label("Save Workspace", systemImage: "square.and.arrow.down")
                    }
                    .help("Save Workspace (⌘S)")

                    Menu {
                        Button {
                            viewModel.exportAnnotatedImage()
                        } label: {
                            Label("Export Annotated Image…", systemImage: "photo")
                        }
                        Button {
                            viewModel.copyAnnotatedImageToClipboard()
                        } label: {
                            Label("Copy Annotated Image", systemImage: "doc.on.doc")
                        }
                        Divider()
                        Button {
                            viewModel.exportCSVReport()
                        } label: {
                            Label("Export CSV Report…", systemImage: "doc.text")
                        }
                        .disabled(viewModel.totalItemCount == 0)
                        Button {
                            viewModel.copyMarkdownReportToClipboard()
                        } label: {
                            Label("Copy Markdown Table", systemImage: "tablecells")
                        }
                        .disabled(viewModel.totalItemCount == 0)
                        Divider()
                        Button {
                            viewModel.saveSession()
                        } label: {
                            Label("Save .caliper Workspace…", systemImage: "externaldrive.badge.plus")
                        }
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                    }
                    .disabled(!viewModel.hasImage)
                    .help("Export Image, CSV Report, or Workspace")

                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            viewModel.showInspector.toggle()
                        }
                    } label: {
                        Label("Inspector", systemImage: "sidebar.trailing")
                    }
                    .help("Toggle Inspector Panel (⌥⌘I)")
                }
            }
        }
        .frame(minWidth: 880, minHeight: 560)
    }

    private var subtitleText: String {
        guard viewModel.hasImage else { return "" }
        if let m = viewModel.selectedMeasurement {
            let formatted = AngleMath.format(
                degrees: m.displayedAngleDegrees,
                unit: viewModel.appearance.unit,
                decimalPlaces: viewModel.appearance.decimalPlaces
            )
            return "\(m.name): \(formatted)"
        }
        if let r = viewModel.selectedRuler {
            let formatted = RulerMath.format(
                pixels: r.pixelLength,
                unit: viewModel.appearance.lengthUnit,
                calibration: viewModel.appearance.calibration,
                decimalPlaces: viewModel.appearance.lengthDecimalPlaces
            )
            return "\(r.name): \(formatted)"
        }
        if let p = viewModel.selectedPolygon {
            let formatted = p.isClosed
                ? PolygonMath.formatArea(
                    pixelArea: p.pixelArea,
                    unit: viewModel.appearance.lengthUnit,
                    calibration: viewModel.appearance.calibration,
                    decimalPlaces: viewModel.appearance.lengthDecimalPlaces
                )
                : RulerMath.format(
                    pixels: p.pixelPerimeter,
                    unit: viewModel.appearance.lengthUnit,
                    calibration: viewModel.appearance.calibration,
                    decimalPlaces: viewModel.appearance.lengthDecimalPlaces
                )
            return "\(p.name): \(formatted)"
        }
        return "\(Int(viewModel.imageSize.width)) × \(Int(viewModel.imageSize.height)) px · \(viewModel.totalItemCount) measurements"
    }
}
