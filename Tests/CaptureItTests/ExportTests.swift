import AppKit
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import CaptureIt

@Suite("Export & Renderer Tests")
struct ExportTests {
    private func makeTestImage(width: Int = 300, height: Int = 200) -> CGImage {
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
        ctx.setFillColor(CGColor(red: 0.9, green: 0.9, blue: 0.9, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    @MainActor
    @Test("Flattened export renders all annotation types without crashing and encodes PNG/JPEG")
    func flattenedRenderAndEncode() {
        let base = makeTestImage()
        let annotations: [Annotation] = [
            Annotation(kind: .arrow(start: CGPoint(x: 10, y: 10), end: CGPoint(x: 120, y: 80))),
            Annotation(kind: .rectangle(rect: CGRect(x: 30, y: 30, width: 80, height: 50), cornerRadius: 6, filled: false)),
            Annotation(kind: .ellipse(rect: CGRect(x: 140, y: 40, width: 60, height: 60), filled: true)),
            Annotation(kind: .callout(rect: CGRect(x: 20, y: 110, width: 140, height: 50), tailTip: CGPoint(x: 180, y: 170), content: "Hello", fontSize: 18)),
            Annotation(kind: .stepNumber(center: CGPoint(x: 240, y: 50), number: 1, radius: 18)),
            Annotation(kind: .highlight(points: [CGPoint(x: 10, y: 180), CGPoint(x: 200, y: 180)])),
            Annotation(kind: .blur(rect: CGRect(x: 200, y: 100, width: 80, height: 60), style: .pixelate, intensity: 16))
        ]

        let doc = CaptureDocument(baseImage: base, annotations: annotations)
        let rendered = ExportService.renderImage(for: doc)
        #expect(rendered != nil)
        #expect(rendered?.width == 300)
        #expect(rendered?.height == 200)

        if let rendered {
            let png = ExportService.encode(rendered, format: .png)
            let jpg = ExportService.encode(rendered, format: .jpeg)
            let heic = ExportService.encode(rendered, format: .heic)
            #expect(png != nil && (png?.count ?? 0) > 100)
            #expect(jpg != nil && (jpg?.count ?? 0) > 100)
            #expect(heic != nil && (heic?.count ?? 0) > 100)

            if let jpg, let src = CGImageSourceCreateWithData(jpg as CFData, nil) {
                #expect(CGImageSourceGetType(src) as String? == UTType.jpeg.identifier)
            } else {
                Issue.record("Failed to read encoded JPEG via CGImageSource")
            }

            if let png, let src = CGImageSourceCreateWithData(png as CFData, nil) {
                #expect(CGImageSourceGetType(src) as String? == UTType.png.identifier)
            } else {
                Issue.record("Failed to read encoded PNG via CGImageSource")
            }

            if let heic, let src = CGImageSourceCreateWithData(heic as CFData, nil) {
                #expect(CGImageSourceGetType(src) as String? == UTType.heic.identifier)
            } else {
                Issue.record("Failed to read encoded HEIC via CGImageSource")
            }
        }
    }

    @Test("ExportFormat metadata and extension parsing")
    func exportFormatMetadata() {
        #expect(ExportFormat.allCases.first == .jpeg)
        #expect(ExportFormat.jpeg.fileExtension == "jpg")
        #expect(ExportFormat.png.fileExtension == "png")
        #expect(ExportFormat.heic.fileExtension == "heic")
        #expect(ExportFormat.from(fileExtension: "JPG") == .jpeg)
        #expect(ExportFormat.from(fileExtension: "jpeg") == .jpeg)
        #expect(ExportFormat.from(fileExtension: "png") == .png)
        #expect(ExportFormat.from(fileExtension: "heic") == .heic)
        #expect(ExportFormat.from(fileExtension: "heif") == .heic)
        #expect(ExportFormat.from(fileExtension: "txt") == nil)
    }

    @MainActor
    @Test("CaptureStore activeDocument switches to selected capture and renders its content")
    func storeSelectionSwitchesActiveDocument() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CaptureItTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = CaptureStore(storageDirectory: tempDir)
        let first = store.addCapture(image: makeTestImage(width: 120, height: 80), title: "First")
        let second = store.addCapture(image: makeTestImage(width: 240, height: 160), title: "Second")

        #expect(store.activeDocument?.id == second.id)

        store.activeDocumentID = first.id
        #expect(store.activeDocument?.id == first.id)

        let active = try #require(store.activeDocument)
        let rendered = try #require(ExportService.renderImage(for: active))
        #expect(rendered.width == 120)
        #expect(rendered.height == 80)

        store.activeDocumentID = second.id
        let activeSecond = try #require(store.activeDocument)
        let renderedSecond = try #require(ExportService.renderImage(for: activeSecond))
        #expect(renderedSecond.width == 240)
        #expect(renderedSecond.height == 160)
    }

    @MainActor
    @Test("Image effects (drop shadow, torn edge, border) and stylized strokes render with padding")
    func effectsAndStylizedStrokes() {
        let base = makeTestImage(width: 200, height: 150)
        let effects = ImageEffects(
            hasDropShadow: true,
            shadowRadius: 20,
            shadowOpacity: 0.4,
            cornerRadius: 0,
            hasBorder: true,
            borderWidth: 4,
            borderColor: .black,
            tornEdge: .bottomAndRight
        )
        let annotations: [Annotation] = [
            Annotation(kind: .freehand(points: [CGPoint(x: 10, y: 10), CGPoint(x: 60, y: 40), CGPoint(x: 120, y: 30)]), strokeStyle: .sketch),
            Annotation(kind: .rectangle(rect: CGRect(x: 30, y: 50, width: 90, height: 60), cornerRadius: 6, filled: false), strokeStyle: .dashed)
        ]

        let doc = CaptureDocument(baseImage: base, annotations: annotations, effects: effects)
        let rendered = ExportService.renderImage(for: doc)
        #expect(rendered != nil)
        #expect((rendered?.width ?? 0) > 200)
        #expect((rendered?.height ?? 0) > 150)
    }

    @MainActor
    @Test("Curved arrows with custom start/end caps, opacity, and shadow render cleanly")
    func curvedArrowsCapsOpacityAndShadow() {
        let base = makeTestImage(width: 320, height: 220)
        let annotations: [Annotation] = [
            Annotation(
                kind: .arrow(start: CGPoint(x: 20, y: 40), end: CGPoint(x: 260, y: 60), controlPoint: CGPoint(x: 140, y: 10)),
                color: .snagitBlue,
                strokeWidth: 5,
                strokeStyle: .dashed,
                opacity: 0.75,
                startCap: .circle,
                endCap: .diamond,
                startCapSize: 5,
                endCapSize: 7,
                shadow: ShadowSettings(isEnabled: true, direction: .topLeft)
            ),
            Annotation(
                kind: .line(start: CGPoint(x: 30, y: 160), end: CGPoint(x: 280, y: 180), controlPoint: CGPoint(x: 150, y: 110)),
                color: .snagitGreen,
                strokeWidth: 4,
                strokeStyle: .sketch,
                opacity: 0.9,
                startCap: .arrow,
                endCap: .round,
                startCapSize: 4,
                endCapSize: 3,
                shadow: ShadowSettings(isEnabled: false, direction: .none)
            )
        ]

        let doc = CaptureDocument(baseImage: base, annotations: annotations)
        let rendered = ExportService.renderImage(for: doc)
        #expect(rendered != nil)
        #expect(rendered?.width == 320)
        #expect(rendered?.height == 220)
    }

    @MainActor
    @Test("copyToClipboard writes standard JPEG (public.jpeg) without PNG or TIFF")
    func copyToClipboardWritesJPEGOnly() throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        let base = makeTestImage(width: 240, height: 160)
        let doc = CaptureDocument(
            baseImage: base,
            annotations: [Annotation(kind: .rectangle(rect: CGRect(x: 20, y: 20, width: 100, height: 60), cornerRadius: 4, filled: false))]
        )

        let copied = ExportService.copyToClipboard(document: doc, pasteboard: pasteboard)
        #expect(copied)

        let jpegType = NSPasteboard.PasteboardType(UTType.jpeg.identifier)
        let jpegData = try #require(pasteboard.data(forType: jpegType))
        #expect(jpegData.count > 100)
        #expect(pasteboard.pasteboardItems?.first?.types == [jpegType])
        #expect(pasteboard.types?.contains(.png) == false)

        let source = try #require(CGImageSourceCreateWithData(jpegData as CFData, nil))
        #expect(CGImageSourceGetType(source) as String? == UTType.jpeg.identifier)
    }

    @MainActor
    @Test("Pasting raw image data and file URLs from pasteboard creates active CaptureDocument in CaptureStore")
    func pasteImageIntoCaptureStore() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("CaptureItPasteTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = CaptureStore(storageDirectory: tempDir.appendingPathComponent("Store", isDirectory: true))
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        // 1. Raw JPEG image data on pasteboard
        let rawImage = makeTestImage(width: 180, height: 120)
        #expect(ExportService.copyToClipboard(cgImage: rawImage, pasteboard: pasteboard))

        let rawImported = ImageImportService.extractImages(from: pasteboard)
        #expect(rawImported.count == 1)
        let firstItem = try #require(rawImported.first)
        let firstDoc = store.addCapture(image: firstItem.image, title: firstItem.title)
        #expect(store.activeDocument?.id == firstDoc.id)
        #expect(firstDoc.baseImage.width == 180)
        #expect(firstDoc.baseImage.height == 120)

        // 2. Image file URL on pasteboard (simulating Finder ⌘C)
        let fileURL = tempDir.appendingPathComponent("SampleScreenshot.png")
        let pngData = try #require(ExportService.encode(makeTestImage(width: 260, height: 140), format: .png))
        try pngData.write(to: fileURL)

        pasteboard.clearContents()
        pasteboard.writeObjects([fileURL as NSURL])

        let fileImported = ImageImportService.extractImages(from: pasteboard)
        #expect(fileImported.count == 1)
        let secondItem = try #require(fileImported.first)
        #expect(secondItem.title == "SampleScreenshot")
        let secondDoc = store.addCapture(image: secondItem.image, title: secondItem.title)
        #expect(store.activeDocument?.id == secondDoc.id)
        #expect(secondDoc.baseImage.width == 260)
        #expect(secondDoc.baseImage.height == 140)
    }

    @MainActor
    @Test("All StrokeStyleKind profiles evaluate and render cleanly across shapes, curves, and freehand")
    func allStrokeStyleProfilesRenderCleanly() throws {
        // Verify shared widthProfile evaluator invariants
        #expect(AnnotationRenderer.widthProfile(for: .solid, t: 0.5).top == 1.0)
        #expect(AnnotationRenderer.widthProfile(for: .spindle, t: 0.5).top > 0.9)
        #expect(AnnotationRenderer.widthProfile(for: .spindle, t: 0.0).top < 0.01)
        #expect(AnnotationRenderer.widthProfile(for: .wedge, t: 0.0).top > 0.9)
        #expect(AnnotationRenderer.widthProfile(for: .wedge, t: 1.0).top < 0.01)
        #expect(AnnotationRenderer.widthProfile(for: .comet, t: 1.0).top > AnnotationRenderer.widthProfile(for: .comet, t: 0.0).top)
        #expect(AnnotationRenderer.widthProfile(for: .arch, t: 0.5).bottom == 0.0)
        #expect(AnnotationRenderer.widthProfile(for: .arch, t: 0.5).top > 1.0)

        let base = makeTestImage(width: 400, height: 320)
        var annotations: [Annotation] = []
        for (index, style) in StrokeStyleKind.allCases.enumerated() {
            let y = CGFloat(20 + index * 28)
            // Straight line / arrow with caps
            annotations.append(Annotation(
                kind: .arrow(start: CGPoint(x: 20, y: y), end: CGPoint(x: 160, y: y)),
                strokeWidth: 6,
                strokeStyle: style,
                startCap: .none,
                endCap: .arrow
            ))
            // Curved bezier arrow
            annotations.append(Annotation(
                kind: .arrow(start: CGPoint(x: 180, y: y), end: CGPoint(x: 320, y: y), controlPoint: CGPoint(x: 250, y: y - 14)),
                strokeWidth: 5,
                strokeStyle: style,
                startCap: .arrow,
                endCap: .arrow
            ))
        }

        // Freehand, rectangle, and ellipse with variable-width profiles
        annotations.append(Annotation(
            kind: .freehand(points: [CGPoint(x: 20, y: 280), CGPoint(x: 90, y: 260), CGPoint(x: 150, y: 295)]),
            strokeWidth: 8,
            strokeStyle: .wave
        ))
        annotations.append(Annotation(
            kind: .rectangle(rect: CGRect(x: 180, y: 240, width: 90, height: 55), cornerRadius: 4, filled: false),
            strokeWidth: 6,
            strokeStyle: .chamfer
        ))
        annotations.append(Annotation(
            kind: .ellipse(rect: CGRect(x: 290, y: 240, width: 80, height: 55), filled: false),
            strokeWidth: 6,
            strokeStyle: .arch
        ))

        let doc = CaptureDocument(baseImage: base, annotations: annotations)
        let rendered = try #require(ExportService.renderImage(for: doc))
        #expect(rendered.width == 400)
        #expect(rendered.height == 320)

        let png = try #require(ExportService.encode(rendered, format: .png))
        #expect(png.count > 100)
    }
}
