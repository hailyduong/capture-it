import AppKit
import SwiftUI

struct ToolPropertiesPanel: View {
    @Bindable var document: CaptureDocument
    let onCommitChange: () -> Void

    private var selectedAnnotations: [Annotation] {
        document.selectedAnnotations
    }

    private var primarySelected: Annotation? {
        document.selectedAnnotation ?? selectedAnnotations.first
    }

    private var commonToolIfUniform: ToolType? {
        guard let first = selectedAnnotations.first else { return nil }
        return selectedAnnotations.allSatisfy { $0.toolType == first.toolType } ? first.toolType : nil
    }

    private var effectiveTool: ToolType {
        if let uniform = commonToolIfUniform {
            return uniform
        }
        if document.activeTool == .select, let selected = primarySelected {
            return selected.toolType
        }
        return document.activeTool
    }

    private var selectedTools: [ToolType] {
        selectedAnnotations.map(\.toolType)
    }

    private var showColor: Bool {
        selectedTools.isEmpty
            ? (effectiveTool != .blur && effectiveTool != .crop)
            : selectedTools.allSatisfy { $0 != .blur && $0 != .crop }
    }

    private var showShadow: Bool {
        selectedTools.isEmpty
            ? (effectiveTool != .blur && effectiveTool != .highlight && effectiveTool != .crop)
            : selectedTools.allSatisfy { $0 != .blur && $0 != .highlight && $0 != .crop }
    }

    private var showArrowCapsAndBezier: Bool {
        selectedTools.isEmpty
            ? (effectiveTool == .arrow)
            : selectedTools.allSatisfy { $0 == .arrow }
    }

    private var showStrokeStyle: Bool {
        let strokeTools: Set<ToolType> = [.arrow, .pen, .rectangle, .ellipse]
        return selectedTools.isEmpty
            ? strokeTools.contains(effectiveTool)
            : selectedTools.allSatisfy { strokeTools.contains($0) }
    }

    private var showWidth: Bool {
        let widthTools: Set<ToolType> = [.arrow, .pen, .rectangle, .ellipse, .callout, .highlight, .stepNumber]
        return selectedTools.isEmpty
            ? widthTools.contains(effectiveTool)
            : selectedTools.allSatisfy { widthTools.contains($0) }
    }

    private var showOpacity: Bool {
        selectedTools.isEmpty
            ? (effectiveTool != .crop)
            : selectedTools.allSatisfy { $0 != .crop }
    }

    private var showFill: Bool {
        selectedTools.isEmpty
            ? (effectiveTool == .rectangle || effectiveTool == .ellipse)
            : selectedTools.allSatisfy { $0 == .rectangle || $0 == .ellipse }
    }

    private var showFontSize: Bool {
        selectedTools.isEmpty
            ? (effectiveTool == .text || effectiveTool == .callout)
            : selectedTools.allSatisfy { $0 == .text || $0 == .callout }
    }

    private var showBlur: Bool {
        selectedTools.isEmpty
            ? (effectiveTool == .blur)
            : selectedTools.allSatisfy { $0 == .blur }
    }

    var body: some View {
        VStack(spacing: 0) {
            panelHeader
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if showColor {
                        colorSection
                        Divider()
                    }

                    if showShadow {
                        shadowSection
                        Divider()
                    }

                    if showArrowCapsAndBezier {
                        capsAndStyleSection
                        Divider()
                    } else if showStrokeStyle {
                        strokeStyleOnlySection
                        Divider()
                    }

                    if showWidth {
                        widthSliderSection
                    }

                    if showOpacity {
                        opacitySliderSection
                    }

                    if showArrowCapsAndBezier {
                        capSizeSection
                        bezierCurveSection
                    }

                    if showFill {
                        fillSection
                    }

                    if showFontSize {
                        fontSizeSection
                    }

                    if showBlur {
                        blurSection
                    }
                }
                .padding(12)
            }

            Divider()
            selectAllFooter
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    // MARK: - Header

    private var panelHeader: some View {
        HStack {
            if selectedAnnotations.count > 1 {
                if let uniform = commonToolIfUniform {
                    Label("\(uniform.label) (\(selectedAnnotations.count))", systemImage: uniform.systemImage)
                        .font(.subheadline.weight(.semibold))
                } else {
                    Label("\(selectedAnnotations.count) Items Selected", systemImage: "square.on.square")
                        .font(.subheadline.weight(.semibold))
                }
            } else {
                Label(effectiveTool.label, systemImage: effectiveTool.systemImage)
                    .font(.subheadline.weight(.semibold))
            }
            Spacer()
            Text("\(Int(document.imageSize.width)) × \(Int(document.imageSize.height))")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    // MARK: - Color

    private var colorSection: some View {
        let activeColor = primarySelected?.color ?? document.currentColor
        let isUniformColor = selectedAnnotations.isEmpty || selectedAnnotations.allSatisfy { $0.color == activeColor }

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Color")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                ColorPicker("", selection: Binding(
                    get: { activeColor.swiftUIColor },
                    set: { newSwiftUIColor in
                        let codable = CodableColor(color: newSwiftUIColor)
                        document.currentColor = codable
                        applyToSelected(recordUndo: true) { $0.color = codable }
                    }
                ), supportsOpacity: false)
                .labelsHidden()
                .controlSize(.small)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 6) {
                ForEach(Array(CodableColor.palette.enumerated()), id: \.offset) { _, swatch in
                    Circle()
                        .fill(swatch.swiftUIColor)
                        .frame(width: 20, height: 20)
                        .overlay(
                            Circle()
                                .stroke(Color.primary.opacity(0.28), lineWidth: 1)
                        )
                        .overlay(
                            Circle()
                                .stroke(Color.accentColor, lineWidth: (isUniformColor && activeColor == swatch) ? 2.5 : 0)
                                .padding(-2.5)
                        )
                        .onTapGesture {
                            document.currentColor = swatch
                            applyToSelected(recordUndo: true) { $0.color = swatch }
                        }
                }
            }
        }
    }

    // MARK: - Shadow (3x3 Direction Grid)

    private var shadowSection: some View {
        let activeShadow = primarySelected?.shadow ?? document.currentShadow
        let isUniformShadow = selectedAnnotations.isEmpty || selectedAnnotations.allSatisfy { $0.shadow == activeShadow }

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Shadow")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Toggle("On", isOn: Binding(
                    get: { activeShadow.isEnabled && activeShadow.direction != .none },
                    set: { enabled in
                        let nextDir: ShadowDirection = enabled
                            ? (activeShadow.direction == .none ? .bottomRight : activeShadow.direction)
                            : activeShadow.direction
                        let updated = ShadowSettings(isEnabled: enabled, direction: nextDir)
                        document.currentShadow = updated
                        applyToSelected(recordUndo: true) { $0.shadow = updated }
                    }
                ))
                .toggleStyle(.checkbox)
                .font(.caption)
            }

            HStack(spacing: 10) {
                VStack(spacing: 3) {
                    ForEach(0..<ShadowDirection.gridOrder.count, id: \.self) { row in
                        HStack(spacing: 3) {
                            ForEach(ShadowDirection.gridOrder[row], id: \.self) { dir in
                                let isSelected = isUniformShadow && activeShadow.isEnabled && activeShadow.direction == dir
                                Button {
                                    let updated = ShadowSettings(isEnabled: true, direction: dir)
                                    document.currentShadow = updated
                                    applyToSelected(recordUndo: true) { $0.shadow = updated }
                                } label: {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.08))
                                        .frame(width: 22, height: 18)
                                        .overlay(
                                            Circle()
                                                .fill(isSelected ? Color.white : Color.secondary.opacity(0.65))
                                                .frame(width: 5, height: 5)
                                                .offset(
                                                    x: dir.offset(distance: 4).width,
                                                    y: dir.offset(distance: 4).height
                                                )
                                        )
                                }
                                .buttonStyle(.plain)
                                .help(shadowDirectionLabel(dir))
                            }
                        }
                    }
                }

                Spacer()

                Button("None") {
                    let updated = ShadowSettings(isEnabled: false, direction: .none)
                    document.currentShadow = updated
                    applyToSelected(recordUndo: true) { $0.shadow = updated }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!activeShadow.isEnabled || activeShadow.direction == .none)
            }
        }
    }

    // MARK: - Caps & Stroke Style

    private var capsAndStyleSection: some View {
        let activeStartCap = primarySelected?.startCap ?? document.currentStartCap
        let activeEndCap = primarySelected?.endCap ?? document.currentEndCap
        let activeStyle = primarySelected?.strokeStyle ?? document.currentStrokeStyle

        let isLinePreset = (activeStartCap == .none || activeStartCap == .flat || activeStartCap == .round)
            && (activeEndCap == .none || activeEndCap == .flat || activeEndCap == .round)
        let isArrowPreset = activeStartCap == .none && activeEndCap == .arrow
        let isDoublePreset = activeStartCap == .arrow && activeEndCap == .arrow

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                presetButton("Line", icon: "line.diagonal", isActive: isLinePreset) {
                    document.currentStartCap = .none
                    document.currentEndCap = .none
                    applyToSelected(recordUndo: true) {
                        $0.startCap = .none
                        $0.endCap = .none
                    }
                }
                presetButton("Arrow", icon: "arrow.up.right", isActive: isArrowPreset) {
                    document.currentStartCap = .none
                    document.currentEndCap = .arrow
                    applyToSelected(recordUndo: true) {
                        $0.startCap = .none
                        $0.endCap = .arrow
                    }
                }
                presetButton("Double", icon: "arrow.left.and.right", isActive: isDoublePreset) {
                    document.currentStartCap = .arrow
                    document.currentEndCap = .arrow
                    applyToSelected(recordUndo: true) {
                        $0.startCap = .arrow
                        $0.endCap = .arrow
                    }
                }
            }

            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Start")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Picker("Start Cap", selection: Binding(
                        get: { activeStartCap },
                        set: { newCap in
                            document.currentStartCap = newCap
                            applyToSelected(recordUndo: true) { $0.startCap = newCap }
                        }
                    )) {
                        ForEach(ArrowCapStyle.allCases, id: \.self) { cap in
                            Text(cap.label).tag(cap)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("End")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Picker("End Cap", selection: Binding(
                        get: { activeEndCap },
                        set: { newCap in
                            document.currentEndCap = newCap
                            applyToSelected(recordUndo: true) { $0.endCap = newCap }
                        }
                    )) {
                        ForEach(ArrowCapStyle.allCases, id: \.self) { cap in
                            Text(cap.label).tag(cap)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("Style")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                StrokeStyleSelector(selection: Binding(
                    get: { activeStyle },
                    set: { newStyle in
                        document.currentStrokeStyle = newStyle
                        applyToSelected(recordUndo: true) { $0.strokeStyle = newStyle }
                    }
                ))
            }
        }
    }

    private func presetButton(_ title: String, icon: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption2.weight(.medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        }
        .buttonStyle(.bordered)
        .tint(isActive ? .accentColor : .secondary)
        .controlSize(.small)
    }

    private var strokeStyleOnlySection: some View {
        let activeStyle = primarySelected?.strokeStyle ?? document.currentStrokeStyle

        return VStack(alignment: .leading, spacing: 6) {
            Text("Stroke Style")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            StrokeStyleSelector(selection: Binding(
                get: { activeStyle },
                set: { newStyle in
                    document.currentStrokeStyle = newStyle
                    applyToSelected(recordUndo: true) { $0.strokeStyle = newStyle }
                }
            ))
        }
    }

    // MARK: - Width & Opacity

    private var widthSliderSection: some View {
        let activeWidth = primarySelected?.strokeWidth ?? document.currentStrokeWidth

        return PropertySliderRow(
            title: "Width",
            value: Binding(
                get: { activeWidth },
                set: { newVal in
                    let clamped = max(1, min(24, newVal))
                    document.currentStrokeWidth = clamped
                    applyToSelected(recordUndo: false) { $0.strokeWidth = clamped }
                }
            ),
            range: 1...24,
            step: 1,
            unitSuffix: "px",
            onBeginEdit: { document.recordUndoSnapshot() },
            onEndEdit: { onCommitChange() }
        )
    }

    private var opacitySliderSection: some View {
        let activeOpacity = (primarySelected?.opacity ?? document.currentOpacity) * 100

        return PropertySliderRow(
            title: "Opacity",
            value: Binding(
                get: { activeOpacity },
                set: { newPercent in
                    let clamped = max(0, min(100, newPercent))
                    let unit = clamped / 100.0
                    document.currentOpacity = unit
                    applyToSelected(recordUndo: false) { $0.opacity = unit }
                }
            ),
            range: 0...100,
            step: 5,
            unitSuffix: "%",
            onBeginEdit: { document.recordUndoSnapshot() },
            onEndEdit: { onCommitChange() }
        )
    }

    // MARK: - Cap Sizes & Bezier Curve

    private var capSizeSection: some View {
        let startCap = primarySelected?.startCap ?? document.currentStartCap
        let endCap = primarySelected?.endCap ?? document.currentEndCap
        let startSize = primarySelected?.startCapSize ?? document.currentStartCapSize
        let endSize = primarySelected?.endCapSize ?? document.currentEndCapSize

        return VStack(alignment: .leading, spacing: 10) {
            PropertySliderRow(
                title: "Start Size",
                value: Binding(
                    get: { startSize },
                    set: { newVal in
                        let clamped = max(1, min(10, newVal))
                        document.currentStartCapSize = clamped
                        applyToSelected(recordUndo: false) { $0.startCapSize = clamped }
                    }
                ),
                range: 1...10,
                step: 1,
                unitSuffix: "",
                isDisabled: !startCap.hasAdjustableSize,
                onBeginEdit: { document.recordUndoSnapshot() },
                onEndEdit: { onCommitChange() }
            )

            PropertySliderRow(
                title: "End Size",
                value: Binding(
                    get: { endSize },
                    set: { newVal in
                        let clamped = max(1, min(10, newVal))
                        document.currentEndCapSize = clamped
                        applyToSelected(recordUndo: false) { $0.endCapSize = clamped }
                    }
                ),
                range: 1...10,
                step: 1,
                unitSuffix: "",
                isDisabled: !endCap.hasAdjustableSize,
                onBeginEdit: { document.recordUndoSnapshot() },
                onEndEdit: { onCommitChange() }
            )
        }
    }

    private var bezierCurveSection: some View {
        let isCurved: Bool = {
            if let selected = primarySelected {
                switch selected.kind {
                case .arrow(_, _, let cp), .line(_, _, let cp):
                    return cp != nil
                default:
                    break
                }
            }
            return document.currentBezierCurve
        }()

        return Toggle("Bezier Curve", isOn: Binding(
            get: { isCurved },
            set: { enabled in
                document.currentBezierCurve = enabled
                applyToSelected(recordUndo: true) { annotation in
                    switch annotation.kind {
                    case .arrow(let start, let end, let cp):
                        let nextCP = enabled ? (cp ?? Annotation.defaultControlPoint(from: start, to: end)) : nil
                        annotation.kind = .arrow(start: start, end: end, controlPoint: nextCP)
                    case .line(let start, let end, let cp):
                        let nextCP = enabled ? (cp ?? Annotation.defaultControlPoint(from: start, to: end)) : nil
                        annotation.kind = .line(start: start, end: end, controlPoint: nextCP)
                    default:
                        break
                    }
                }
            }
        ))
        .toggleStyle(.checkbox)
        .font(.caption.weight(.medium))
    }

    // MARK: - Shape / Text / Blur Specific

    private var fillSection: some View {
        let isFilled: Bool = {
            if let selected = primarySelected {
                switch selected.kind {
                case .rectangle(_, _, let filled), .ellipse(_, let filled):
                    return filled
                default:
                    break
                }
            }
            return document.shapeFilled
        }()

        return Toggle("Fill Shape", isOn: Binding(
            get: { isFilled },
            set: { filled in
                document.shapeFilled = filled
                applyToSelected(recordUndo: true) { annotation in
                    switch annotation.kind {
                    case .rectangle(let rect, let cornerRadius, _):
                        annotation.kind = .rectangle(rect: rect, cornerRadius: cornerRadius, filled: filled)
                    case .ellipse(let rect, _):
                        annotation.kind = .ellipse(rect: rect, filled: filled)
                    default:
                        break
                    }
                }
            }
        ))
        .toggleStyle(.checkbox)
        .font(.caption.weight(.medium))
    }

    private var fontSizeSection: some View {
        let activeFontSize: CGFloat = {
            if let selected = primarySelected {
                switch selected.kind {
                case .text(_, _, let size, _, _), .callout(_, _, _, let size):
                    return size
                default:
                    break
                }
            }
            return document.currentFontSize
        }()

        return PropertySliderRow(
            title: "Font Size",
            value: Binding(
                get: { activeFontSize },
                set: { newSize in
                    let clamped = max(12, min(72, newSize))
                    document.currentFontSize = clamped
                    applyToSelected(recordUndo: false) { annotation in
                        switch annotation.kind {
                        case .text(let rect, let content, _, let bold, let hasBg):
                            annotation.kind = .text(rect: rect, content: content, fontSize: clamped, bold: bold, hasBackground: hasBg)
                        case .callout(let rect, let tailTip, let content, _):
                            annotation.kind = .callout(rect: rect, tailTip: tailTip, content: content, fontSize: clamped)
                        default:
                            break
                        }
                    }
                }
            ),
            range: 12...72,
            step: 2,
            unitSuffix: "pt",
            onBeginEdit: { document.recordUndoSnapshot() },
            onEndEdit: { onCommitChange() }
        )
    }

    private var blurSection: some View {
        let activeStyle: BlurStyle = {
            if case .blur(_, let style, _) = primarySelected?.kind {
                return style
            }
            return document.currentBlurStyle
        }()
        let activeIntensity: CGFloat = {
            if case .blur(_, _, let intensity) = primarySelected?.kind {
                return intensity
            }
            return document.currentBlurIntensity
        }()

        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Blur Style")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Picker("Blur Style", selection: Binding(
                    get: { activeStyle },
                    set: { newStyle in
                        document.currentBlurStyle = newStyle
                        applyToSelected(recordUndo: true) { annotation in
                            if case .blur(let rect, _, let intensity) = annotation.kind {
                                annotation.kind = .blur(rect: rect, style: newStyle, intensity: intensity)
                            }
                        }
                    }
                )) {
                    ForEach(BlurStyle.allCases, id: \.self) { style in
                        Text(style.label).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
            }

            PropertySliderRow(
                title: "Intensity",
                value: Binding(
                    get: { activeIntensity },
                    set: { newVal in
                        let clamped = max(8, min(48, newVal))
                        document.currentBlurIntensity = clamped
                        applyToSelected(recordUndo: false) { annotation in
                            if case .blur(let rect, let style, _) = annotation.kind {
                                annotation.kind = .blur(rect: rect, style: style, intensity: clamped)
                            }
                        }
                    }
                ),
                range: 8...48,
                step: 2,
                unitSuffix: "",
                onBeginEdit: { document.recordUndoSnapshot() },
                onEndEdit: { onCommitChange() }
            )
        }
    }

    // MARK: - Footer (Select All)

    private var selectAllFooter: some View {
        let targetTool = commonToolIfUniform ?? effectiveTool
        let isMixed = selectedAnnotations.count > 1 && commonToolIfUniform == nil
        let matchingCount = document.annotations.filter { $0.toolType == targetTool }.count

        return VStack(spacing: 6) {
            if selectedAnnotations.count > 1 {
                Text(isMixed
                    ? "\(selectedAnnotations.count) items selected (common properties)"
                    : "\(selectedAnnotations.count) \(targetTool.label.lowercased())s selected")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Button {
                document.selectAll(ofTool: targetTool)
            } label: {
                Text(isMixed ? "Mixed Selection" : "Select All (\(targetTool.label))")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isMixed || targetTool == .select || targetTool == .crop || matchingCount == 0)
        }
        .padding(12)
    }

    // MARK: - Helpers

    private func applyToSelected(recordUndo: Bool, _ mutate: (inout Annotation) -> Void) {
        let selected = document.selectedAnnotations
        guard !selected.isEmpty else { return }
        if recordUndo {
            document.recordUndoSnapshot()
        }
        for var item in selected {
            mutate(&item)
            document.updateAnnotation(item)
        }
        if recordUndo {
            onCommitChange()
        }
    }

    private func shadowDirectionLabel(_ dir: ShadowDirection) -> String {
        switch dir {
        case .none: return "No Shadow"
        case .topLeft: return "Top Left"
        case .top: return "Top"
        case .topRight: return "Top Right"
        case .left: return "Left"
        case .center: return "Center"
        case .right: return "Right"
        case .bottomLeft: return "Bottom Left"
        case .bottom: return "Bottom"
        case .bottomRight: return "Bottom Right"
        }
    }
}

private struct PropertySliderRow: View {
    let title: String
    @Binding var value: CGFloat
    let range: ClosedRange<CGFloat>
    let step: CGFloat
    let unitSuffix: String
    var isDisabled: Bool = false
    let onBeginEdit: () -> Void
    let onEndEdit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isDisabled ? .tertiary : .secondary)
                Spacer()
                HStack(spacing: 2) {
                    TextField("", value: Binding(
                        get: { Int(value.rounded()) },
                        set: { newInt in
                            onBeginEdit()
                            value = CGFloat(newInt)
                            onEndEdit()
                        }
                    ), format: .number)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .font(.caption.monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .frame(width: 44)

                    if !unitSuffix.isEmpty {
                        Text(unitSuffix)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Slider(value: $value, in: range, step: step) { editing in
                if editing {
                    onBeginEdit()
                } else {
                    onEndEdit()
                }
            }
            .controlSize(.small)
        }
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.5 : 1.0)
    }
}

// MARK: - Visual Stroke Style Picker

private struct StrokeStyleSelector: View {
    @Binding var selection: StrokeStyleKind
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            HStack(spacing: 8) {
                StrokeStylePreview(style: selection)
                    .frame(width: 72, height: 16)
                Text(selection.label)
                    .font(.caption)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.primary.opacity(0.14), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isPresented, arrowEdge: .leading) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(StrokeStyleKind.allCases, id: \.self) { style in
                    Button {
                        selection = style
                        isPresented = false
                    } label: {
                        HStack(spacing: 10) {
                            StrokeStylePreview(style: style)
                                .frame(width: 92, height: 18)
                            Text(style.label)
                                .font(.caption)
                                .foregroundStyle(.primary)
                            Spacer()
                            if style == selection {
                                Image(systemName: "checkmark")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .fill(style == selection ? Color.accentColor.opacity(0.14) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .frame(width: 210)
        }
    }
}

private struct StrokeStylePreview: View {
    let style: StrokeStyleKind

    var body: some View {
        Canvas { context, size in
            let padX: CGFloat = 4
            let width = max(4, size.width - padX * 2)
            let midY = size.height / 2

            if style == .dashed || style == .dotted {
                var line = Path()
                line.move(to: CGPoint(x: padX, y: midY))
                line.addLine(to: CGPoint(x: padX + width, y: midY))
                let dash: [CGFloat] = style == .dashed ? [8, 4] : [1.5, 5.5]
                context.stroke(
                    line,
                    with: .foreground,
                    style: StrokeStyle(lineWidth: 3.0, lineCap: .round, dash: dash)
                )
                return
            }

            let halfBase = size.height * 0.28
            let steps = 60
            var topPoints: [CGPoint] = []
            var bottomPoints: [CGPoint] = []
            topPoints.reserveCapacity(steps + 1)
            bottomPoints.reserveCapacity(steps + 1)

            for i in 0...steps {
                let t = CGFloat(i) / CGFloat(steps)
                let x = padX + width * t
                let profile = AnnotationRenderer.widthProfile(for: style, t: t)
                topPoints.append(CGPoint(x: x, y: midY - halfBase * profile.top))
                bottomPoints.append(CGPoint(x: x, y: midY + halfBase * profile.bottom))
            }

            var path = Path()
            if let first = topPoints.first {
                path.move(to: first)
                for pt in topPoints.dropFirst() {
                    path.addLine(to: pt)
                }
                for pt in bottomPoints.reversed() {
                    path.addLine(to: pt)
                }
                path.closeSubpath()
            }
            context.fill(path, with: .foreground)
        }
    }
}
