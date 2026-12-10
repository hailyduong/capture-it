import CoreGraphics
import Foundation
import Observation

@MainActor
@Observable
public final class CaptureDocument: Identifiable {
    public struct Snapshot: Sendable {
        public let baseImage: CGImage
        public let annotations: [Annotation]
        public let effects: ImageEffects
    }

    public let id: UUID
    public let createdAt: Date
    public var title: String
    public var baseImage: CGImage
    public var annotations: [Annotation]
    public var effects: ImageEffects

    public var selectedAnnotationID: UUID? {
        didSet {
            if let id = selectedAnnotationID {
                if !selectedAnnotationIDs.contains(id) {
                    selectedAnnotationIDs = [id]
                }
            } else {
                selectedAnnotationIDs.removeAll()
            }
        }
    }
    public var selectedAnnotationIDs: Set<UUID> = []
    public var activeTool: ToolType = .arrow
    public var currentColor: CodableColor = .snagitRed
    public var currentStrokeWidth: CGFloat = 6
    public var currentStrokeStyle: StrokeStyleKind = .solid
    public var currentOpacity: CGFloat = 1.0
    public var currentStartCap: ArrowCapStyle = .none
    public var currentEndCap: ArrowCapStyle = .arrow
    public var currentStartCapSize: CGFloat = 3
    public var currentEndCapSize: CGFloat = 3
    public var currentBezierCurve: Bool = false
    public var currentShadow: ShadowSettings = ShadowSettings()
    public var currentFontSize: CGFloat = 28
    public var currentBlurStyle: BlurStyle = .pixelate
    public var currentBlurIntensity: CGFloat = 22
    public var shapeFilled: Bool = false

    public var zoomScale: CGFloat? = nil // nil means Fit to window
    public var pendingCropRect: CGRect? = nil
    public var editingTextAnnotationID: UUID? = nil

    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        title: String = "Capture",
        baseImage: CGImage,
        annotations: [Annotation] = [],
        effects: ImageEffects = ImageEffects()
    ) {
        self.id = id
        self.createdAt = createdAt
        self.title = title
        self.baseImage = baseImage
        self.annotations = annotations
        self.effects = effects
    }

    public var imageSize: CGSize {
        CGSize(width: baseImage.width, height: baseImage.height)
    }

    public var canvasSize: CGSize {
        let pad = effects.canvasPadding
        return CGSize(width: imageSize.width + pad * 2, height: imageSize.height + pad * 2)
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public var nextStepNumber: Int {
        let maxExisting = annotations.compactMap { annotation -> Int? in
            if case .stepNumber(_, let number, _) = annotation.kind {
                return number
            }
            return nil
        }.max() ?? 0
        return maxExisting + 1
    }

    public var selectedAnnotation: Annotation? {
        get {
            guard let id = selectedAnnotationID else { return nil }
            return annotations.first { $0.id == id }
        }
        set {
            guard let newValue, let index = annotations.firstIndex(where: { $0.id == newValue.id }) else { return }
            annotations[index] = newValue
        }
    }

    public var selectedAnnotations: [Annotation] {
        annotations.filter { selectedAnnotationIDs.contains($0.id) }
    }

    public func selectAll(ofTool tool: ToolType) {
        let matchingIDs = annotations.filter { $0.toolType == tool }.map(\.id)
        selectedAnnotationIDs = Set(matchingIDs)
        selectedAnnotationID = matchingIDs.first
    }

    public func recordUndoSnapshot() {
        undoStack.append(Snapshot(baseImage: baseImage, annotations: annotations, effects: effects))
        if undoStack.count > 60 {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    public func addAnnotation(_ annotation: Annotation, select: Bool = true) {
        recordUndoSnapshot()
        annotations.append(annotation)
        if select {
            selectedAnnotationID = annotation.id
        }
    }

    public func updateAnnotation(_ annotation: Annotation) {
        guard let index = annotations.firstIndex(where: { $0.id == annotation.id }) else { return }
        annotations[index] = annotation
    }

    public func deleteSelectedAnnotation() {
        let idsToDelete = selectedAnnotationIDs.isEmpty
            ? (selectedAnnotationID.map { Set([$0]) } ?? [])
            : selectedAnnotationIDs
        guard !idsToDelete.isEmpty else { return }
        recordUndoSnapshot()
        annotations.removeAll { idsToDelete.contains($0.id) }
        selectedAnnotationID = nil
        selectedAnnotationIDs.removeAll()
        if let editingID = editingTextAnnotationID, idsToDelete.contains(editingID) {
            editingTextAnnotationID = nil
        }
    }

    public func duplicateSelectedAnnotation() {
        guard let selected = selectedAnnotation else { return }
        let duplicated = Annotation(
            kind: selected.translated(by: CGSize(width: 24, height: 24)).kind,
            color: selected.color,
            strokeWidth: selected.strokeWidth,
            strokeStyle: selected.strokeStyle,
            opacity: selected.opacity,
            startCap: selected.startCap,
            endCap: selected.endCap,
            startCapSize: selected.startCapSize,
            endCapSize: selected.endCapSize,
            shadow: selected.shadow
        )
        addAnnotation(duplicated, select: true)
    }

    public func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(Snapshot(baseImage: baseImage, annotations: annotations, effects: effects))
        baseImage = previous.baseImage
        annotations = previous.annotations
        effects = previous.effects
        selectedAnnotationID = nil
        editingTextAnnotationID = nil
        pendingCropRect = nil
    }

    public func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(Snapshot(baseImage: baseImage, annotations: annotations, effects: effects))
        baseImage = next.baseImage
        annotations = next.annotations
        effects = next.effects
        selectedAnnotationID = nil
        editingTextAnnotationID = nil
        pendingCropRect = nil
    }

    public func applyCrop() {
        guard let rawCrop = pendingCropRect else { return }
        let imageBounds = CGRect(origin: .zero, size: imageSize)
        let cropRect = rawCrop.standardized.intersection(imageBounds).integral
        guard cropRect.width >= 10, cropRect.height >= 10,
              let croppedCG = baseImage.cropping(to: cropRect) else {
            pendingCropRect = nil
            return
        }

        recordUndoSnapshot()
        let shift = CGSize(width: -cropRect.origin.x, height: -cropRect.origin.y)
        baseImage = croppedCG
        annotations = annotations.map { $0.translated(by: shift) }
        pendingCropRect = nil
        activeTool = .select
        selectedAnnotationID = nil
    }

    public func cancelCrop() {
        pendingCropRect = nil
        if activeTool == .crop {
            activeTool = .select
        }
    }
}
