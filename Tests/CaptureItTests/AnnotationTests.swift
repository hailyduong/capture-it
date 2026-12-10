import CoreGraphics
import Foundation
import Testing
@testable import CaptureIt

@Suite("Annotation & Document Tests")
struct AnnotationTests {
    private func makeTestImage(width: Int = 400, height: Int = 300) -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    @Test("Arrow hit-test and translation")
    func arrowHitTestAndTranslation() {
        let arrow = Annotation(kind: .arrow(start: CGPoint(x: 20, y: 20), end: CGPoint(x: 120, y: 20)))
        #expect(arrow.hitTest(point: CGPoint(x: 70, y: 22), tolerance: 10))
        #expect(!arrow.hitTest(point: CGPoint(x: 70, y: 80), tolerance: 10))

        let moved = arrow.translated(by: CGSize(width: 10, height: 30))
        if case .arrow(let start, let end, _) = moved.kind {
            #expect(start == CGPoint(x: 30, y: 50))
            #expect(end == CGPoint(x: 130, y: 50))
        } else {
            Issue.record("Expected arrow kind")
        }
    }

    @Test("Default shadow and cap settings on new annotations")
    func defaultShadowAndCaps() {
        let arrow = Annotation(kind: .arrow(start: .zero, end: CGPoint(x: 100, y: 0)))
        #expect(arrow.shadow.isEnabled == true)
        #expect(arrow.shadow.direction == .bottomRight)
        #expect(arrow.startCap == .none)
        #expect(arrow.endCap == .arrow)
        #expect(arrow.startCapSize == 3)
        #expect(arrow.endCapSize == 3)

        let line = Annotation(kind: .line(start: .zero, end: CGPoint(x: 100, y: 0)))
        #expect(line.shadow.isEnabled == true)
        #expect(line.endCap == .round)
    }

    @Test("Curved arrow controlPoint hit-test, handle movement, and translation")
    func curvedArrowControlPoint() {
        let start = CGPoint(x: 20, y: 100)
        let end = CGPoint(x: 220, y: 100)
        let cp = CGPoint(x: 120, y: 20)
        let curved = Annotation(kind: .arrow(start: start, end: end, controlPoint: cp))

        // Midpoint of quadratic bezier at t=0.5 is 0.25*start + 0.5*cp + 0.25*end = (120, 60)
        #expect(curved.hitTest(point: CGPoint(x: 120, y: 60), tolerance: 10))
        // Straight chord midpoint (120, 100) should NOT hit the curve
        #expect(!curved.hitTest(point: CGPoint(x: 120, y: 100), tolerance: 10))

        #expect(curved.handles.contains(where: { $0.handle == .controlPoint && $0.point == cp }))
        #expect(curved.boundingBox.minY <= 20)

        let adjusted = curved.movedHandle(.controlPoint, to: CGPoint(x: 120, y: 180))
        if case .arrow(_, _, let movedCP) = adjusted.kind {
            #expect(movedCP == CGPoint(x: 120, y: 180))
        } else {
            Issue.record("Expected curved arrow")
        }

        let translated = curved.translated(by: CGSize(width: 15, height: -10))
        if case .arrow(let s, let e, let translatedCP) = translated.kind {
            #expect(s == CGPoint(x: 35, y: 90))
            #expect(e == CGPoint(x: 235, y: 90))
            #expect(translatedCP == CGPoint(x: 135, y: 10))
        } else {
            Issue.record("Expected translated curved arrow")
        }
    }

    @MainActor
    @Test("Select All by tool selects matching annotations")
    func selectAllByTool() {
        let doc = CaptureDocument(baseImage: makeTestImage())
        let a1 = Annotation(kind: .arrow(start: .zero, end: CGPoint(x: 50, y: 50)))
        let a2 = Annotation(kind: .line(start: CGPoint(x: 10, y: 10), end: CGPoint(x: 80, y: 80)))
        let r1 = Annotation(kind: .rectangle(rect: CGRect(x: 10, y: 10, width: 40, height: 40), cornerRadius: 4, filled: false))
        doc.annotations = [a1, r1, a2]

        doc.selectAll(ofTool: .arrow)
        #expect(doc.selectedAnnotationIDs == Set([a1.id, a2.id]))
        #expect(doc.selectedAnnotations.count == 2)
    }

    @Test("Unified Arrow / Line tool and backward-compatible Codable decoding")
    func unifiedArrowLineAndCodable() throws {
        #expect(ToolType.arrow.label == "Arrow / Line")
        #expect(ToolType.arrow.shortcutHint == "A")
        #expect(ToolType.allCases.filter { $0 == .arrow }.count == 1)

        let lineAnnotation = Annotation(
            kind: .line(start: CGPoint(x: 10, y: 20), end: CGPoint(x: 120, y: 40)),
            strokeStyle: .spindle,
            startCap: .none,
            endCap: ArrowCapStyle.none
        )
        #expect(lineAnnotation.toolType == .arrow)

        let data = try JSONEncoder().encode(lineAnnotation)
        let decoded = try JSONDecoder().decode(Annotation.self, from: data)
        #expect(decoded.toolType == .arrow)
        #expect(decoded.strokeStyle == .spindle)
        #expect(decoded.startCap == .none)
        #expect(decoded.endCap == .none)
        if case .line(let s, let e, _) = decoded.kind {
            #expect(s == CGPoint(x: 10, y: 20))
            #expect(e == CGPoint(x: 120, y: 40))
        } else {
            Issue.record("Expected backward-compatible .line kind after decoding")
        }
    }

    @Test("Rectangle handle resizing respects minimum size")
    func rectangleResize() {
        let rect = Annotation(kind: .rectangle(rect: CGRect(x: 50, y: 50, width: 100, height: 80), cornerRadius: 4, filled: false))
        let resized = rect.movedHandle(.bottomRight, to: CGPoint(x: 200, y: 180))
        #expect(resized.boundingBox == CGRect(x: 50, y: 50, width: 150, height: 130))
    }

    @MainActor
    @Test("Document step numbering, undo, redo, and crop")
    func documentUndoRedoAndCrop() {
        let doc = CaptureDocument(baseImage: makeTestImage(width: 400, height: 300))
        #expect(doc.nextStepNumber == 1)

        doc.addAnnotation(Annotation(kind: .stepNumber(center: CGPoint(x: 100, y: 100), number: doc.nextStepNumber, radius: 20)))
        #expect(doc.nextStepNumber == 2)
        #expect(doc.canUndo)

        doc.addAnnotation(Annotation(kind: .stepNumber(center: CGPoint(x: 180, y: 120), number: doc.nextStepNumber, radius: 20)))
        #expect(doc.annotations.count == 2)
        #expect(doc.nextStepNumber == 3)

        doc.undo()
        #expect(doc.annotations.count == 1)
        #expect(doc.canRedo)

        doc.redo()
        #expect(doc.annotations.count == 2)

        doc.pendingCropRect = CGRect(x: 50, y: 50, width: 200, height: 150)
        doc.applyCrop()
        #expect(doc.imageSize == CGSize(width: 200, height: 150))
        if case .stepNumber(let center, _, _) = doc.annotations[0].kind {
            #expect(center == CGPoint(x: 50, y: 50))
        } else {
            Issue.record("Expected shifted step number")
        }

        // Crop is undoable
        doc.undo()
        #expect(doc.imageSize == CGSize(width: 400, height: 300))
    }
}
