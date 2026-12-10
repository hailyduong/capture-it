import AppKit
import CoreGraphics
import CoreImage

public enum AnnotationRenderer {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Renders the base image (with effects) and all annotations into a full-resolution CGImage.
    public static func renderFlattened(
        baseImage: CGImage,
        annotations: [Annotation],
        effects: ImageEffects = ImageEffects()
    ) -> CGImage? {
        let pad = effects.canvasPadding
        let width = baseImage.width + Int(ceil(pad * 2))
        let height = baseImage.height + Int(ceil(pad * 2))
        guard width > 0, height > 0 else { return nil }

        let colorSpace = baseImage.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        // Top-left coordinate system
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)

        drawBaseImageWithEffects(baseImage: baseImage, effects: effects, in: ctx)

        // Translate to image origin inside padded canvas for annotations
        ctx.saveGState()
        ctx.translateBy(x: pad, y: pad)
        for annotation in annotations {
            draw(annotation: annotation, in: ctx, baseImage: baseImage)
        }
        ctx.restoreGState()

        return ctx.makeImage()
    }

    /// Draws the base image with drop shadow, torn/jagged edge, rounded corners, and border into a top-left CGContext.
    public static func drawBaseImageWithEffects(baseImage: CGImage, effects: ImageEffects, in ctx: CGContext) {
        let pad = effects.canvasPadding
        let imageRect = CGRect(
            x: pad,
            y: pad,
            width: CGFloat(baseImage.width),
            height: CGFloat(baseImage.height)
        )

        let clipPath = buildEffectClipPath(for: imageRect, effects: effects)

        // 1. Drop shadow behind the clipped shape
        if effects.hasDropShadow {
            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: 0, height: effects.shadowRadius * 0.35),
                blur: effects.shadowRadius,
                color: CGColor(gray: 0, alpha: effects.shadowOpacity)
            )
            ctx.setFillColor(CGColor(gray: 1, alpha: 1))
            ctx.addPath(clipPath)
            ctx.fillPath()
            ctx.restoreGState()
        }

        // 2. Clipped base image
        ctx.saveGState()
        ctx.addPath(clipPath)
        ctx.clip()
        // Flip locally so CGContext.draw renders upright
        ctx.translateBy(x: 0, y: imageRect.minY + imageRect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(baseImage, in: imageRect)
        ctx.restoreGState()

        // 3. Optional border stroke along the clipped edge
        if effects.hasBorder {
            ctx.saveGState()
            ctx.setStrokeColor(effects.borderColor.cgColor)
            ctx.setLineWidth(effects.borderWidth)
            ctx.setLineJoin(.round)
            ctx.addPath(clipPath)
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    /// Builds a CGPath for rounded corners and/or Snagit-style torn/jagged edges.
    public static func buildEffectClipPath(for rect: CGRect, effects: ImageEffects) -> CGPath {
        if effects.tornEdge == .none {
            let r = min(effects.cornerRadius, min(rect.width, rect.height) / 2)
            return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
        }

        let path = CGMutablePath()
        let toothW: CGFloat = 18
        let toothDepth: CGFloat = 11

        let tearTop = effects.tornEdge == .all
        let tearLeft = effects.tornEdge == .all
        let tearRight = effects.tornEdge == .bottomAndRight || effects.tornEdge == .all
        let tearBottom = effects.tornEdge == .bottom || effects.tornEdge == .bottomAndRight || effects.tornEdge == .all

        path.move(to: CGPoint(x: rect.minX, y: rect.minY))

        // Top edge (left -> right)
        if tearTop {
            appendJaggedEdge(to: path, from: CGPoint(x: rect.minX, y: rect.minY), to: CGPoint(x: rect.maxX, y: rect.minY), inwardNormal: CGPoint(x: 0, y: 1), step: toothW, depth: toothDepth, seed: 11)
        } else {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        }

        // Right edge (top -> bottom)
        if tearRight {
            appendJaggedEdge(to: path, from: CGPoint(x: rect.maxX, y: rect.minY), to: CGPoint(x: rect.maxX, y: rect.maxY), inwardNormal: CGPoint(x: -1, y: 0), step: toothW, depth: toothDepth, seed: 29)
        } else {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        }

        // Bottom edge (right -> left)
        if tearBottom {
            appendJaggedEdge(to: path, from: CGPoint(x: rect.maxX, y: rect.maxY), to: CGPoint(x: rect.minX, y: rect.maxY), inwardNormal: CGPoint(x: 0, y: -1), step: toothW, depth: toothDepth, seed: 47)
        } else {
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        }

        // Left edge (bottom -> top)
        if tearLeft {
            appendJaggedEdge(to: path, from: CGPoint(x: rect.minX, y: rect.maxY), to: CGPoint(x: rect.minX, y: rect.minY), inwardNormal: CGPoint(x: 1, y: 0), step: toothW, depth: toothDepth, seed: 73)
        } else {
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        }

        path.closeSubpath()
        return path
    }

    private static func appendJaggedEdge(
        to path: CGMutablePath,
        from start: CGPoint,
        to end: CGPoint,
        inwardNormal: CGPoint,
        step: CGFloat,
        depth: CGFloat,
        seed: UInt64
    ) {
        let totalLen = start.distance(to: end)
        let count = max(2, Int(totalLen / step))
        var rng = SeededRNG(seed: seed)

        for i in 1...count {
            let t = CGFloat(i) / CGFloat(count)
            let base = CGPoint(
                x: start.x + (end.x - start.x) * t,
                y: start.y + (end.y - start.y) * t
            )
            if i == count {
                path.addLine(to: end)
            } else {
                let jitter = (i % 2 == 1 ? 1.0 : 0.15) * depth * rng.nextFraction(min: 0.45, max: 1.0)
                let pt = CGPoint(
                    x: base.x + inwardNormal.x * jitter,
                    y: base.y + inwardNormal.y * jitter
                )
                path.addLine(to: pt)
            }
        }
    }

    /// Draws a single annotation into a top-left-origin CGContext (matching image pixel coordinates).
    public static func draw(annotation: Annotation, in ctx: CGContext, baseImage: CGImage) {
        ctx.saveGState()
        ctx.setAlpha(annotation.opacity)

        let supportsShadow: Bool
        switch annotation.kind {
        case .arrow, .line, .freehand, .rectangle, .ellipse, .text, .callout, .stepNumber:
            supportsShadow = true
        case .blur, .highlight:
            supportsShadow = false
        }

        let applyShadow = supportsShadow && annotation.shadow.isEnabled && annotation.shadow.direction != .none
        if applyShadow {
            let offset = annotation.shadow.direction.offset(distance: 4)
            ctx.setShadow(offset: offset, blur: 7, color: CGColor(gray: 0, alpha: 0.42))
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        }

        switch annotation.kind {
        case .blur(let rect, let style, let intensity):
            drawBlur(rect: rect.standardized, style: style, intensity: intensity, in: ctx, baseImage: baseImage)

        case .highlight(let points):
            drawHighlight(points: points, color: annotation.color, strokeWidth: annotation.strokeWidth, in: ctx)

        case .freehand(let points):
            drawFreehand(points: points, color: annotation.color.cgColor, strokeWidth: annotation.strokeWidth, style: annotation.strokeStyle, seed: UInt64(bitPattern: Int64(annotation.id.hashValue)), in: ctx)

        case .arrow(let start, let end, let controlPoint),
             .line(let start, let end, let controlPoint):
            drawArrowOrLine(
                from: start,
                to: end,
                controlPoint: controlPoint,
                color: annotation.color.cgColor,
                strokeWidth: annotation.strokeWidth,
                style: annotation.strokeStyle,
                startCap: annotation.startCap,
                endCap: annotation.endCap,
                startCapSize: annotation.startCapSize,
                endCapSize: annotation.endCapSize,
                seed: UInt64(bitPattern: Int64(annotation.id.hashValue)),
                in: ctx
            )

        case .rectangle(let rect, let cornerRadius, let filled):
            let r = rect.standardized
            if filled {
                let path = CGPath(roundedRect: r, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
                ctx.setFillColor(annotation.color.cgColor)
                ctx.addPath(path)
                ctx.fillPath()
            } else if annotation.strokeStyle.isVariableWidthProfile {
                let pts = sampleRectPoints(r)
                drawVariableWidthProfileStroke(
                    points: pts,
                    baseWidth: annotation.strokeWidth,
                    style: annotation.strokeStyle,
                    color: annotation.color.cgColor,
                    seed: UInt64(bitPattern: Int64(annotation.id.hashValue)),
                    closed: true,
                    in: ctx
                )
            } else {
                let path = buildStyledRectPath(r, cornerRadius: cornerRadius, style: annotation.strokeStyle, seed: UInt64(bitPattern: Int64(annotation.id.hashValue)))
                applyStrokeStyle(annotation.strokeStyle, strokeWidth: annotation.strokeWidth, in: ctx)
                ctx.setStrokeColor(annotation.color.cgColor)
                ctx.setLineWidth(annotation.strokeWidth)
                ctx.setLineJoin(.round)
                ctx.addPath(path)
                ctx.strokePath()
            }

        case .ellipse(let rect, let filled):
            let r = rect.standardized
            if filled {
                let path = CGPath(ellipseIn: r, transform: nil)
                ctx.setFillColor(annotation.color.cgColor)
                ctx.addPath(path)
                ctx.fillPath()
            } else if annotation.strokeStyle.isVariableWidthProfile {
                let pts = sampleEllipsePoints(r)
                drawVariableWidthProfileStroke(
                    points: pts,
                    baseWidth: annotation.strokeWidth,
                    style: annotation.strokeStyle,
                    color: annotation.color.cgColor,
                    seed: UInt64(bitPattern: Int64(annotation.id.hashValue)),
                    closed: true,
                    in: ctx
                )
            } else {
                let path = buildStyledEllipsePath(r, style: annotation.strokeStyle, seed: UInt64(bitPattern: Int64(annotation.id.hashValue)))
                applyStrokeStyle(annotation.strokeStyle, strokeWidth: annotation.strokeWidth, in: ctx)
                ctx.setStrokeColor(annotation.color.cgColor)
                ctx.setLineWidth(annotation.strokeWidth)
                ctx.addPath(path)
                ctx.strokePath()
            }

        case .text(let rect, let content, let fontSize, let bold, let hasBackground):
            drawText(
                rect: rect.standardized,
                content: content,
                fontSize: fontSize,
                bold: bold,
                hasBackground: hasBackground,
                color: annotation.color,
                in: ctx
            )

        case .callout(let rect, let tailTip, let content, let fontSize):
            drawCallout(
                rect: rect.standardized,
                tailTip: tailTip,
                content: content,
                fontSize: fontSize,
                color: annotation.color,
                strokeWidth: annotation.strokeWidth,
                in: ctx
            )

        case .stepNumber(let center, let number, let radius):
            drawStepNumber(center: center, number: number, radius: radius, color: annotation.color, in: ctx)
        }

        if applyShadow {
            ctx.endTransparencyLayer()
        }
        ctx.restoreGState()
    }

    private static func applyStrokeStyle(_ style: StrokeStyleKind, strokeWidth: CGFloat, in ctx: CGContext) {
        switch style {
        case .solid, .sketch, .spindle, .wave, .chamfer, .wedge, .comet, .arch:
            ctx.setLineDash(phase: 0, lengths: [])
        case .dashed:
            ctx.setLineDash(phase: 0, lengths: [max(10, strokeWidth * 2.5), max(6, strokeWidth * 1.6)])
        case .dotted:
            ctx.setLineDash(phase: 0, lengths: [1, max(8, strokeWidth * 2.1)])
        }
    }

    private static func drawFreehand(
        points: [CGPoint],
        color: CGColor,
        strokeWidth: CGFloat,
        style: StrokeStyleKind,
        seed: UInt64,
        in ctx: CGContext
    ) {
        guard points.count >= 2 else { return }
        if style.isVariableWidthProfile {
            drawVariableWidthProfileStroke(
                points: points,
                baseWidth: strokeWidth,
                style: style,
                color: color,
                seed: seed,
                closed: false,
                in: ctx
            )
            return
        }

        let path = CGMutablePath()
        path.move(to: points[0])

        if points.count == 2 {
            path.addLine(to: points[1])
        } else {
            for i in 1..<(points.count - 1) {
                let mid = CGPoint(
                    x: (points[i].x + points[i + 1].x) / 2,
                    y: (points[i].y + points[i + 1].y) / 2
                )
                path.addQuadCurve(to: mid, control: points[i])
            }
            path.addLine(to: points[points.count - 1])
        }

        applyStrokeStyle(style, strokeWidth: strokeWidth, in: ctx)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(strokeWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.addPath(path)
        ctx.strokePath()
    }

    private static func buildStyledLinePath(from start: CGPoint, to end: CGPoint, style: StrokeStyleKind, seed: UInt64) -> CGPath {
        let path = CGMutablePath()
        if style != .sketch {
            path.move(to: start)
            path.addLine(to: end)
            return path
        }
        appendSketchSegment(to: path, from: start, to: end, seed: seed)
        return path
    }

    private static func buildStyledRectPath(_ rect: CGRect, cornerRadius: CGFloat, style: StrokeStyleKind, seed: UInt64) -> CGPath {
        if style != .sketch {
            return CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
        }
        let path = CGMutablePath()
        let tl = CGPoint(x: rect.minX, y: rect.minY)
        let tr = CGPoint(x: rect.maxX, y: rect.minY)
        let br = CGPoint(x: rect.maxX, y: rect.maxY)
        let bl = CGPoint(x: rect.minX, y: rect.maxY)
        path.move(to: tl)
        appendSketchSegment(to: path, from: tl, to: tr, seed: seed &+ 1, moveToStart: false)
        appendSketchSegment(to: path, from: tr, to: br, seed: seed &+ 2, moveToStart: false)
        appendSketchSegment(to: path, from: br, to: bl, seed: seed &+ 3, moveToStart: false)
        appendSketchSegment(to: path, from: bl, to: tl, seed: seed &+ 4, moveToStart: false)
        path.closeSubpath()
        return path
    }

    private static func buildStyledEllipsePath(_ rect: CGRect, style: StrokeStyleKind, seed: UInt64) -> CGPath {
        if style != .sketch {
            return CGPath(ellipseIn: rect, transform: nil)
        }
        let path = CGMutablePath()
        let steps = 28
        var rng = SeededRNG(seed: seed)
        let rx = rect.width / 2
        let ry = rect.height / 2
        let cx = rect.midX
        let cy = rect.midY
        for i in 0...steps {
            let angle = (CGFloat(i) / CGFloat(steps)) * .pi * 2
            let wobble = i == steps ? 0 : rng.nextSigned(amplitude: min(4.0, max(1.5, min(rx, ry) * 0.04)))
            let pt = CGPoint(
                x: cx + (rx + wobble) * cos(angle),
                y: cy + (ry + wobble) * sin(angle)
            )
            if i == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        path.closeSubpath()
        return path
    }

    private static func appendSketchSegment(
        to path: CGMutablePath,
        from start: CGPoint,
        to end: CGPoint,
        seed: UInt64,
        moveToStart: Bool = true
    ) {
        if moveToStart { path.move(to: start) }
        let len = start.distance(to: end)
        let segments = max(3, min(18, Int(len / 24)))
        let dx = end.x - start.x
        let dy = end.y - start.y
        let nx = len > 0 ? -dy / len : 0
        let ny = len > 0 ? dx / len : 0
        var rng = SeededRNG(seed: seed)

        for i in 1...segments {
            let t = CGFloat(i) / CGFloat(segments)
            let jitter = (i == segments) ? 0 : rng.nextSigned(amplitude: 3.2)
            let pt = CGPoint(
                x: start.x + dx * t + nx * jitter,
                y: start.y + dy * t + ny * jitter
            )
            path.addLine(to: pt)
        }
    }

    // MARK: - Variable-Width Profile Evaluator & Ribbon

    /// Evaluates normalized top and bottom half-width multipliers at `t` in `0...1`.
    /// Shared by both `AnnotationRenderer` and the UI stroke style preview so they match 1:1.
    public static func widthProfile(for style: StrokeStyleKind, t rawT: CGFloat) -> (top: CGFloat, bottom: CGFloat) {
        let t = max(0, min(1, rawT))
        switch style {
        case .solid, .dashed, .dotted:
            return (1.0, 1.0)
        case .sketch:
            let wave = 0.65
                + 0.24 * sin(t * .pi * 5.0)
                + 0.14 * cos(t * .pi * 11.0)
            let taper = min(1.0, sin(t * .pi) * 2.4 + 0.42)
            let w = max(0.2, wave * taper)
            return (w, w)
        case .spindle:
            let w = pow(sin(t * .pi), 0.85)
            return (w, w)
        case .wave:
            let bulge1 = exp(-pow((t - 0.25) / 0.18, 2))
            let bulge2 = 0.72 * exp(-pow((t - 0.76) / 0.17, 2))
            let base = 0.22 * sin(t * .pi)
            let endTaper = min(1.0, sin(t * .pi) * 3.5)
            let top = min(1.0, (bulge1 + bulge2 + base) * endTaper)
            let bottom = min(1.0, (0.72 * bulge1 + 1.0 * bulge2 + base) * endTaper)
            return (top, bottom)
        case .chamfer:
            let edge = min(t / 0.14, (1.0 - t) / 0.14, 1.0)
            let w = max(0.0, edge)
            return (w, w)
        case .wedge:
            let w = max(0.0, 1.0 - t)
            return (w, w)
        case .comet:
            let w = 0.08 + 0.92 * pow(t, 1.45)
            return (w, w)
        case .arch:
            let top = 1.6 * sin(t * .pi)
            return (top, 0.0)
        }
    }

    private static func sampleArrowOrLinePoints(from start: CGPoint, to end: CGPoint, controlPoint: CGPoint?) -> [CGPoint] {
        let approxLen = controlPoint.map { start.distance(to: $0) + $0.distance(to: end) } ?? start.distance(to: end)
        let steps = max(24, min(120, Int(approxLen / 4)))
        var pts: [CGPoint] = []
        pts.reserveCapacity(steps + 1)
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            if let cp = controlPoint {
                pts.append(Annotation.quadraticBezierPoint(t: t, start: start, control: cp, end: end))
            } else {
                pts.append(CGPoint(
                    x: start.x + (end.x - start.x) * t,
                    y: start.y + (end.y - start.y) * t
                ))
            }
        }
        return pts
    }

    private static func sampleRectPoints(_ rect: CGRect) -> [CGPoint] {
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.minY)
        ]
        var pts: [CGPoint] = []
        for i in 0..<4 {
            let a = corners[i], b = corners[i + 1]
            let steps = max(4, min(30, Int(a.distance(to: b) / 8)))
            for s in 0..<steps {
                let t = CGFloat(s) / CGFloat(steps)
                pts.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        if let first = pts.first { pts.append(first) }
        return pts
    }

    private static func sampleEllipsePoints(_ rect: CGRect) -> [CGPoint] {
        let steps = 72
        let rx = rect.width / 2
        let ry = rect.height / 2
        let cx = rect.midX
        let cy = rect.midY
        return (0...steps).map { i in
            let angle = (CGFloat(i) / CGFloat(steps)) * .pi * 2
            return CGPoint(x: cx + rx * cos(angle), y: cy + ry * sin(angle))
        }
    }

    private static func drawVariableWidthProfileStroke(
        points rawPoints: [CGPoint],
        baseWidth: CGFloat,
        style: StrokeStyleKind,
        color: CGColor,
        seed: UInt64,
        closed: Bool,
        in ctx: CGContext
    ) {
        guard rawPoints.count >= 2 else { return }

        // Resample dense enough for smooth variable-width ribbon
        var points: [CGPoint] = [rawPoints[0]]
        for i in 1..<rawPoints.count {
            let prev = points.last!
            let curr = rawPoints[i]
            let dist = prev.distance(to: curr)
            if dist > 6 {
                let sub = max(1, Int(dist / 4))
                for s in 1...sub {
                    let t = CGFloat(s) / CGFloat(sub)
                    points.append(CGPoint(x: prev.x + (curr.x - prev.x) * t, y: prev.y + (curr.y - prev.y) * t))
                }
            } else if dist >= 1.0 || i == rawPoints.count - 1 {
                points.append(curr)
            }
        }
        guard points.count >= 2 else { return }

        // Cumulative arc-length for accurate t in 0...1
        var cumDist: [CGFloat] = [0]
        cumDist.reserveCapacity(points.count)
        for i in 1..<points.count {
            cumDist.append(cumDist[i - 1] + points[i - 1].distance(to: points[i]))
        }
        let totalDist = max(0.001, cumDist.last ?? 1)

        var rng = SeededRNG(seed: seed)
        let n = points.count
        let halfBase = max(0.5, baseWidth * 0.5)
        var leftPts: [CGPoint] = []
        var rightPts: [CGPoint] = []
        leftPts.reserveCapacity(n)
        rightPts.reserveCapacity(n)

        for i in 0..<n {
            let prev: CGPoint
            let next: CGPoint
            if closed {
                let uniqueCount = (points.first == points.last && n > 2) ? n - 1 : n
                let idx = i % uniqueCount
                prev = points[(idx - 1 + uniqueCount) % uniqueCount]
                next = points[(idx + 1) % uniqueCount]
            } else {
                prev = points[max(0, i - 1)]
                next = points[min(n - 1, i + 1)]
            }

            let dx = next.x - prev.x
            let dy = next.y - prev.y
            let len = hypot(dx, dy)
            let nx = len > 0.001 ? -dy / len : 0
            let ny = len > 0.001 ? dx / len : 1

            let t = cumDist[i] / totalDist
            let profile = widthProfile(for: style, t: t)

            let topW: CGFloat
            let bottomW: CGFloat
            let cx: CGFloat
            let cy: CGFloat

            if style == .sketch {
                let wobble = (i == 0 || i == n - 1) ? 0 : rng.nextSigned(amplitude: min(1.8, baseWidth * 0.22))
                cx = points[i].x + nx * wobble
                cy = points[i].y + ny * wobble
                let closedScale: CGFloat = closed ? 1.0 : 1.0
                topW = max(0.6, halfBase * profile.top * closedScale)
                bottomW = max(0.6, halfBase * profile.bottom * closedScale)
            } else {
                cx = points[i].x
                cy = points[i].y
                topW = max(0.0, halfBase * profile.top)
                bottomW = max(0.0, halfBase * profile.bottom)
            }

            leftPts.append(CGPoint(x: cx + nx * topW, y: cy + ny * topW))
            rightPts.append(CGPoint(x: cx - nx * bottomW, y: cy - ny * bottomW))
        }

        let ribbon = CGMutablePath()
        ribbon.move(to: leftPts[0])
        for i in 1..<leftPts.count {
            ribbon.addLine(to: leftPts[i])
        }
        for i in stride(from: rightPts.count - 1, through: 0, by: -1) {
            ribbon.addLine(to: rightPts[i])
        }
        ribbon.closeSubpath()

        ctx.setFillColor(color)
        ctx.addPath(ribbon)
        ctx.fillPath()
    }

    private static func drawBlur(rect: CGRect, style: BlurStyle, intensity: CGFloat, in ctx: CGContext, baseImage: CGImage) {
        let imageBounds = CGRect(x: 0, y: 0, width: baseImage.width, height: baseImage.height)
        let clipped = rect.intersection(imageBounds).integral
        guard clipped.width >= 2, clipped.height >= 2 else { return }

        guard let cropped = baseImage.cropping(to: clipped) else { return }
        let ciInput = CIImage(cgImage: cropped)

        let filter: CIFilter?
        switch style {
        case .pixelate:
            let f = CIFilter(name: "CIPixellate")
            f?.setValue(ciInput, forKey: kCIInputImageKey)
            f?.setValue(max(6, intensity), forKey: kCIInputScaleKey)
            filter = f
        case .gaussian:
            let f = CIFilter(name: "CIGaussianBlur")
            f?.setValue(ciInput, forKey: kCIInputImageKey)
            f?.setValue(max(4, intensity * 0.7), forKey: kCIInputRadiusKey)
            filter = f
        }

        guard let output = filter?.outputImage,
              let rendered = ciContext.createCGImage(output, from: ciInput.extent) else {
            return
        }

        ctx.saveGState()
        ctx.clip(to: clipped)
        ctx.translateBy(x: 0, y: clipped.minY + clipped.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(rendered, in: clipped)
        ctx.restoreGState()
    }

    private static func drawHighlight(points: [CGPoint], color: CodableColor, strokeWidth: CGFloat, in ctx: CGContext) {
        guard points.count >= 2 else { return }
        let highlightColor = CGColor(red: color.red, green: color.green, blue: color.blue, alpha: 0.38)
        ctx.setStrokeColor(highlightColor)
        ctx.setLineWidth(max(18, strokeWidth * 4))
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.move(to: points[0])
        for p in points.dropFirst() {
            ctx.addLine(to: p)
        }
        ctx.strokePath()
    }

    private static func capHeadLength(strokeWidth: CGFloat, capSize: CGFloat, maxLen: CGFloat) -> CGFloat {
        let clampedSize = max(1, min(10, capSize))
        return min(max(12, strokeWidth * (1.8 + clampedSize * 0.65)), maxLen)
    }

    private static func drawArrowOrLine(
        from start: CGPoint,
        to end: CGPoint,
        controlPoint: CGPoint?,
        color: CGColor,
        strokeWidth: CGFloat,
        style: StrokeStyleKind,
        startCap: ArrowCapStyle,
        endCap: ArrowCapStyle,
        startCapSize: CGFloat,
        endCapSize: CGFloat,
        seed: UInt64,
        in ctx: CGContext
    ) {
        let chordLength = start.distance(to: end)
        let totalLength: CGFloat
        if let cp = controlPoint {
            totalLength = max(chordLength, start.distance(to: cp) + cp.distance(to: end))
        } else {
            totalLength = chordLength
        }
        guard totalLength > 1 else { return }

        let fallbackAngle = atan2(end.y - start.y, end.x - start.x)
        let startAngle: CGFloat
        if let cp = controlPoint, start.distance(to: cp) > 0.5 {
            startAngle = atan2(cp.y - start.y, cp.x - start.x)
        } else {
            startAngle = fallbackAngle
        }

        let endAngle: CGFloat
        if let cp = controlPoint, cp.distance(to: end) > 0.5 {
            endAngle = atan2(end.y - cp.y, end.x - cp.x)
        } else {
            endAngle = fallbackAngle
        }

        let maxCapLen = totalLength * 0.45
        let startTrim = startCap == .arrow
            ? capHeadLength(strokeWidth: strokeWidth, capSize: startCapSize, maxLen: maxCapLen) * 0.65
            : 0
        let endTrim = endCap == .arrow
            ? capHeadLength(strokeWidth: strokeWidth, capSize: endCapSize, maxLen: maxCapLen) * 0.65
            : 0

        let shaftStart = CGPoint(
            x: start.x + cos(startAngle) * startTrim,
            y: start.y + sin(startAngle) * startTrim
        )
        let shaftEnd = CGPoint(
            x: end.x - cos(endAngle) * endTrim,
            y: end.y - sin(endAngle) * endTrim
        )

        ctx.saveGState()
        if style.isVariableWidthProfile {
            let pts = sampleArrowOrLinePoints(from: shaftStart, to: shaftEnd, controlPoint: controlPoint)
            drawVariableWidthProfileStroke(
                points: pts,
                baseWidth: strokeWidth,
                style: style,
                color: color,
                seed: seed,
                closed: false,
                in: ctx
            )
        } else {
            applyStrokeStyle(style, strokeWidth: strokeWidth, in: ctx)
            ctx.setStrokeColor(color)
            ctx.setLineWidth(strokeWidth)
            ctx.setLineCap((startCap == .round && endCap == .round) ? .round : .butt)

            let shaftPath = buildArrowOrLineShaftPath(
                from: shaftStart,
                to: shaftEnd,
                controlPoint: controlPoint,
                style: style,
                seed: seed
            )
            ctx.addPath(shaftPath)
            ctx.strokePath()
        }
        ctx.restoreGState()

        drawCap(
            startCap,
            at: start,
            outwardAngle: startAngle + .pi,
            strokeWidth: strokeWidth,
            capSize: startCapSize,
            maxLen: maxCapLen,
            bothRound: startCap == .round && endCap == .round,
            color: color,
            in: ctx
        )
        drawCap(
            endCap,
            at: end,
            outwardAngle: endAngle,
            strokeWidth: strokeWidth,
            capSize: endCapSize,
            maxLen: maxCapLen,
            bothRound: startCap == .round && endCap == .round,
            color: color,
            in: ctx
        )
    }

    private static func buildArrowOrLineShaftPath(
        from start: CGPoint,
        to end: CGPoint,
        controlPoint: CGPoint?,
        style: StrokeStyleKind,
        seed: UInt64
    ) -> CGPath {
        guard let cp = controlPoint else {
            return buildStyledLinePath(from: start, to: end, style: style, seed: seed)
        }

        let path = CGMutablePath()
        if style != .sketch {
            path.move(to: start)
            path.addQuadCurve(to: end, control: cp)
            return path
        }

        let steps = 16
        var rng = SeededRNG(seed: seed)
        path.move(to: start)
        for i in 1...steps {
            let t = CGFloat(i) / CGFloat(steps)
            var pt = Annotation.quadraticBezierPoint(t: t, start: start, control: cp, end: end)
            if i < steps {
                pt.x += rng.nextSigned(amplitude: 2.8)
                pt.y += rng.nextSigned(amplitude: 2.8)
            }
            path.addLine(to: pt)
        }
        return path
    }

    private static func drawCap(
        _ cap: ArrowCapStyle,
        at point: CGPoint,
        outwardAngle: CGFloat,
        strokeWidth: CGFloat,
        capSize: CGFloat,
        maxLen: CGFloat,
        bothRound: Bool,
        color: CGColor,
        in ctx: CGContext
    ) {
        ctx.setFillColor(color)
        switch cap {
        case .none, .flat:
            break
        case .round:
            if !bothRound {
                let r = strokeWidth / 2
                ctx.fillEllipse(in: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2))
            }
        case .arrow:
            let headLength = capHeadLength(strokeWidth: strokeWidth, capSize: capSize, maxLen: maxLen)
            let headAngle: CGFloat = .pi / 6.5
            let p1 = CGPoint(
                x: point.x - headLength * cos(outwardAngle - headAngle),
                y: point.y - headLength * sin(outwardAngle - headAngle)
            )
            let p2 = CGPoint(
                x: point.x - headLength * cos(outwardAngle + headAngle),
                y: point.y - headLength * sin(outwardAngle + headAngle)
            )
            ctx.move(to: point)
            ctx.addLine(to: p1)
            ctx.addLine(to: p2)
            ctx.closePath()
            ctx.fillPath()
        case .circle:
            let clampedSize = max(1, min(10, capSize))
            let r = max(strokeWidth * 0.65, strokeWidth * (0.35 + clampedSize * 0.25))
            ctx.fillEllipse(in: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2))
        case .diamond:
            let clampedSize = max(1, min(10, capSize))
            let halfLen = max(strokeWidth * 1.0, strokeWidth * (0.6 + clampedSize * 0.4))
            let halfWidth = halfLen * 0.65
            let cosA = cos(outwardAngle)
            let sinA = sin(outwardAngle)
            let tip = CGPoint(x: point.x + cosA * halfLen, y: point.y + sinA * halfLen)
            let back = CGPoint(x: point.x - cosA * halfLen, y: point.y - sinA * halfLen)
            let left = CGPoint(x: point.x - sinA * halfWidth, y: point.y + cosA * halfWidth)
            let right = CGPoint(x: point.x + sinA * halfWidth, y: point.y - cosA * halfWidth)
            ctx.move(to: tip)
            ctx.addLine(to: left)
            ctx.addLine(to: back)
            ctx.addLine(to: right)
            ctx.closePath()
            ctx.fillPath()
        }
    }

    private static func drawText(
        rect: CGRect,
        content: String,
        fontSize: CGFloat,
        bold: Bool,
        hasBackground: Bool,
        color: CodableColor,
        in ctx: CGContext
    ) {
        if hasBackground {
            let bgPath = CGPath(roundedRect: rect, cornerWidth: 8, cornerHeight: 8, transform: nil)
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.65))
            ctx.addPath(bgPath)
            ctx.fillPath()
        }

        let font = bold
            ? NSFont.systemFont(ofSize: fontSize, weight: .bold)
            : NSFont.systemFont(ofSize: fontSize, weight: .medium)
        let nsColor = NSColor(cgColor: color.cgColor) ?? .systemRed
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: nsColor
        ]

        let textRect = rect.insetBy(dx: 8, dy: 6)
        let nsString = NSAttributedString(string: content, attributes: attrs)

        NSGraphicsContext.saveGraphicsState()
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.current = nsCtx
        nsString.draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawCallout(
        rect: CGRect,
        tailTip: CGPoint,
        content: String,
        fontSize: CGFloat,
        color: CodableColor,
        strokeWidth: CGFloat,
        in ctx: CGContext
    ) {
        let cornerRadius: CGFloat = 14
        let bubblePath = CGMutablePath()
        bubblePath.addRoundedRect(in: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius)

        let center = CGPoint(x: rect.midX, y: rect.midY)
        let angle = atan2(tailTip.y - center.y, tailTip.x - center.x)
        let baseHalfWidth: CGFloat = min(20, min(rect.width, rect.height) * 0.25)

        let baseCenter = CGPoint(
            x: max(rect.minX + 16, min(rect.maxX - 16, tailTip.x * 0.35 + center.x * 0.65)),
            y: max(rect.minY + 16, min(rect.maxY - 16, tailTip.y * 0.35 + center.y * 0.65))
        )
        let perpX = -sin(angle) * baseHalfWidth
        let perpY = cos(angle) * baseHalfWidth

        let tailPath = CGMutablePath()
        tailPath.move(to: CGPoint(x: baseCenter.x + perpX, y: baseCenter.y + perpY))
        tailPath.addLine(to: tailTip)
        tailPath.addLine(to: CGPoint(x: baseCenter.x - perpX, y: baseCenter.y - perpY))
        tailPath.closeSubpath()

        ctx.saveGState()
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.96))
        ctx.addPath(tailPath)
        ctx.fillPath()
        ctx.addPath(bubblePath)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(max(2.5, strokeWidth * 0.7))
        ctx.addPath(tailPath)
        ctx.strokePath()
        ctx.addPath(bubblePath)
        ctx.strokePath()

        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.96))
        ctx.addPath(bubblePath)
        ctx.fillPath()

        let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.black
        ]
        let textRect = rect.insetBy(dx: 12, dy: 10)
        let nsString = NSAttributedString(string: content, attributes: attrs)

        NSGraphicsContext.saveGraphicsState()
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.current = nsCtx
        nsString.draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawStepNumber(
        center: CGPoint,
        number: Int,
        radius: CGFloat,
        color: CodableColor,
        in ctx: CGContext
    ) {
        let circleRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)

        ctx.saveGState()
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: circleRect)
        ctx.restoreGState()

        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
        ctx.setLineWidth(max(2.5, radius * 0.14))
        ctx.strokeEllipse(in: circleRect)

        let text = "\(number)"
        let font = NSFont.systemFont(ofSize: radius * 1.15, weight: .bold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.white
        ]
        let nsStr = NSAttributedString(string: text, attributes: attrs)
        let size = nsStr.size()
        let textOrigin = CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2)

        NSGraphicsContext.saveGraphicsState()
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.current = nsCtx
        nsStr.draw(at: textOrigin)
        NSGraphicsContext.restoreGraphicsState()
    }
}

private struct SeededRNG {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    mutating func nextUInt64() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }

    mutating func nextFraction(min: CGFloat, max: CGFloat) -> CGFloat {
        let unit = CGFloat(nextUInt64() & 0xFFFF) / CGFloat(0xFFFF)
        return min + (max - min) * unit
    }

    mutating func nextSigned(amplitude: CGFloat) -> CGFloat {
        nextFraction(min: -amplitude, max: amplitude)
    }
}
