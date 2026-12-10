import CoreGraphics
import Foundation
import SwiftUI

public enum ToolType: String, CaseIterable, Identifiable, Sendable {
    case select
    case arrow
    case pen
    case rectangle
    case ellipse
    case text
    case callout
    case stepNumber
    case highlight
    case blur
    case crop

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .select: return "Select"
        case .arrow: return "Arrow / Line"
        case .pen: return "Pen"
        case .rectangle: return "Rectangle"
        case .ellipse: return "Ellipse"
        case .text: return "Text"
        case .callout: return "Callout"
        case .stepNumber: return "Step"
        case .highlight: return "Highlight"
        case .blur: return "Blur"
        case .crop: return "Crop"
        }
    }

    public var systemImage: String {
        switch self {
        case .select: return "cursorarrow"
        case .arrow: return "arrow.up.right"
        case .pen: return "scribble.variable"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .text: return "textformat"
        case .callout: return "bubble.left"
        case .stepNumber: return "1.circle.fill"
        case .highlight: return "highlighter"
        case .blur: return "eye.slash"
        case .crop: return "crop"
        }
    }

    public var shortcutHint: String {
        switch self {
        case .select: return "V"
        case .arrow: return "A"
        case .pen: return "P"
        case .rectangle: return "R"
        case .ellipse: return "O"
        case .text: return "T"
        case .callout: return "C"
        case .stepNumber: return "N"
        case .highlight: return "H"
        case .blur: return "B"
        case .crop: return "X"
        }
    }
}

public enum StrokeStyleKind: String, Codable, CaseIterable, Sendable {
    case solid
    case dashed
    case dotted
    case sketch
    case spindle
    case wave
    case chamfer
    case wedge
    case comet
    case arch

    public var label: String {
        switch self {
        case .solid: return "Uniform"
        case .dashed: return "Dashed"
        case .dotted: return "Dotted"
        case .sketch: return "Sketch"
        case .spindle: return "Spindle"
        case .wave: return "Wave"
        case .chamfer: return "Chamfer"
        case .wedge: return "Wedge"
        case .comet: return "Comet"
        case .arch: return "Arch"
        }
    }

    public var isVariableWidthProfile: Bool {
        switch self {
        case .solid, .dashed, .dotted:
            return false
        case .sketch, .spindle, .wave, .chamfer, .wedge, .comet, .arch:
            return true
        }
    }
}

public enum TornEdgeOption: String, Codable, CaseIterable, Sendable {
    case none
    case bottom
    case bottomAndRight
    case all

    public var label: String {
        switch self {
        case .none: return "None"
        case .bottom: return "Bottom"
        case .bottomAndRight: return "Bottom & Right"
        case .all: return "All Edges"
        }
    }
}

public struct ImageEffects: Codable, Equatable, Sendable {
    public var hasDropShadow: Bool
    public var shadowRadius: CGFloat
    public var shadowOpacity: CGFloat
    public var cornerRadius: CGFloat
    public var hasBorder: Bool
    public var borderWidth: CGFloat
    public var borderColor: CodableColor
    public var tornEdge: TornEdgeOption

    public init(
        hasDropShadow: Bool = false,
        shadowRadius: CGFloat = 24,
        shadowOpacity: CGFloat = 0.42,
        cornerRadius: CGFloat = 0,
        hasBorder: Bool = false,
        borderWidth: CGFloat = 4,
        borderColor: CodableColor = .black,
        tornEdge: TornEdgeOption = .none
    ) {
        self.hasDropShadow = hasDropShadow
        self.shadowRadius = shadowRadius
        self.shadowOpacity = shadowOpacity
        self.cornerRadius = cornerRadius
        self.hasBorder = hasBorder
        self.borderWidth = borderWidth
        self.borderColor = borderColor
        self.tornEdge = tornEdge
    }

    public var hasAnyEffect: Bool {
        hasDropShadow || cornerRadius > 0 || hasBorder || tornEdge != .none
    }

    /// Extra canvas padding around the image so drop shadows & borders render without clipping.
    public var canvasPadding: CGFloat {
        var pad: CGFloat = 0
        if hasDropShadow {
            pad = max(pad, shadowRadius * 1.6 + 12)
        }
        if hasBorder {
            pad = max(pad, borderWidth + 4)
        }
        return pad
    }
}

public struct CodableColor: Codable, Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public var cgColor: CGColor {
        CGColor(red: red, green: green, blue: blue, alpha: alpha)
    }

    public var swiftUIColor: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: alpha)
    }

    public init(color: Color) {
        let nsColor = NSColor(color).usingColorSpace(.sRGB) ?? .systemRed
        self.red = Double(nsColor.redComponent)
        self.green = Double(nsColor.greenComponent)
        self.blue = Double(nsColor.blueComponent)
        self.alpha = Double(nsColor.alphaComponent)
    }

    public static let snagitRed = CodableColor(red: 0.93, green: 0.22, blue: 0.20)
    public static let snagitOrange = CodableColor(red: 0.98, green: 0.55, blue: 0.14)
    public static let snagitYellow = CodableColor(red: 0.98, green: 0.84, blue: 0.16)
    public static let snagitGreen = CodableColor(red: 0.18, green: 0.74, blue: 0.38)
    public static let snagitBlue = CodableColor(red: 0.15, green: 0.52, blue: 0.96)
    public static let snagitPurple = CodableColor(red: 0.58, green: 0.30, blue: 0.92)
    public static let white = CodableColor(red: 1.0, green: 1.0, blue: 1.0)
    public static let black = CodableColor(red: 0.08, green: 0.08, blue: 0.10)

    public static let palette: [CodableColor] = [
        .snagitRed, .snagitOrange, .snagitYellow, .snagitGreen,
        .snagitBlue, .snagitPurple, .white, .black
    ]
}

public enum ArrowCapStyle: String, Codable, CaseIterable, Sendable {
    case none
    case round
    case flat
    case arrow
    case circle
    case diamond

    public var label: String {
        switch self {
        case .none: return "None"
        case .round: return "Round"
        case .flat: return "Flat"
        case .arrow: return "Arrow"
        case .circle: return "Circle"
        case .diamond: return "Diamond"
        }
    }

    public var hasAdjustableSize: Bool {
        switch self {
        case .arrow, .circle, .diamond:
            return true
        case .none, .round, .flat:
            return false
        }
    }
}

public enum ShadowDirection: String, Codable, CaseIterable, Sendable {
    case none
    case topLeft
    case top
    case topRight
    case left
    case center
    case right
    case bottomLeft
    case bottom
    case bottomRight

    public static let gridOrder: [[ShadowDirection]] = [
        [.topLeft, .top, .topRight],
        [.left, .center, .right],
        [.bottomLeft, .bottom, .bottomRight]
    ]

    public func offset(distance: CGFloat = 4) -> CGSize {
        switch self {
        case .none, .center:
            return .zero
        case .topLeft:
            return CGSize(width: -distance, height: -distance)
        case .top:
            return CGSize(width: 0, height: -distance)
        case .topRight:
            return CGSize(width: distance, height: -distance)
        case .left:
            return CGSize(width: -distance, height: 0)
        case .right:
            return CGSize(width: distance, height: 0)
        case .bottomLeft:
            return CGSize(width: -distance, height: distance)
        case .bottom:
            return CGSize(width: 0, height: distance)
        case .bottomRight:
            return CGSize(width: distance, height: distance)
        }
    }
}

public struct ShadowSettings: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var direction: ShadowDirection

    public init(isEnabled: Bool = true, direction: ShadowDirection = .bottomRight) {
        self.isEnabled = isEnabled
        self.direction = direction
    }
}

public enum BlurStyle: String, Codable, CaseIterable, Sendable {
    case pixelate
    case gaussian

    public var label: String {
        switch self {
        case .pixelate: return "Pixelate"
        case .gaussian: return "Blur"
        }
    }
}

public enum AnnotationHandle: Equatable, Sendable {
    case start
    case end
    case controlPoint
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
    case tailTip
}

public struct HandlePosition: Identifiable, Sendable {
    public let id: String
    public let handle: AnnotationHandle
    public let point: CGPoint

    public init(handle: AnnotationHandle, point: CGPoint) {
        self.handle = handle
        self.point = point
        self.id = "\(handle)"
    }
}

public enum AnnotationKind: Codable, Equatable, Sendable {
    case arrow(start: CGPoint, end: CGPoint, controlPoint: CGPoint? = nil)
    case line(start: CGPoint, end: CGPoint, controlPoint: CGPoint? = nil)
    case freehand(points: [CGPoint])
    case rectangle(rect: CGRect, cornerRadius: CGFloat, filled: Bool)
    case ellipse(rect: CGRect, filled: Bool)
    case text(rect: CGRect, content: String, fontSize: CGFloat, bold: Bool, hasBackground: Bool)
    case callout(rect: CGRect, tailTip: CGPoint, content: String, fontSize: CGFloat)
    case stepNumber(center: CGPoint, number: Int, radius: CGFloat)
    case highlight(points: [CGPoint])
    case blur(rect: CGRect, style: BlurStyle, intensity: CGFloat)
}

public struct Annotation: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var kind: AnnotationKind
    public var color: CodableColor
    public var strokeWidth: CGFloat
    public var strokeStyle: StrokeStyleKind
    public var opacity: CGFloat
    public var startCap: ArrowCapStyle
    public var endCap: ArrowCapStyle
    public var startCapSize: CGFloat
    public var endCapSize: CGFloat
    public var shadow: ShadowSettings

    public init(
        id: UUID = UUID(),
        kind: AnnotationKind,
        color: CodableColor = .snagitRed,
        strokeWidth: CGFloat = 6,
        strokeStyle: StrokeStyleKind = .solid,
        opacity: CGFloat = 1.0,
        startCap: ArrowCapStyle = .none,
        endCap: ArrowCapStyle? = nil,
        startCapSize: CGFloat = 3,
        endCapSize: CGFloat = 3,
        shadow: ShadowSettings = ShadowSettings()
    ) {
        self.id = id
        self.kind = kind
        self.color = color
        self.strokeWidth = strokeWidth
        self.strokeStyle = strokeStyle
        self.opacity = opacity
        self.startCap = startCap
        if let endCap {
            self.endCap = endCap
        } else if case .arrow = kind {
            self.endCap = .arrow
        } else {
            self.endCap = .round
        }
        self.startCapSize = startCapSize
        self.endCapSize = endCapSize
        self.shadow = shadow
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, color, strokeWidth, strokeStyle, opacity
        case startCap, endCap, startCapSize, endCapSize, shadow
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(AnnotationKind.self, forKey: .kind)
        color = try container.decode(CodableColor.self, forKey: .color)
        strokeWidth = try container.decode(CGFloat.self, forKey: .strokeWidth)
        strokeStyle = try container.decodeIfPresent(StrokeStyleKind.self, forKey: .strokeStyle) ?? .solid
        opacity = try container.decode(CGFloat.self, forKey: .opacity)
        startCap = try container.decodeIfPresent(ArrowCapStyle.self, forKey: .startCap) ?? .none
        if let decodedEndCap = try container.decodeIfPresent(ArrowCapStyle.self, forKey: .endCap) {
            endCap = decodedEndCap
        } else if case .arrow = kind {
            endCap = .arrow
        } else {
            endCap = .round
        }
        startCapSize = try container.decodeIfPresent(CGFloat.self, forKey: .startCapSize) ?? 3
        endCapSize = try container.decodeIfPresent(CGFloat.self, forKey: .endCapSize) ?? 3
        shadow = try container.decodeIfPresent(ShadowSettings.self, forKey: .shadow) ?? ShadowSettings()
    }

    public var toolType: ToolType {
        switch kind {
        case .arrow, .line: return .arrow
        case .freehand: return .pen
        case .rectangle: return .rectangle
        case .ellipse: return .ellipse
        case .text: return .text
        case .callout: return .callout
        case .stepNumber: return .stepNumber
        case .highlight: return .highlight
        case .blur: return .blur
        }
    }

    public static func defaultControlPoint(from start: CGPoint, to end: CGPoint) -> CGPoint {
        let mid = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        let dx = end.x - start.x
        let dy = end.y - start.y
        let len = hypot(dx, dy)
        guard len > 0.001 else {
            return CGPoint(x: mid.x, y: mid.y - 30)
        }
        let offset = min(60, max(24, len * 0.22))
        let nx = -dy / len
        let ny = dx / len
        return CGPoint(x: mid.x + nx * offset, y: mid.y + ny * offset)
    }

    public static func quadraticBezierPoint(t: CGFloat, start: CGPoint, control: CGPoint, end: CGPoint) -> CGPoint {
        let oneMinusT = 1 - t
        let x = oneMinusT * oneMinusT * start.x + 2 * oneMinusT * t * control.x + t * t * end.x
        let y = oneMinusT * oneMinusT * start.y + 2 * oneMinusT * t * control.y + t * t * end.y
        return CGPoint(x: x, y: y)
    }

    public var boundingBox: CGRect {
        switch kind {
        case .arrow(let start, let end, let controlPoint),
             .line(let start, let end, let controlPoint):
            var box = CGRect.enclosing(start, end).standardized
            if let cp = controlPoint {
                box = box.union(CGRect(origin: cp, size: .zero))
            }
            return box
        case .rectangle(let rect, _, _),
             .ellipse(let rect, _),
             .text(let rect, _, _, _, _),
             .blur(let rect, _, _):
            return rect.standardized
        case .callout(let rect, let tailTip, _, _):
            let box = rect.standardized
            return box.union(CGRect(origin: tailTip, size: .zero))
        case .stepNumber(let center, _, let radius):
            return CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        case .highlight(let points), .freehand(let points):
            guard let first = points.first else { return .zero }
            var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
            for p in points {
                minX = min(minX, p.x)
                maxX = max(maxX, p.x)
                minY = min(minY, p.y)
                maxY = max(maxY, p.y)
            }
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }
    }

    public func hitTest(point: CGPoint, tolerance: CGFloat = 14) -> Bool {
        switch kind {
        case .arrow(let start, let end, let controlPoint),
             .line(let start, let end, let controlPoint):
            let hitTol = max(tolerance, strokeWidth)
            if let cp = controlPoint {
                let steps = 24
                var prev = start
                for i in 1...steps {
                    let t = CGFloat(i) / CGFloat(steps)
                    let curr = Annotation.quadraticBezierPoint(t: t, start: start, control: cp, end: end)
                    if point.distanceToSegment(from: prev, to: curr) <= hitTol {
                        return true
                    }
                    prev = curr
                }
                return point.distance(to: cp) <= hitTol
            }
            return point.distanceToSegment(from: start, to: end) <= hitTol
        case .rectangle(let rect, _, let filled):
            let r = rect.standardized
            if filled {
                return r.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
            }
            let outer = r.insetBy(dx: -tolerance, dy: -tolerance)
            let inner = r.insetBy(dx: tolerance, dy: tolerance)
            if inner.width > 0 && inner.height > 0 {
                return outer.contains(point) && !inner.contains(point)
            }
            return outer.contains(point)
        case .ellipse(let rect, let filled):
            let r = rect.standardized
            let outer = r.insetBy(dx: -tolerance, dy: -tolerance)
            if !outer.contains(point) { return false }
            if filled { return true }
            let rx = max(r.width / 2, 1)
            let ry = max(r.height / 2, 1)
            let dx = point.x - r.midX
            let dy = point.y - r.midY
            let norm = (dx * dx) / (rx * rx) + (dy * dy) / (ry * ry)
            return norm >= 0.55 && norm <= 1.45
        case .text(let rect, _, _, _, _), .blur(let rect, _, _):
            return rect.standardized.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        case .callout(let rect, let tailTip, _, _):
            return rect.standardized.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
                || point.distance(to: tailTip) <= tolerance * 1.5
        case .stepNumber(let center, _, let radius):
            return point.distance(to: center) <= radius + tolerance
        case .highlight(let points), .freehand(let points):
            guard points.count >= 2 else {
                return points.first.map { $0.distance(to: point) <= tolerance + strokeWidth } ?? false
            }
            for i in 0..<(points.count - 1) {
                if point.distanceToSegment(from: points[i], to: points[i + 1]) <= tolerance + strokeWidth {
                    return true
                }
            }
            return false
        }
    }

    public var handles: [HandlePosition] {
        switch kind {
        case .arrow(let start, let end, let controlPoint),
             .line(let start, let end, let controlPoint):
            var result = [
                HandlePosition(handle: .start, point: start),
                HandlePosition(handle: .end, point: end)
            ]
            if let cp = controlPoint {
                result.append(HandlePosition(handle: .controlPoint, point: cp))
            }
            return result
        case .rectangle(let rect, _, _),
             .ellipse(let rect, _),
             .text(let rect, _, _, _, _),
             .blur(let rect, _, _):
            let r = rect.standardized
            return [
                HandlePosition(handle: .topLeft, point: CGPoint(x: r.minX, y: r.minY)),
                HandlePosition(handle: .topRight, point: CGPoint(x: r.maxX, y: r.minY)),
                HandlePosition(handle: .bottomLeft, point: CGPoint(x: r.minX, y: r.maxY)),
                HandlePosition(handle: .bottomRight, point: CGPoint(x: r.maxX, y: r.maxY))
            ]
        case .callout(let rect, let tailTip, _, _):
            let r = rect.standardized
            return [
                HandlePosition(handle: .topLeft, point: CGPoint(x: r.minX, y: r.minY)),
                HandlePosition(handle: .topRight, point: CGPoint(x: r.maxX, y: r.minY)),
                HandlePosition(handle: .bottomLeft, point: CGPoint(x: r.minX, y: r.maxY)),
                HandlePosition(handle: .bottomRight, point: CGPoint(x: r.maxX, y: r.maxY)),
                HandlePosition(handle: .tailTip, point: tailTip)
            ]
        case .stepNumber, .highlight, .freehand:
            return []
        }
    }

    public func translated(by delta: CGSize) -> Annotation {
        var copy = self
        switch kind {
        case .arrow(let start, let end, let controlPoint):
            copy.kind = .arrow(
                start: start.offset(by: delta),
                end: end.offset(by: delta),
                controlPoint: controlPoint?.offset(by: delta)
            )
        case .line(let start, let end, let controlPoint):
            copy.kind = .line(
                start: start.offset(by: delta),
                end: end.offset(by: delta),
                controlPoint: controlPoint?.offset(by: delta)
            )
        case .freehand(let points):
            copy.kind = .freehand(points: points.map { $0.offset(by: delta) })
        case .rectangle(let rect, let cornerRadius, let filled):
            copy.kind = .rectangle(rect: rect.offsetBy(dx: delta.width, dy: delta.height), cornerRadius: cornerRadius, filled: filled)
        case .ellipse(let rect, let filled):
            copy.kind = .ellipse(rect: rect.offsetBy(dx: delta.width, dy: delta.height), filled: filled)
        case .text(let rect, let content, let fontSize, let bold, let hasBackground):
            copy.kind = .text(rect: rect.offsetBy(dx: delta.width, dy: delta.height), content: content, fontSize: fontSize, bold: bold, hasBackground: hasBackground)
        case .callout(let rect, let tailTip, let content, let fontSize):
            copy.kind = .callout(
                rect: rect.offsetBy(dx: delta.width, dy: delta.height),
                tailTip: tailTip.offset(by: delta),
                content: content,
                fontSize: fontSize
            )
        case .stepNumber(let center, let number, let radius):
            copy.kind = .stepNumber(center: center.offset(by: delta), number: number, radius: radius)
        case .highlight(let points):
            copy.kind = .highlight(points: points.map { $0.offset(by: delta) })
        case .blur(let rect, let style, let intensity):
            copy.kind = .blur(rect: rect.offsetBy(dx: delta.width, dy: delta.height), style: style, intensity: intensity)
        }
        return copy
    }

    public func movedHandle(_ handle: AnnotationHandle, to point: CGPoint) -> Annotation {
        var copy = self
        switch kind {
        case .arrow(let start, let end, let controlPoint):
            switch handle {
            case .start: copy.kind = .arrow(start: point, end: end, controlPoint: controlPoint)
            case .end: copy.kind = .arrow(start: start, end: point, controlPoint: controlPoint)
            case .controlPoint: copy.kind = .arrow(start: start, end: end, controlPoint: point)
            default: break
            }
        case .line(let start, let end, let controlPoint):
            switch handle {
            case .start: copy.kind = .line(start: point, end: end, controlPoint: controlPoint)
            case .end: copy.kind = .line(start: start, end: point, controlPoint: controlPoint)
            case .controlPoint: copy.kind = .line(start: start, end: end, controlPoint: point)
            default: break
            }
        case .rectangle(let rect, let cornerRadius, let filled):
            copy.kind = .rectangle(rect: rect.standardized.resized(handle: handle, to: point), cornerRadius: cornerRadius, filled: filled)
        case .ellipse(let rect, let filled):
            copy.kind = .ellipse(rect: rect.standardized.resized(handle: handle, to: point), filled: filled)
        case .text(let rect, let content, let fontSize, let bold, let hasBackground):
            copy.kind = .text(rect: rect.standardized.resized(handle: handle, to: point), content: content, fontSize: fontSize, bold: bold, hasBackground: hasBackground)
        case .callout(let rect, let tailTip, let content, let fontSize):
            if handle == .tailTip {
                copy.kind = .callout(rect: rect, tailTip: point, content: content, fontSize: fontSize)
            } else {
                copy.kind = .callout(rect: rect.standardized.resized(handle: handle, to: point), tailTip: tailTip, content: content, fontSize: fontSize)
            }
        case .blur(let rect, let style, let intensity):
            copy.kind = .blur(rect: rect.standardized.resized(handle: handle, to: point), style: style, intensity: intensity)
        case .stepNumber, .highlight, .freehand:
            break
        }
        return copy
    }
}

public extension CGPoint {
    func offset(by delta: CGSize) -> CGPoint {
        CGPoint(x: x + delta.width, y: y + delta.height)
    }

    func distance(to other: CGPoint) -> CGFloat {
        hypot(x - other.x, y - other.y)
    }

    func distanceToSegment(from a: CGPoint, to b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        if lenSq == 0 { return distance(to: a) }
        let t = max(0, min(1, ((x - a.x) * dx + (y - a.y) * dy) / lenSq))
        let proj = CGPoint(x: a.x + t * dx, y: a.y + t * dy)
        return distance(to: proj)
    }
}

public extension CGRect {
    static func enclosing(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(
            x: min(a.x, b.x),
            y: min(a.y, b.y),
            width: abs(b.x - a.x),
            height: abs(b.y - a.y)
        )
    }

    func resized(handle: AnnotationHandle, to point: CGPoint, minSize: CGFloat = 12) -> CGRect {
        var minX = self.minX
        var maxX = self.maxX
        var minY = self.minY
        var maxY = self.maxY

        switch handle {
        case .topLeft:
            minX = min(point.x, maxX - minSize)
            minY = min(point.y, maxY - minSize)
        case .topRight:
            maxX = max(point.x, minX + minSize)
            minY = min(point.y, maxY - minSize)
        case .bottomLeft:
            minX = min(point.x, maxX - minSize)
            maxY = max(point.y, minY + minSize)
        case .bottomRight:
            maxX = max(point.x, minX + minSize)
            maxY = max(point.y, minY + minSize)
        case .start, .end, .controlPoint, .tailTip:
            break
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
