import AppKit
import CoreGraphics
@preconcurrency import ScreenCaptureKit

public enum CaptureError: LocalizedError {
    case noDisplayFound
    case captureFailed
    case permissionDenied

    public var errorDescription: String? {
        switch self {
        case .noDisplayFound:
            return "No active display was found for capture."
        case .captureFailed:
            return "Failed to capture screenshot."
        case .permissionDenied:
            return "Screen Recording permission is required. Please enable Capture It in System Settings > Privacy & Security > Screen Recording."
        }
    }
}

@MainActor
public final class ScreenCaptureService {
    public static let shared = ScreenCaptureService()
    private init() {}

    public func captureFullscreen(screen: NSScreen? = nil) async throws -> CGImage {
        let targetScreen = screen ?? NSScreen.screenUnderMouse() ?? NSScreen.main
        guard let targetScreen, let displayID = targetScreen.displayID else {
            throw CaptureError.noDisplayFound
        }

        let content = try await shareableContent()
        guard let display = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else {
            throw CaptureError.noDisplayFound
        }

        let scale = targetScreen.backingScaleFactor
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.width = Int(CGFloat(display.width) * scale)
        config.height = Int(CGFloat(display.height) * scale)
        config.showsCursor = false
        config.capturesAudio = false

        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// Captures a region specified in AppKit screen-local coordinates (origin bottom-left of `screen.frame`).
    public func captureRegion(_ localRect: CGRect, on screen: NSScreen) async throws -> CGImage {
        guard let displayID = screen.displayID else {
            throw CaptureError.noDisplayFound
        }

        let content = try await shareableContent()
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw CaptureError.noDisplayFound
        }

        let scale = screen.backingScaleFactor
        // Convert AppKit bottom-left screen-local rect to top-left display-local rect
        let topLeftY = screen.frame.height - localRect.maxY
        let sourceRect = CGRect(
            x: max(0, localRect.minX),
            y: max(0, topLeftY),
            width: max(1, localRect.width),
            height: max(1, localRect.height)
        )

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.sourceRect = sourceRect
        config.width = max(1, Int(sourceRect.width * scale))
        config.height = max(1, Int(sourceRect.height * scale))
        config.showsCursor = false
        config.capturesAudio = false

        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    public func listCapturableWindows() async throws -> [SCWindow] {
        let content = try await shareableContent()
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return content.windows.filter { window in
            guard window.isOnScreen,
                  window.frame.width >= 30,
                  window.frame.height >= 30,
                  window.owningApplication?.processID != ownPID else {
                return false
            }
            // Exclude invisible system/menu bar extras
            return window.windowLayer == 0
        }
    }

    public func captureWindow(_ window: SCWindow) async throws -> CGImage {
        let scale = NSScreen.screens.first(where: { $0.frame.intersects(window.frame) })?.backingScaleFactor ?? 2.0
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        config.width = max(1, Int(window.frame.width * scale))
        config.height = max(1, Int(window.frame.height * scale))
        config.showsCursor = false
        config.capturesAudio = false
        config.ignoreShadowsSingleWindow = false

        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    private func shareableContent() async throws -> SCShareableContent {
        do {
            return try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            if !PermissionService.hasScreenRecordingPermission {
                throw CaptureError.permissionDenied
            }
            throw error
        }
    }
}

public extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    static func screenUnderMouse() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return screens.first { $0.frame.contains(mouse) }
    }
}
