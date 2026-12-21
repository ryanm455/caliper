import ProtractorCore
import SwiftUI

struct InspectorSidebarView: View {
    @Bindable var viewModel: AppViewModel

    var body: some View {
        VStack(spacing: 0) {
            Picker("Inspector", selection: $viewModel.inspectorTab) {
                ForEach(InspectorTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch viewModel.inspectorTab {
                    case .inspect:
                        if let idx = viewModel.selectedMeasurementIndex {
                            activeAngleReadoutCard(measurement: viewModel.measurements[idx])
                            selectedAngleControls(index: idx)
                        } else if let rIdx = viewModel.selectedRulerIndex {
                            activeRulerReadoutCard(ruler: viewModel.rulers[rIdx])
                            selectedRulerControls(index: rIdx)
                        } else if let pIdx = viewModel.selectedPolygonIndex {
                            activePolygonReadoutCard(polygon: viewModel.polygons[pIdx])
                            selectedPolygonControls(index: pIdx)
                        } else {
                            noSelectionCard
                        }

                        if !viewModel.measurements.isEmpty {
                            Divider()
                            anglesListSection
                        }
                        if !viewModel.rulers.isEmpty {
                            Divider()
                            rulersListSection
                        }
                        if !viewModel.polygons.isEmpty {
                            Divider()
                            polygonsListSection
                        }

                    case .settings:
                        protractorInstrumentSection

                        Divider()
                        rulerInstrumentSection

                        if viewModel.hasImage {
                            Divider()
                            imageEnhancementsSection

                            Divider()
                            reportExportSection
                        }
                    }
                }
                .padding(14)
            }
        }
        .frame(width: 296)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Live Angle Readout Card

    private func activeAngleReadoutCard(measurement: AngleMeasurement) -> some View {
        let primaryText = AngleMath.format(
            degrees: measurement.displayedAngleDegrees,
            unit: viewModel.appearance.unit,
            decimalPlaces: viewModel.appearance.decimalPlaces
        )
        let accent = measurement.color.swiftUIColor

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(measurement.showReflex ? "REFLEX ANGLE" : "INTERIOR ANGLE")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .tracking(0.8)
                    Text(primaryText)
                        .font(.system(size: 30, weight: .semibold, design: .monospaced))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                }
                Spacer()
                Button {
                    viewModel.copySelectedReadingToClipboard()
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Copy Angle (⌘C)")
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                metricCell(
                    label: measurement.showReflex ? "Interior" : "Reflex (360°−θ)",
                    value: AngleMath.formatDegrees(
                        measurement.showReflex ? measurement.interiorAngleDegrees : measurement.reflexAngleDegrees,
                        decimalPlaces: viewModel.appearance.decimalPlaces
                    )
                )
                metricCell(
                    label: "Supplementary",
                    value: AngleMath.formatDegrees(
                        measurement.supplementaryAngleDegrees,
                        decimalPlaces: viewModel.appearance.decimalPlaces
                    )
                )
                metricCell(
                    label: "Radians",
                    value: AngleMath.formatRadians(measurement.displayedAngleDegrees)
                )
                metricCell(
                    label: "DMS",
                    value: AngleMath.formatDMS(measurement.displayedAngleDegrees)
                )
                metricCell(
                    label: "Slope / Pitch",
                    value: AngleMath.formatSlope(measurement.interiorAngleDegrees)
                )
                if let comp = measurement.complementaryAngleDegrees {
                    metricCell(
                        label: "Complementary",
                        value: AngleMath.formatDegrees(comp, decimalPlaces: viewModel.appearance.decimalPlaces)
                    )
                } else {
                    metricCell(
                        label: "Ray Lengths",
                        value: String(format: "%.0f / %.0f px", measurement.rayALength, measurement.rayBLength)
                    )
                }
            }

            HStack {
                let headingA = AngleMath.mathAngleDegrees(from: measurement.vertex, to: measurement.pointA)
                let headingB = AngleMath.mathAngleDegrees(from: measurement.vertex, to: measurement.pointB)
                Label(String(format: "Ray A: %.1f°", headingA), systemImage: "arrow.up.right")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Label(String(format: "Ray B: %.1f°", headingB), systemImage: "arrow.up.right")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 2)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(accent.opacity(0.35), lineWidth: 1))
    }

    // MARK: - Live Ruler Readout Card

    private func activeRulerReadoutCard(ruler: RulerMeasurement) -> some View {
        let cal = viewModel.appearance.calibration
        let unit = viewModel.appearance.lengthUnit
        let dec = viewModel.appearance.lengthDecimalPlaces
        let primaryText = RulerMath.format(pixels: ruler.pixelLength, unit: unit, calibration: cal, decimalPlaces: dec)
        let accent = ruler.color.swiftUIColor

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text("RULER LENGTH")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .tracking(0.8)
                        if unit.isPhysical && !cal.isCalibrated {
                            Text("72 DPI")
                                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 3))
                        }
                    }
                    Text(primaryText)
                        .font(.system(size: 30, weight: .semibold, design: .monospaced))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                }
                Spacer()
                Button {
                    viewModel.copySelectedReadingToClipboard()
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Copy Length (⌘C)")
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                metricCell(
                    label: "Pixels",
                    value: String(format: "%.1f px", ruler.pixelLength)
                )
                metricCell(
                    label: "Angle",
                    value: String(format: "%.1f°", ruler.mathAngleDegrees)
                )
                metricCell(
                    label: "ΔX (Horizontal)",
                    value: RulerMath.format(pixels: abs(ruler.deltaX), unit: unit, calibration: cal, decimalPlaces: dec)
                )
                metricCell(
                    label: "ΔY (Vertical)",
                    value: RulerMath.format(pixels: abs(ruler.deltaY), unit: unit, calibration: cal, decimalPlaces: dec)
                )
                if cal.isCalibrated {
                    metricCell(
                        label: "Metric",
                        value: RulerMath.format(pixels: ruler.pixelLength, unit: .centimeters, calibration: cal, decimalPlaces: 2)
                    )
                    metricCell(
                        label: "Imperial",
                        value: RulerMath.format(pixels: ruler.pixelLength, unit: .inches, calibration: cal, decimalPlaces: 2)
                    )
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(accent.opacity(0.35), lineWidth: 1))
    }

    private func metricCell(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.78)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
    }

    private var noSelectionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(viewModel.totalItemCount == 0 ? "Start measuring" : "New measurement")
                .font(.headline)
            tool("Angle", "angle", "Vertex, then two rays", "⌘N", .angleThreePoint, viewModel.toggleThreePointPlacement)
            tool("Distance", "ruler", "Start and end points", "⌘R", .rulerTwoPoint, viewModel.toggleTwoPointRulerPlacement)
            tool("Area or path", "pentagon", "Trace the outline", "⌘K", .polygonMultiPoint, viewModel.togglePolygonPlacement)
            Label("For real-world units, draw a ruler along a known length and set its scale.", systemImage: "info.circle")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
        }
    }

    private func tool(_ name: String, _ icon: String, _ detail: String, _ keys: String,
                      _ mode: PlacementMode, _ action: @escaping () -> Void) -> some View {
        let active = viewModel.placementMode == mode
        return Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.title2).frame(width: 24).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).fontWeight(.medium)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(keys).monospaced().foregroundStyle(.secondary)
            }
            .padding(12)
            .background(active ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    // MARK: - Selected Angle Controls

    private func selectedAngleControls(index idx: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Selected Angle")

            TextField("Label", text: $viewModel.measurements[idx].name)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))

            colorPickerRow(
                selected: viewModel.measurements[idx].color,
                onSelect: { viewModel.measurements[idx].color = $0 }
            )

            Picker("0° Baseline", selection: $viewModel.measurements[idx].baselineMode) {
                ForEach(BaselineMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .font(.system(size: 11.5))

            Toggle("Measure Reflex Angle (180°–360°)", isOn: $viewModel.measurements[idx].showReflex)
                .font(.system(size: 11.5))
            Toggle("Lock Position", isOn: $viewModel.measurements[idx].isLocked)
                .font(.system(size: 11.5))

            HStack(spacing: 6) {
                Button {
                    viewModel.levelRayAOnSelected()
                } label: {
                    Label("Level A", systemImage: "line.horizontal.3")
                        .font(.system(size: 11))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.measurements[idx].isLocked)
                .help("Snap Ray A strictly horizontal")

                Button {
                    viewModel.swapRaysOnSelected()
                } label: {
                    Label("Swap", systemImage: "arrow.left.arrow.right")
                        .font(.system(size: 11))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Swap Ray A and Ray B")
            }
        }
    }

    // MARK: - Selected Ruler Controls & Scale Calibration

    private func selectedRulerControls(index idx: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Selected Ruler")

            TextField("Label", text: $viewModel.rulers[idx].name)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))

            colorPickerRow(
                selected: viewModel.rulers[idx].color,
                onSelect: { viewModel.rulers[idx].color = $0 }
            )

            Toggle("Show ΔX / ΔY Components", isOn: $viewModel.rulers[idx].showDeltaComponents)
                .font(.system(size: 11.5))
            Toggle("Flip Straightedge Side", isOn: $viewModel.rulers[idx].flipSide)
                .font(.system(size: 11.5))
            Toggle("Lock Position", isOn: $viewModel.rulers[idx].isLocked)
                .font(.system(size: 11.5))

            HStack(spacing: 6) {
                Button {
                    viewModel.levelSelectedRulerHorizontal()
                } label: {
                    Label("Horizontal", systemImage: "arrow.left.and.right")
                        .font(.system(size: 11))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.rulers[idx].isLocked)

                Button {
                    viewModel.levelSelectedRulerVertical()
                } label: {
                    Label("Vertical", systemImage: "arrow.up.and.down")
                        .font(.system(size: 11))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.rulers[idx].isLocked)
            }

            // One-click real-world Scale Calibration from this ruler
            VStack(alignment: .leading, spacing: 6) {
                Text("CALIBRATE SCALE FROM THIS RULER")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.6)

                HStack(spacing: 6) {
                    TextField("Known length", text: $viewModel.calibrationInputText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                        .frame(maxWidth: .infinity)

                    Picker("Reference unit", selection: $viewModel.calibrationInputUnit) {
                        ForEach(LengthUnit.allCases.filter(\.isPhysical)) { u in
                            Text(u.symbol).tag(u)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 62)

                    Button("Set") {
                        if let val = Double(viewModel.calibrationInputText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) {
                            viewModel.calibrateScaleFromSelectedRuler(knownValue: val, unit: viewModel.calibrationInputUnit)
                        } else {
                            viewModel.showToast("Enter a valid number")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            .padding(8)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func colorPickerRow(selected: MeasurementColor, onSelect: @escaping (MeasurementColor) -> Void) -> some View {
        HStack(spacing: 8) {
            Text("Color")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Spacer()
            ForEach(MeasurementColor.allCases) { color in
                let isSelected = selected == color
                Button {
                    onSelect(color)
                } label: {
                    Circle()
                        .fill(color.swiftUIColor)
                        .frame(width: 16, height: 16)
                        .overlay(
                            Circle()
                                .stroke(Color.primary, lineWidth: isSelected ? 2 : 0)
                                .padding(-2)
                        )
                }
                .buttonStyle(.plain)
                .help(color.rawValue)
            }
        }
    }

    // MARK: - Angles List

    private var anglesListSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionHeader("Angles (\(viewModel.measurements.count))")
                Spacer()
                Button {
                    viewModel.addQuickProtractor()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderless)
                .disabled(!viewModel.hasImage)
                .help("Add Protractor")
            }

            if viewModel.measurements.isEmpty {
                Text("No angle measurements.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 2)
            } else {
                VStack(spacing: 4) {
                    ForEach(Array(viewModel.measurements.enumerated()), id: \.element.id) { idx, m in
                        let isSelected = m.id == viewModel.selectedMeasurementID
                        HStack(spacing: 8) {
                            Circle()
                                .fill(m.color.swiftUIColor)
                                .frame(width: 8, height: 8)
                            Text(m.name.isEmpty ? "Angle" : m.name)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                .lineLimit(1)
                            Spacer()
                            Text(AngleMath.format(
                                degrees: m.displayedAngleDegrees,
                                unit: viewModel.appearance.unit,
                                decimalPlaces: viewModel.appearance.decimalPlaces
                            ))
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(isSelected ? m.color.swiftUIColor : .secondary)

                            Button {
                                viewModel.measurements[idx].isVisible.toggle()
                            } label: {
                                Image(systemName: m.isVisible ? "eye" : "eye.slash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)

                            Button {
                                viewModel.deleteMeasurement(id: m.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.03))
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            viewModel.selection = .angle(m.id)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Rulers List

    private var rulersListSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionHeader("Rulers (\(viewModel.rulers.count))")
                Spacer()
                Button {
                    viewModel.addQuickRuler()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderless)
                .disabled(!viewModel.hasImage)
                .help("Add Ruler")
            }

            if viewModel.rulers.isEmpty {
                Text("No ruler measurements.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 2)
            } else {
                VStack(spacing: 4) {
                    ForEach(Array(viewModel.rulers.enumerated()), id: \.element.id) { idx, r in
                        let isSelected = r.id == viewModel.selectedRulerID
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(r.color.swiftUIColor)
                                .frame(width: 10, height: 5)
                            Text(r.name.isEmpty ? "Ruler" : r.name)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                .lineLimit(1)
                            Spacer()
                            Text(RulerMath.format(
                                pixels: r.pixelLength,
                                unit: viewModel.appearance.lengthUnit,
                                calibration: viewModel.appearance.calibration,
                                decimalPlaces: viewModel.appearance.lengthDecimalPlaces
                            ))
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(isSelected ? r.color.swiftUIColor : .secondary)

                            Button {
                                viewModel.rulers[idx].isVisible.toggle()
                            } label: {
                                Image(systemName: r.isVisible ? "eye" : "eye.slash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)

                            Button {
                                viewModel.deleteRuler(id: r.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.03))
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            viewModel.selection = .ruler(r.id)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Ruler Instrument Settings

    private var rulerInstrumentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Ruler Instrument")

            Picker("Style", selection: $viewModel.appearance.rulerStyle) {
                ForEach(RulerStyle.allCases) { style in
                    Text(style.rawValue).tag(style)
                }
            }
            .font(.system(size: 11.5))

            Picker("Length Units", selection: $viewModel.appearance.lengthUnit) {
                ForEach(LengthUnit.allCases) { unit in
                    Text(unit.rawValue).tag(unit)
                        .disabled(unit.isPhysical && !viewModel.appearance.calibration.isCalibrated)
                }
            }
            .font(.system(size: 11.5))

            HStack {
                Text("Precision")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $viewModel.appearance.lengthDecimalPlaces) {
                    Text("0").tag(0)
                    Text("0.0").tag(1)
                    Text("0.00").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(width: 130)
            }

            if viewModel.appearance.rulerStyle == .draftingRule {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Rule Width")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(viewModel.appearance.rulerBandWidth)) pt")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $viewModel.appearance.rulerBandWidth, in: 26...64)
                        .controlSize(.small)
                }
            }

            if viewModel.appearance.calibration.isCalibrated {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                        .font(.system(size: 11))
                    Text(viewModel.appearance.calibration.referenceDescription ?? "Calibrated")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button("Reset") {
                        viewModel.resetScaleCalibration()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    // MARK: - Protractor Instrument Controls

    private var protractorInstrumentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Protractor & Guides")

            Picker("Dial Style", selection: $viewModel.appearance.dialStyle) {
                ForEach(ProtractorDialStyle.allCases) { style in
                    Text(style.rawValue).tag(style)
                }
            }
            .font(.system(size: 11.5))

            Picker("Angle Units", selection: $viewModel.appearance.unit) {
                ForEach(AngleUnit.allCases) { unit in
                    Text(unit.rawValue).tag(unit)
                }
            }
            .font(.system(size: 11.5))

            if viewModel.appearance.unit == .degrees {
                HStack {
                    Text("Precision")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("", selection: $viewModel.appearance.decimalPlaces) {
                        Text("0").tag(0)
                        Text("0.0").tag(1)
                        Text("0.00").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 130)
                }
            }

            HStack {
                Text("Angle Snap")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $viewModel.appearance.snapIncrement) {
                    ForEach(SnapIncrement.allCases) { inc in
                        Text(inc.label).tag(inc)
                    }
                }
                .labelsHidden()
                .frame(width: 110)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Dial Size")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(viewModel.appearance.dialRadius)) pt")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Slider(value: $viewModel.appearance.dialRadius, in: 90...260)
                    .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Instrument Opacity")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int((viewModel.appearance.opacity * 100).rounded()))%")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Slider(value: $viewModel.appearance.opacity, in: 0.25...1.0)
                    .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Magnetic Corner & Edge Snap (M)", isOn: $viewModel.appearance.magneticEdgeSnap)
                Toggle("Magnifier Loupe on Drag", isOn: $viewModel.appearance.showLoupe)
                Toggle("Degree Numbers", isOn: $viewModel.appearance.showDegreeNumbers)
                Toggle("Dual Scale (Inner 180°→0°)", isOn: $viewModel.appearance.showDualScale)
                Toggle("Ray Extension Lines", isOn: $viewModel.appearance.showRayExtensions)
                Toggle("Reference Grid", isOn: $viewModel.appearance.showGrid)
                Toggle("Horizon Level Guide", isOn: $viewModel.appearance.showHorizonLine)
            }
            .font(.system(size: 11.5))
        }
    }

    // MARK: - Live Polygon Readout & Controls

    private func activePolygonReadoutCard(polygon: PolygonMeasurement) -> some View {
        let cal = viewModel.appearance.calibration
        let unit = viewModel.appearance.lengthUnit
        let dec = viewModel.appearance.lengthDecimalPlaces
        let primaryText = polygon.isClosed
            ? PolygonMath.formatArea(pixelArea: polygon.pixelArea, unit: unit, calibration: cal, decimalPlaces: dec)
            : RulerMath.format(pixels: polygon.pixelPerimeter, unit: unit, calibration: cal, decimalPlaces: dec)
        let accent = polygon.color.swiftUIColor

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(polygon.isClosed ? "POLYGON AREA" : "POLYLINE LENGTH")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .tracking(0.8)
                    Text(primaryText)
                        .font(.system(size: 28, weight: .semibold, design: .monospaced))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.62)
                }
                Spacer()
                Button {
                    viewModel.copySelectedReadingToClipboard()
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Copy Reading (⌘C)")
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                metricCell(
                    label: "Perimeter",
                    value: RulerMath.format(pixels: polygon.pixelPerimeter, unit: unit, calibration: cal, decimalPlaces: dec)
                )
                metricCell(
                    label: "Vertices",
                    value: "\(polygon.points.count) pts"
                )
                metricCell(
                    label: "Pixel Area",
                    value: String(format: "%.0f px²", polygon.pixelArea)
                )
                metricCell(
                    label: "Pixel Path",
                    value: String(format: "%.1f px", polygon.pixelPerimeter)
                )
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(accent.opacity(0.35), lineWidth: 1))
    }

    private func selectedPolygonControls(index idx: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader("Selected Area / Path")

            TextField("Label", text: $viewModel.polygons[idx].name)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))

            colorPickerRow(
                selected: viewModel.polygons[idx].color,
                onSelect: { viewModel.polygons[idx].color = $0 }
            )

            Toggle("Closed Area Polygon", isOn: $viewModel.polygons[idx].isClosed)
                .font(.system(size: 11.5))
            Toggle("Show Edge Lengths", isOn: $viewModel.polygons[idx].showEdgeLengths)
                .font(.system(size: 11.5))
            Toggle("Lock Position", isOn: $viewModel.polygons[idx].isLocked)
                .font(.system(size: 11.5))
        }
    }

    private var polygonsListSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionHeader("Areas & Paths (\(viewModel.polygons.count))")
                Spacer()
                Button {
                    viewModel.togglePolygonPlacement()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.borderless)
                .disabled(!viewModel.hasImage)
                .help("Trace Polygon Area (⌘K)")
            }

            if viewModel.polygons.isEmpty {
                Text("No area or polyline measurements.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 2)
            } else {
                VStack(spacing: 4) {
                    ForEach(Array(viewModel.polygons.enumerated()), id: \.element.id) { idx, p in
                        let isSelected = p.id == viewModel.selectedPolygonID
                        HStack(spacing: 8) {
                            Image(systemName: p.isClosed ? "pentagon.fill" : "scribble")
                                .font(.system(size: 9.5))
                                .foregroundStyle(p.color.swiftUIColor)
                            Text(p.name.isEmpty ? "Area" : p.name)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                .lineLimit(1)
                            Spacer()
                            Text(p.isClosed
                                 ? PolygonMath.formatArea(pixelArea: p.pixelArea, unit: viewModel.appearance.lengthUnit, calibration: viewModel.appearance.calibration, decimalPlaces: viewModel.appearance.lengthDecimalPlaces)
                                 : RulerMath.format(pixels: p.pixelPerimeter, unit: viewModel.appearance.lengthUnit, calibration: viewModel.appearance.calibration, decimalPlaces: viewModel.appearance.lengthDecimalPlaces))
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(isSelected ? p.color.swiftUIColor : .secondary)

                            Button {
                                viewModel.polygons[idx].isVisible.toggle()
                            } label: {
                                Image(systemName: p.isVisible ? "eye" : "eye.slash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)

                            Button {
                                viewModel.deletePolygon(id: p.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.03))
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            viewModel.selection = .polygon(p.id)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Non-Destructive Image Visibility Adjustments

    private var imageEnhancementsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionHeader("Image Visibility")
                Spacer()
                if !viewModel.adjustments.isIdentity {
                    Button("Reset") {
                        viewModel.resetAdjustments()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Brightness")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%+.0f%%", viewModel.adjustments.brightness * 100))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Slider(value: $viewModel.adjustments.brightness, in: -0.5...0.5)
                    .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Contrast")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.0f%%", viewModel.adjustments.contrast * 100))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Slider(value: $viewModel.adjustments.contrast, in: 0.5...2.4)
                    .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Invert Colors (Blueprint / Negative)", isOn: $viewModel.adjustments.invertColors)
                Toggle("Highlight Edges (Sobel Contours)", isOn: $viewModel.adjustments.highlightEdges)
            }
            .font(.system(size: 11.5))
        }
    }

    // MARK: - Report & Session Export

    private var reportExportSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Export & Workspace")

            HStack(spacing: 6) {
                Button {
                    viewModel.copyMarkdownReportToClipboard()
                } label: {
                    Label("Copy Table", systemImage: "tablecells")
                        .font(.system(size: 11))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.totalItemCount == 0)

                Button {
                    viewModel.exportCSVReport()
                } label: {
                    Label("Export CSV", systemImage: "doc.text")
                        .font(.system(size: 11))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.totalItemCount == 0)
            }

            Button {
                viewModel.saveSession()
            } label: {
                Label("Save .caliper Workspace…", systemImage: "externaldrive.badge.plus")
                    .font(.system(size: 11))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .tracking(0.7)
    }
}
