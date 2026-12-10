import AppKit

@MainActor
public final class RegionOverlayCoordinator {
    private var panels: [RegionOverlayPanel] = []
    private var completion: ((Result<(CGRect, NSScreen), Error>?) -> Void)?

    public func beginSelection(completion: @escaping (Result<(CGRect, NSScreen), Error>?) -> Void) {
        self.completion = completion
        panels.removeAll()

        for screen in NSScreen.screens {
            let panel = RegionOverlayPanel(screen: screen) { [weak self] result in
                self?.finish(with: result)
            }
            panels.append(panel)
            panel.makeKeyAndOrderFront(nil)
        }

        NSApp.activate(ignoringOtherApps: true)
        NSCursor.crosshair.push()
    }

    private func finish(with result: (CGRect, NSScreen)?) {
        NSCursor.pop()
        for panel in panels {
            panel.orderOut(nil)
        }
        panels.removeAll()

        let cb = completion
        completion = nil
        if let result {
            cb?(.success(result))
        } else {
            cb?(nil)
        }
    }
}

private final class RegionOverlayPanel: NSPanel {
    private let targetScreen: NSScreen
    private let onComplete: ((CGRect, NSScreen)?) -> Void

    init(screen: NSScreen, onComplete: @escaping ((CGRect, NSScreen)?) -> Void) {
        self.targetScreen = screen
        self.onComplete = onComplete

        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let view = RegionSelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.onComplete = { [weak self] rect in
            guard let self else { return }
            if let rect {
                self.onComplete((rect, self.targetScreen))
            } else {
                self.onComplete(nil)
            }
        }
        contentView = view
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            onComplete(nil)
        } else {
            super.keyDown(with: event)
        }
    }
}

private final class RegionSelectionView: NSView {
    var onComplete: ((CGRect?) -> Void)?

    private var dragStart: CGPoint?
    private var currentPoint: CGPoint?
    private var mouseLocation: CGPoint?
    private var trackingArea: NSTrackingArea?

    override var acceptsFirstResponder: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        mouseLocation = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        dragStart = pt
        currentPoint = pt
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        currentPoint = convert(event.locationInWindow, from: nil)
        mouseLocation = currentPoint
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let start = dragStart, let end = currentPoint else {
            onComplete?(nil)
            return
        }
        let rect = CGRect.enclosing(start, end).standardized
        dragStart = nil
        currentPoint = nil
        if rect.width >= 6 && rect.height >= 6 {
            onComplete?(rect)
        } else {
            onComplete?(nil)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onComplete?(nil)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            onComplete?(nil)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.0, alpha: 0.32).setFill()
        bounds.fill()

        if let start = dragStart, let current = currentPoint {
            let selection = CGRect.enclosing(start, current).standardized
            if let ctx = NSGraphicsContext.current?.cgContext {
                ctx.saveGState()
                ctx.setBlendMode(.clear)
                ctx.fill(selection)
                ctx.restoreGState()
            }

            NSColor.systemBlue.setStroke()
            let border = NSBezierPath(rect: selection.insetBy(dx: -0.5, dy: -0.5))
            border.lineWidth = 2
            border.stroke()

            let scale = window?.backingScaleFactor ?? 2.0
            let pxW = Int(selection.width * scale)
            let pxH = Int(selection.height * scale)
            drawBadge(text: "\(pxW) × \(pxH)", near: selection)
        } else if let mouse = mouseLocation {
            // Subtle crosshair guide lines
            NSColor.white.withAlphaComponent(0.35).setStroke()
            let hLine = NSBezierPath()
            hLine.move(to: CGPoint(x: 0, y: mouse.y))
            hLine.line(to: CGPoint(x: bounds.width, y: mouse.y))
            hLine.lineWidth = 0.75
            hLine.stroke()

            let vLine = NSBezierPath()
            vLine.move(to: CGPoint(x: mouse.x, y: 0))
            vLine.line(to: CGPoint(x: mouse.x, y: bounds.height))
            vLine.lineWidth = 0.75
            vLine.stroke()
        }
    }

    private func drawBadge(text: String, near rect: CGRect) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let str = NSAttributedString(string: text, attributes: attrs)
        let textSize = str.size()
        let padding = CGSize(width: 16, height: 8)
        let badgeSize = CGSize(width: textSize.width + padding.width, height: textSize.height + padding.height)

        var origin = CGPoint(x: rect.minX, y: rect.minY - badgeSize.height - 8)
        if origin.y < 8 {
            origin.y = rect.maxY + 8
        }
        if origin.x + badgeSize.width > bounds.maxX - 8 {
            origin.x = bounds.maxX - badgeSize.width - 8
        }

        let badgeRect = CGRect(origin: origin, size: badgeSize)
        NSColor(white: 0.08, alpha: 0.85).setFill()
        NSBezierPath(roundedRect: badgeRect, xRadius: 6, yRadius: 6).fill()

        str.draw(at: CGPoint(x: badgeRect.minX + 8, y: badgeRect.minY + 4))
    }
}
