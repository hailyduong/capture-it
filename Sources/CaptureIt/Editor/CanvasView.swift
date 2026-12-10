import AppKit
import SwiftUI

struct CanvasView: View {
    @Bindable var document: CaptureDocument
    let onCommitChange: () -> Void

    @State private var draftAnnotation: Annotation?
    @State private var dragMode: DragMode?
    @State private var dragStartImagePoint: CGPoint?
    @State private var originalAnnotationForDrag: Annotation?
    @State private var originalMultiAnnotationsForDrag: [Annotation] = []
    @State private var marqueeRect: CGRect?
    @State private var inlineText: String = ""
    @FocusState private var isInlineTextFocused: Bool

    private enum DragMode {
        case creating
        case movingAnnotation
        case movingHandle(AnnotationHandle)
        case marqueeSelecting
        case cropping
    }

    var body: some View {
        GeometryReader { viewport in
            let fitScale = computeFitScale(viewportSize: viewport.size)
            let scale = document.zoomScale ?? fitScale
            let pad = document.effects.canvasPadding
            let displaySize = CGSize(
                width: document.canvasSize.width * scale,
                height: document.canvasSize.height * scale
            )

            ScrollView([.horizontal, .vertical]) {
                ZStack(alignment: .topLeading) {
                    Color.clear
                        .frame(
                            width: max(viewport.size.width, displaySize.width + 48),
                            height: max(viewport.size.height, displaySize.height + 48)
                        )

                    ZStack(alignment: .topLeading) {
                        // Base image (with Snagit effects) + Annotations layer
                        Canvas { graphicsContext, _ in
                            graphicsContext.withCGContext { cgCtx in
                                cgCtx.saveGState()
                                cgCtx.scaleBy(x: scale, y: scale)

                                AnnotationRenderer.drawBaseImageWithEffects(
                                    baseImage: document.baseImage,
                                    effects: document.effects,
                                    in: cgCtx
                                )

                                cgCtx.translateBy(x: pad, y: pad)
                                for annotation in document.annotations {
                                    AnnotationRenderer.draw(
                                        annotation: annotation,
                                        in: cgCtx,
                                        baseImage: document.baseImage
                                    )
                                }
                                if let draft = draftAnnotation {
                                    AnnotationRenderer.draw(
                                        annotation: draft,
                                        in: cgCtx,
                                        baseImage: document.baseImage
                                    )
                                }
                                cgCtx.restoreGState()
                            }
                        }
                        .frame(width: displaySize.width, height: displaySize.height)
                        .allowsHitTesting(false)

                        // Selection outline & handles
                        if !document.selectedAnnotations.isEmpty, document.activeTool != .crop {
                            ForEach(document.selectedAnnotations) { selected in
                                SelectionOverlay(
                                    annotation: selected,
                                    showHandles: document.selectedAnnotations.count == 1,
                                    scale: scale,
                                    padding: pad
                                )
                                .allowsHitTesting(false)
                            }
                        }

                        // Marquee selection box
                        if let marquee = marqueeRect {
                            MarqueeOverlay(rect: marquee, scale: scale, padding: pad)
                                .allowsHitTesting(false)
                        }

                        // Crop overlay
                        if document.activeTool == .crop, let cropRect = document.pendingCropRect {
                            CropOverlay(cropRect: cropRect, imageSize: document.imageSize, scale: scale, padding: pad)
                                .allowsHitTesting(false)
                        }

                        // Inline text editor when editing text or callout
                        if let editingID = document.editingTextAnnotationID,
                           let editingAnnotation = document.annotations.first(where: { $0.id == editingID }) {
                            inlineEditor(for: editingAnnotation, scale: scale, padding: pad)
                        }
                    }
                    .frame(width: displaySize.width, height: displaySize.height)
                    .shadow(color: document.effects.hasDropShadow ? .clear : .black.opacity(0.45), radius: 14, y: 4)
                    .contentShape(Rectangle())
                    .gesture(canvasDragGesture(scale: scale, padding: pad))
                    .onTapGesture(count: 2) { location in
                        handleDoubleClick(at: toImagePoint(location, scale: scale, padding: pad))
                    }
                    .frame(
                        maxWidth: .infinity,
                        maxHeight: .infinity,
                        alignment: .center
                    )
                    .padding(24)
                }
            }
            .background(Color(nsColor: NSColor(white: 0.14, alpha: 1.0)))
            .overlay(alignment: .bottom) {
                if document.activeTool == .crop, document.pendingCropRect != nil {
                    cropActionBar
                        .padding(.bottom, 16)
                }
            }
        }
    }

    private var cropActionBar: some View {
        HStack(spacing: 12) {
            Text("Drag to adjust crop")
                .font(.caption)
                .foregroundStyle(.secondary)

            Button("Cancel") {
                document.cancelCrop()
            }
            .keyboardShortcut(.escape, modifiers: [])

            Button("Apply Crop") {
                document.applyCrop()
                onCommitChange()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.return, modifiers: [])
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .shadow(radius: 8)
    }

    @ViewBuilder
    private func inlineEditor(for annotation: Annotation, scale: CGFloat, padding: CGFloat) -> some View {
        let rect: CGRect = {
            switch annotation.kind {
            case .text(let r, _, _, _, _): return r.standardized
            case .callout(let r, _, _, _): return r.standardized
            default: return annotation.boundingBox
            }
        }()

        let viewRect = CGRect(
            x: (rect.minX + padding) * scale,
            y: (rect.minY + padding) * scale,
            width: max(140, rect.width * scale),
            height: max(44, rect.height * scale)
        )

        VStack(spacing: 6) {
            TextField("Type text…", text: $inlineText, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .medium))
                .padding(8)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.accentColor, lineWidth: 1.5))
                .focused($isInlineTextFocused)
                .onSubmit {
                    commitInlineText()
                }

            HStack {
                Spacer()
                Button("Done") {
                    commitInlineText()
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(width: max(180, viewRect.width))
        .position(x: viewRect.midX, y: viewRect.maxY + 34)
        .onAppear {
            switch annotation.kind {
            case .text(_, let content, _, _, _): inlineText = content
            case .callout(_, _, let content, _): inlineText = content
            default: inlineText = ""
            }
            isInlineTextFocused = true
        }
    }

    private func commitInlineText() {
        guard let editingID = document.editingTextAnnotationID,
              var annotation = document.annotations.first(where: { $0.id == editingID }) else {
            document.editingTextAnnotationID = nil
            return
        }
        let finalText = inlineText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Text" : inlineText
        switch annotation.kind {
        case .text(let rect, _, let fontSize, let bold, let hasBackground):
            annotation.kind = .text(rect: rect, content: finalText, fontSize: fontSize, bold: bold, hasBackground: hasBackground)
        case .callout(let rect, let tailTip, _, let fontSize):
            annotation.kind = .callout(rect: rect, tailTip: tailTip, content: finalText, fontSize: fontSize)
        default:
            break
        }
        document.updateAnnotation(annotation)
        document.editingTextAnnotationID = nil
        onCommitChange()
    }

    private func computeFitScale(viewportSize: CGSize) -> CGFloat {
        let availW = max(100, viewportSize.width - 48)
        let availH = max(100, viewportSize.height - 48)
        let canvasW = max(1, document.canvasSize.width)
        let canvasH = max(1, document.canvasSize.height)
        return min(availW / canvasW, availH / canvasH, 1.0)
    }

    private func toImagePoint(_ viewPoint: CGPoint, scale: CGFloat, padding: CGFloat) -> CGPoint {
        CGPoint(
            x: max(0, min(document.imageSize.width, viewPoint.x / scale - padding)),
            y: max(0, min(document.imageSize.height, viewPoint.y / scale - padding))
        )
    }

    private func handleDoubleClick(at imagePoint: CGPoint) {
        for annotation in document.annotations.reversed() {
            if annotation.hitTest(point: imagePoint, tolerance: 14) {
                switch annotation.kind {
                case .text, .callout:
                    document.selectedAnnotationID = annotation.id
                    document.editingTextAnnotationID = annotation.id
                    return
                default:
                    break
                }
            }
        }
    }

    private func canvasDragGesture(scale: CGFloat, padding: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let startPt = toImagePoint(value.startLocation, scale: scale, padding: padding)
                let currentPt = toImagePoint(value.location, scale: scale, padding: padding)

                if dragMode == nil {
                    beginDrag(at: startPt, scale: scale)
                }

                updateDrag(from: startPt, to: currentPt)
            }
            .onEnded { value in
                let startPt = toImagePoint(value.startLocation, scale: scale, padding: padding)
                let endPt = toImagePoint(value.location, scale: scale, padding: padding)
                endDrag(from: startPt, to: endPt)
            }
    }

    private func beginDrag(at startPt: CGPoint, scale: CGFloat) {
        if document.editingTextAnnotationID != nil {
            commitInlineText()
        }

        if document.activeTool == .crop {
            dragMode = .cropping
            document.pendingCropRect = CGRect(origin: startPt, size: .zero)
            return
        }

        if document.activeTool == .select {
            if let selected = document.selectedAnnotation {
                let handleTolerance = max(12, 14 / scale)
                for handlePos in selected.handles {
                    if handlePos.point.distance(to: startPt) <= handleTolerance {
                        document.recordUndoSnapshot()
                        originalAnnotationForDrag = selected
                        dragStartImagePoint = startPt
                        dragMode = .movingHandle(handlePos.handle)
                        return
                    }
                }
            }

            let tolerance = max(12, 14 / scale)
            if let hit = document.annotations.reversed().first(where: { $0.hitTest(point: startPt, tolerance: tolerance) }) {
                if NSEvent.modifierFlags.contains(.shift) {
                    if document.selectedAnnotationIDs.contains(hit.id) {
                        document.selectedAnnotationIDs.remove(hit.id)
                    } else {
                        document.selectedAnnotationIDs.insert(hit.id)
                    }
                    document.selectedAnnotationID = document.selectedAnnotationIDs.first
                } else if !document.selectedAnnotationIDs.contains(hit.id) {
                    document.selectedAnnotationID = hit.id
                }
                document.recordUndoSnapshot()
                originalAnnotationForDrag = hit
                originalMultiAnnotationsForDrag = document.selectedAnnotations
                dragStartImagePoint = startPt
                dragMode = .movingAnnotation
            } else {
                document.selectedAnnotationID = nil
                dragStartImagePoint = startPt
                marqueeRect = CGRect(origin: startPt, size: .zero)
                dragMode = .marqueeSelecting
            }
            return
        }

        dragMode = .creating
        dragStartImagePoint = startPt
        draftAnnotation = makeInitialDraft(at: startPt)
    }

    private func updateDrag(from startPt: CGPoint, to currentPt: CGPoint) {
        switch dragMode {
        case .cropping:
            document.pendingCropRect = CGRect.enclosing(startPt, currentPt)

        case .movingAnnotation:
            guard let dragOrigin = dragStartImagePoint else { return }
            let delta = CGSize(width: currentPt.x - dragOrigin.x, height: currentPt.y - dragOrigin.y)
            if !originalMultiAnnotationsForDrag.isEmpty {
                for orig in originalMultiAnnotationsForDrag {
                    document.updateAnnotation(orig.translated(by: delta))
                }
            } else if let original = originalAnnotationForDrag {
                document.updateAnnotation(original.translated(by: delta))
            }

        case .marqueeSelecting:
            let rect = CGRect.enclosing(startPt, currentPt)
            marqueeRect = rect
            let ids = document.annotations
                .filter { $0.boundingBox.intersects(rect) }
                .map(\.id)
            document.selectedAnnotationIDs = Set(ids)
            document.selectedAnnotationID = ids.first

        case .movingHandle(let handle):
            guard let original = originalAnnotationForDrag else { return }
            document.updateAnnotation(original.movedHandle(handle, to: currentPt))

        case .creating:
            guard var draft = draftAnnotation else { return }
            switch draft.kind {
            case .arrow:
                let cp = document.currentBezierCurve ? Annotation.defaultControlPoint(from: startPt, to: currentPt) : nil
                draft.kind = .arrow(start: startPt, end: currentPt, controlPoint: cp)
            case .line:
                let cp = document.currentBezierCurve ? Annotation.defaultControlPoint(from: startPt, to: currentPt) : nil
                draft.kind = .line(start: startPt, end: currentPt, controlPoint: cp)
            case .freehand(var points):
                if points.last?.distance(to: currentPt) ?? 999 > 2.5 {
                    points.append(currentPt)
                    draft.kind = .freehand(points: points)
                }
            case .rectangle(_, let cornerRadius, let filled):
                draft.kind = .rectangle(rect: CGRect.enclosing(startPt, currentPt), cornerRadius: cornerRadius, filled: filled)
            case .ellipse(_, let filled):
                draft.kind = .ellipse(rect: CGRect.enclosing(startPt, currentPt), filled: filled)
            case .text(_, let content, let fontSize, let bold, let hasBackground):
                draft.kind = .text(rect: CGRect.enclosing(startPt, currentPt), content: content, fontSize: fontSize, bold: bold, hasBackground: hasBackground)
            case .callout(_, _, let content, let fontSize):
                let rect = CGRect.enclosing(startPt, currentPt)
                let tailTip = CGPoint(x: rect.minX + 16, y: rect.maxY + 34)
                draft.kind = .callout(rect: rect, tailTip: tailTip, content: content, fontSize: fontSize)
            case .highlight(var points):
                if points.last?.distance(to: currentPt) ?? 999 > 3 {
                    points.append(currentPt)
                    draft.kind = .highlight(points: points)
                }
            case .blur(_, let style, let intensity):
                draft.kind = .blur(rect: CGRect.enclosing(startPt, currentPt), style: style, intensity: intensity)
            case .stepNumber:
                break
            }
            draftAnnotation = draft

        case .none:
            break
        }
    }

    private func endDrag(from startPt: CGPoint, to endPt: CGPoint) {
        defer {
            dragMode = nil
            dragStartImagePoint = nil
            originalAnnotationForDrag = nil
            originalMultiAnnotationsForDrag = []
            marqueeRect = nil
            draftAnnotation = nil
        }

        switch dragMode {
        case .cropping:
            if let rect = document.pendingCropRect, rect.width < 12 || rect.height < 12 {
                document.pendingCropRect = nil
            }
        case .marqueeSelecting:
            if let rect = marqueeRect, rect.width < 4 && rect.height < 4 {
                document.selectedAnnotationID = nil
            }
        case .movingAnnotation, .movingHandle:
            onCommitChange()
        case .creating:
            guard var draft = draftAnnotation else { return }
            let dragDist = startPt.distance(to: endPt)

            switch draft.kind {
            case .stepNumber:
                document.addAnnotation(draft, select: true)
                onCommitChange()
            case .text(_, let content, let fontSize, let bold, let hasBackground):
                let rect = dragDist < 12
                    ? CGRect(x: startPt.x, y: startPt.y, width: 220, height: 64)
                    : CGRect.enclosing(startPt, endPt)
                draft.kind = .text(rect: rect, content: content, fontSize: fontSize, bold: bold, hasBackground: hasBackground)
                document.addAnnotation(draft, select: true)
                document.editingTextAnnotationID = draft.id
                onCommitChange()
            case .callout(_, _, let content, let fontSize):
                let rect = dragDist < 12
                    ? CGRect(x: startPt.x, y: startPt.y, width: 240, height: 96)
                    : CGRect.enclosing(startPt, endPt)
                let tailTip = CGPoint(x: rect.minX + 24, y: rect.maxY + 42)
                draft.kind = .callout(rect: rect, tailTip: tailTip, content: content, fontSize: fontSize)
                document.addAnnotation(draft, select: true)
                document.editingTextAnnotationID = draft.id
                onCommitChange()
            default:
                if dragDist >= 6 {
                    document.addAnnotation(draft, select: true)
                    onCommitChange()
                } else if let hit = document.annotations.reversed().first(where: { $0.hitTest(point: endPt, tolerance: 12) }) {
                    // Clicking an existing object while using a drawing tool switches to Select & selects it
                    document.activeTool = .select
                    document.selectedAnnotationID = hit.id
                }
            }
        case .none:
            break
        }
    }

    private func makeInitialDraft(at point: CGPoint) -> Annotation {
        let color = document.currentColor
        let stroke = document.currentStrokeWidth
        let style = document.currentStrokeStyle
        let opacity = document.currentOpacity
        let shadow = document.currentShadow
        switch document.activeTool {
        case .arrow:
            return Annotation(
                kind: .arrow(start: point, end: point, controlPoint: document.currentBezierCurve ? point : nil),
                color: color,
                strokeWidth: stroke,
                strokeStyle: style,
                opacity: opacity,
                startCap: document.currentStartCap,
                endCap: document.currentEndCap,
                startCapSize: document.currentStartCapSize,
                endCapSize: document.currentEndCapSize,
                shadow: shadow
            )
        case .pen:
            return Annotation(kind: .freehand(points: [point]), color: color, strokeWidth: stroke, strokeStyle: style, opacity: opacity, shadow: shadow)
        case .rectangle:
            return Annotation(kind: .rectangle(rect: CGRect(origin: point, size: .zero), cornerRadius: 6, filled: document.shapeFilled), color: color, strokeWidth: stroke, strokeStyle: style, opacity: opacity, shadow: shadow)
        case .ellipse:
            return Annotation(kind: .ellipse(rect: CGRect(origin: point, size: .zero), filled: document.shapeFilled), color: color, strokeWidth: stroke, strokeStyle: style, opacity: opacity, shadow: shadow)
        case .text:
            return Annotation(kind: .text(rect: CGRect(origin: point, size: .zero), content: "Text", fontSize: document.currentFontSize, bold: true, hasBackground: false), color: color, strokeWidth: stroke, opacity: opacity, shadow: shadow)
        case .callout:
            return Annotation(kind: .callout(rect: CGRect(origin: point, size: .zero), tailTip: point, content: "Callout", fontSize: document.currentFontSize), color: color, strokeWidth: stroke, opacity: opacity, shadow: shadow)
        case .stepNumber:
            let radius = max(18, stroke * 3.2)
            return Annotation(kind: .stepNumber(center: point, number: document.nextStepNumber, radius: radius), color: color, strokeWidth: stroke, opacity: opacity, shadow: shadow)
        case .highlight:
            return Annotation(kind: .highlight(points: [point]), color: .snagitYellow, strokeWidth: stroke, opacity: opacity, shadow: ShadowSettings(isEnabled: false, direction: .none))
        case .blur:
            return Annotation(kind: .blur(rect: CGRect(origin: point, size: .zero), style: document.currentBlurStyle, intensity: document.currentBlurIntensity), color: color, strokeWidth: stroke, opacity: opacity, shadow: ShadowSettings(isEnabled: false, direction: .none))
        case .select, .crop:
            return Annotation(kind: .rectangle(rect: .zero, cornerRadius: 0, filled: false), color: color, strokeWidth: stroke, opacity: opacity, shadow: shadow)
        }
    }
}

private struct SelectionOverlay: View {
    let annotation: Annotation
    let showHandles: Bool
    let scale: CGFloat
    let padding: CGFloat

    var body: some View {
        let box = annotation.boundingBox
        let viewBox = CGRect(
            x: (box.minX + padding) * scale,
            y: (box.minY + padding) * scale,
            width: box.width * scale,
            height: box.height * scale
        )

        ZStack(alignment: .topLeading) {
            Rectangle()
                .stroke(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .foregroundStyle(Color.accentColor)
                .frame(width: max(1, viewBox.width), height: max(1, viewBox.height))
                .position(x: viewBox.midX, y: viewBox.midY)

            if showHandles {
                if case .arrow(let start, let end, let cp?) = annotation.kind {
                    bezierGuideLines(start: start, control: cp, end: end)
                } else if case .line(let start, let end, let cp?) = annotation.kind {
                    bezierGuideLines(start: start, control: cp, end: end)
                }

                ForEach(annotation.handles) { handle in
                    let isControl = handle.handle == .controlPoint
                    Circle()
                        .fill(isControl ? Color.yellow : Color.white)
                        .overlay(Circle().stroke(Color.accentColor, lineWidth: 2))
                        .frame(width: isControl ? 12 : 11, height: isControl ? 12 : 11)
                        .position(x: (handle.point.x + padding) * scale, y: (handle.point.y + padding) * scale)
                }
            }
        }
    }

    private func bezierGuideLines(start: CGPoint, control: CGPoint, end: CGPoint) -> some View {
        Path { path in
            let s = CGPoint(x: (start.x + padding) * scale, y: (start.y + padding) * scale)
            let c = CGPoint(x: (control.x + padding) * scale, y: (control.y + padding) * scale)
            let e = CGPoint(x: (end.x + padding) * scale, y: (end.y + padding) * scale)
            path.move(to: s)
            path.addLine(to: c)
            path.addLine(to: e)
        }
        .stroke(style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        .foregroundStyle(Color.yellow.opacity(0.85))
    }
}

private struct MarqueeOverlay: View {
    let rect: CGRect
    let scale: CGFloat
    let padding: CGFloat

    var body: some View {
        let r = rect.standardized
        let viewR = CGRect(
            x: (r.minX + padding) * scale,
            y: (r.minY + padding) * scale,
            width: r.width * scale,
            height: r.height * scale
        )
        Rectangle()
            .fill(Color.accentColor.opacity(0.14))
            .overlay(Rectangle().stroke(Color.accentColor, lineWidth: 1.5))
            .frame(width: max(1, viewR.width), height: max(1, viewR.height))
            .position(x: viewR.midX, y: viewR.midY)
    }
}

private struct CropOverlay: View {
    let cropRect: CGRect
    let imageSize: CGSize
    let scale: CGFloat
    let padding: CGFloat

    var body: some View {
        let r = cropRect.standardized
        let fullW = imageSize.width * scale
        let fullH = imageSize.height * scale
        let viewR = CGRect(
            x: (r.minX + padding) * scale,
            y: (r.minY + padding) * scale,
            width: r.width * scale,
            height: r.height * scale
        )

        ZStack(alignment: .topLeading) {
            Path { path in
                path.addRect(CGRect(x: padding * scale, y: padding * scale, width: fullW, height: fullH))
                path.addRect(viewR)
            }
            .fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))

            Rectangle()
                .stroke(Color.white, lineWidth: 2)
                .frame(width: max(1, viewR.width), height: max(1, viewR.height))
                .position(x: viewR.midX, y: viewR.midY)
        }
    }
}
