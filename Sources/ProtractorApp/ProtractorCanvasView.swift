import ProtractorCore
import SwiftUI

struct ProtractorCanvasView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var viewModel: AppViewModel

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                // 1. Live 120fps Vector Protractor + Ruler + Area Canvas
                Canvas { context, size in
                    ProtractorRenderer.render(context: &context, size: size, viewModel: viewModel)
                }
                .onAppear {
                    viewModel.updateCanvasSize(proxy.size)
                }
                .onChange(of: proxy.size) { _, newSize in
                    viewModel.updateCanvasSize(newSize)
                }

                // 2. Native AppKit Mouse / Trackpad / Key / Drag-Drop Bridge
                CanvasInteractionOverlay(viewModel: viewModel)

                // 3. Empty State Welcome / Dropzone
                if !viewModel.hasImage {
                    WelcomeView(model: viewModel)
                }

                // 4. Floating Left Instrument Tool Dock
                if viewModel.hasImage {
                    HStack {
                        floatingToolDock
                            .padding(.leading, 14)
                        Spacer()
                    }
                }

                // 5. Click-to-Place Guidance Banner
                if viewModel.hasImage && viewModel.isPlacing {
                    VStack {
                        placementBanner
                            .padding(.horizontal, 10)
                            .padding(.top, 16)
                        Spacer()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                // 6. Status Toast Notification
                if let toast = viewModel.statusToast {
                    VStack {
                        Spacer()
                        Text(toast)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 1))
                            .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                            .padding(.bottom, 58)
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }

                // 7. Floating Bottom Canvas HUD (Zoom + Cursor Coords + Snap Badges)
                if viewModel.hasImage {
                    VStack {
                        Spacer()
                        bottomCanvasHUD
                            .padding(.bottom, 14)
                    }
                }
            }
            .environment(\.colorScheme, .dark)
            .overlay {
                if viewModel.isDropHighlighted {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(.cyan, style: StrokeStyle(lineWidth: 3, dash: [9, 5]))
                        .background(.cyan.opacity(0.06))
                        .padding(8)
                        .allowsHitTesting(false)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: viewModel.placementMode)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: viewModel.statusToast)
        }
    }

    // MARK: - Floating Left Instrument Dock

    private var floatingToolDock: some View {
        VStack(spacing: 6) {
            dockButton(
                icon: "cursorarrow",
                help: "Select / Move / Pan (V)",
                isActive: viewModel.placementMode == .none,
                tint: .white
            ) {
                viewModel.cancelPlacement()
            }

            Divider()
                .frame(width: 20)

            dockButton(
                icon: "angle",
                help: "3-Point Angle Tool (⌘N)",
                isActive: viewModel.placementMode == .angleThreePoint,
                tint: .cyan
            ) {
                viewModel.toggleThreePointPlacement()
            }

            dockButton(
                icon: "ruler",
                help: "2-Point Ruler Tool (⌘R)",
                isActive: viewModel.placementMode == .rulerTwoPoint,
                tint: .orange
            ) {
                viewModel.toggleTwoPointRulerPlacement()
            }

            dockButton(
                icon: "pentagon",
                help: "Polygon Area & Perimeter Tool (⌘K)",
                isActive: viewModel.placementMode == .polygonMultiPoint,
                tint: .mint
            ) {
                viewModel.togglePolygonPlacement()
            }

            Divider()
                .frame(width: 20)

            dockButton(
                icon: "scope",
                help: "Magnetic Corner & Edge Snap (M or hold ⌥)",
                isActive: viewModel.isMagneticSnapActive,
                tint: .yellow
            ) {
                viewModel.appearance.magneticEdgeSnap.toggle()
                viewModel.showToast(viewModel.appearance.magneticEdgeSnap ? "Magnetic Edge Snap ON" : "Magnetic Edge Snap OFF")
            }

            dockButton(
                icon: "camera.viewfinder",
                help: "Capture Screen Region (⌥⌘4)",
                isActive: false,
                tint: .white
            ) {
                viewModel.captureScreenRegion()
            }
        }
        .padding(7)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.white.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.40), radius: 14, y: 6)
    }

    private func dockButton(
        icon: String,
        help: String,
        isActive: Bool,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? tint : .white.opacity(0.75))
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isActive ? tint.opacity(0.20) : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .help(help)
    }

    // MARK: - Click-to-Place Banner (Angle, Ruler, or Polygon)

    private var placementBanner: some View {
        let count = viewModel.placementPoints.count
        let accent: Color = {
            switch viewModel.placementMode {
            case .angleThreePoint: return .cyan
            case .rulerTwoPoint: return .orange
            case .polygonMultiPoint: return .mint
            case .none: return .white
            }
        }()
        let icon: String = {
            switch viewModel.placementMode {
            case .angleThreePoint: return "angle"
            case .rulerTwoPoint: return "ruler"
            case .polygonMultiPoint: return "pentagon"
            case .none: return "scope"
            }
        }()
        let prompt: String = {
            switch viewModel.placementMode {
            case .rulerTwoPoint:
                return count == 0
                    ? "Click Ruler Start Point (1/2)"
                    : "Click Ruler End Point (2/2) — Hold Shift to snap"
            case .angleThreePoint:
                switch count {
                case 0: return "Click to place the Vertex (1/3)"
                case 1: return "Click along the first edge for Ray A (2/3)"
                default: return "Click along the second edge for Ray B (3/3)"
                }
            case .polygonMultiPoint:
                if count < 3 {
                    return "Add vertices · \(count) placed · ⌫ undo"
                }
                return "\(count) vertices · ↩ close · ⌫ undo"
            case .none:
                return ""
            }
        }()

        return HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(accent)
            Text(prompt)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white)

            if viewModel.placementMode == .polygonMultiPoint && count >= 2 {
                if count >= 3 {
                    Button("Close Area") {
                        viewModel.finishPolygonPlacement(closed: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                Button("Open Path") {
                    viewModel.finishPolygonPlacement(closed: false)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Button("Cancel") {
                viewModel.cancelPlacement()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .keyboardShortcut(.escape, modifiers: [])
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(accent.opacity(0.48), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
    }

    // MARK: - Bottom Floating HUD

    private var bottomCanvasHUD: some View {
        HStack(spacing: 10) {
            HStack(spacing: 2) {
                Button {
                    viewModel.zoomOut()
                } label: {
                    Image(systemName: "minus")
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(.borderless)
                .help("Zoom Out (⌘-)")

                Button {
                    viewModel.zoomToFit()
                } label: {
                    Text("\(Int((viewModel.zoom * 100).rounded()))%")
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .frame(minWidth: 46)
                }
                .buttonStyle(.borderless)
                .help("Fit to Window (⌘0)")

                Button {
                    viewModel.zoomIn()
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(.borderless)
                .help("Zoom In (⌘+)")
            }

            Divider()
                .frame(height: 14)

            if let hover = viewModel.hoverViewPoint {
                let imgPt = viewModel.activeMagneticSnap?.point ?? viewModel.viewportTransform.viewToImage(hover)
                Text(String(format: "X %.0f  Y %.0f", imgPt.x, imgPt.y))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 96)
            } else {
                Text("\(Int(viewModel.imageSize.width)) × \(Int(viewModel.imageSize.height)) px")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 96)
            }

            if viewModel.isMagneticSnapActive {
                Divider()
                    .frame(height: 14)
                Button {
                    viewModel.appearance.magneticEdgeSnap.toggle()
                    viewModel.showToast(viewModel.appearance.magneticEdgeSnap ? "Magnetic Edge Snap ON" : "Magnetic Edge Snap OFF")
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "scope")
                            .font(.system(size: 10))
                        Text(viewModel.activeMagneticSnap?.kind == .corner ? "Corner Lock" : "Edge Magnet")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.yellow)
                }
                .buttonStyle(.plain)
                .help("Click or press M to toggle Magnetic Edge Snap")
            }

            if viewModel.isShiftHeld || viewModel.appearance.snapIncrement != .off {
                Divider()
                    .frame(height: 14)
                let snapVal = viewModel.isShiftHeld
                    ? (viewModel.appearance.snapIncrement == .off ? "5°" : viewModel.appearance.snapIncrement.label)
                    : viewModel.appearance.snapIncrement.label
                HStack(spacing: 4) {
                    Image(systemName: "angle")
                        .font(.system(size: 10))
                    Text("Snap \(snapVal)")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(.cyan)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.14), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 12, y: 4)
    }
}
