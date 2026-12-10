import AppKit
@preconcurrency import ScreenCaptureKit

@MainActor
public final class WindowPickerCoordinator {
    private var panels: [WindowPickerPanel] = []
    private var completion: ((SCWindow?) -> Void)?

    public func beginPicking(windows: [SCWindow], completion: @escaping (SCWindow?) -> Void) {
        self.completion = completion
        panels.removeAll()

        for screen in NSScreen.screens {
            let panel = WindowPickerPanel(screen: screen, windows: windows) { [weak self] selected in
                self?.finish(with: selected)
            }
            panels.append(panel)
            panel.makeKeyAndOrderFront(nil)
        }

        NSApp.activate(ignoringOtherApps: true)
    }

    private func finish(with window: SCWindow?) {
        for panel in panels {
            panel.orderOut(nil)
        }
        panels.removeAll()

        let cb = completion
        completion = nil
        cb?(window)
    }
}

private final class WindowPickerPanel: NSPanel {
    private let onComplete: (SCWindow?) -> Void

    init(screen: NSScreen, windows: [SCWindow], onComplete: @escaping (SCWindow?) -> Void) {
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
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let view = WindowPickerView(
            frame: NSRect(origin: .zero, size: screen.frame.size),
            screen: screen,
            windows: windows
        )
        view.onComplete = onComplete
        contentView = view
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onComplete(nil)
        } else {
            super.keyDown(with: event)
        }
    }
}

private final class WindowPickerView: NSView {
    var onComplete: ((SCWindow?) -> Void)?

    private let screen: NSScreen
    private let windows: [SCWindow]
    private var hoveredWindow: SCWindow?
    private var trackingArea: NSTrackingArea?

    init(frame: NSRect, screen: NSScreen, windows: [SCWindow]) {
        self.screen = screen
        self.windows = windows
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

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
        let localPt = convert(event.locationInWindow, from: nil)
        let cgGlobalPt = appKitToCGPoint(localPt: localPt)
        hoveredWindow = windows.first { $0.frame.contains(cgGlobalPt) }
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        onComplete?(hoveredWindow)
    }

    override func rightMouseDown(with event: NSEvent) {
        onComplete?(nil)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onComplete?(nil)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.0, alpha: 0.25).setFill()
        bounds.fill()

        guard let window = hoveredWindow else {
            drawPromptBanner()
            return
        }

        let localRect = cgRectToAppKitLocal(window.frame)
        if let ctx = NSGraphicsContext.current?.cgContext {
            ctx.saveGState()
            ctx.setBlendMode(.clear)
            ctx.fill(localRect)
            ctx.restoreGState()
        }

        NSColor.systemBlue.withAlphaComponent(0.14).setFill()
        localRect.fill()

        NSColor.systemBlue.setStroke()
        let border = NSBezierPath(rect: localRect.insetBy(dx: 1, dy: 1))
        border.lineWidth = 3
        border.stroke()

        let appName = window.owningApplication?.applicationName ?? "Window"
        let title = (window.title?.isEmpty == false) ? "\(appName) — \(window.title!)" : appName
        drawWindowLabel(title, in: localRect)
    }

    private func drawPromptBanner() {
        let text = "Hover over a window and click to capture • Esc to cancel"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 14, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let str = NSAttributedString(string: text, attributes: attrs)
        let size = str.size()
        let rect = CGRect(
            x: (bounds.width - size.width - 28) / 2,
            y: bounds.height - 90,
            width: size.width + 28,
            height: size.height + 16
        )
        NSColor(white: 0.08, alpha: 0.85).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10).fill()
        str.draw(at: CGPoint(x: rect.minX + 14, y: rect.minY + 8))
    }

    private func drawWindowLabel(_ text: String, in rect: CGRect) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let str = NSAttributedString(string: text, attributes: attrs)
        let size = str.size()
        let clampedW = min(size.width + 24, max(120, rect.width - 16))
        let badgeRect = CGRect(
            x: rect.midX - clampedW / 2,
            y: rect.midY - (size.height + 14) / 2,
            width: clampedW,
            height: size.height + 14
        )
        NSColor(white: 0.08, alpha: 0.88).setFill()
        NSBezierPath(roundedRect: badgeRect, xRadius: 8, yRadius: 8).fill()
        str.draw(in: badgeRect.insetBy(dx: 12, dy: 7))
    }

    /// Converts view-local AppKit point to CGDisplay global top-left coordinates used by SCWindow.frame.
    private func appKitToCGPoint(localPt: CGPoint) -> CGPoint {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let globalAppKitX = screen.frame.minX + localPt.x
        let globalAppKitY = screen.frame.minY + localPt.y
        return CGPoint(x: globalAppKitX, y: primaryHeight - globalAppKitY)
    }

    private func cgRectToAppKitLocal(_ cgRect: CGRect) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let globalAppKitY = primaryHeight - cgRect.maxY
        return CGRect(
            x: cgRect.minX - screen.frame.minX,
            y: globalAppKitY - screen.frame.minY,
            width: cgRect.width,
            height: cgRect.height
        )
    }
}
