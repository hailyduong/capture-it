import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
public final class AppState {
    public let store = CaptureStore()
    public var captureDelaySeconds: Int = 0
    public var lastErrorMessage: String?
    public var hasScreenRecordingPermission: Bool = PermissionService.hasScreenRecordingPermission
    public var copyFeedbackCount: Int = 0

    private let regionCoordinator = RegionOverlayCoordinator()
    private let windowPickerCoordinator = WindowPickerCoordinator()
    private let countdownCoordinator = CountdownCoordinator()
    private var hudPanel: NSPanel?
    var openEditorAction: (() -> Void)?

    public init() {}

    public func refreshPermissions() {
        hasScreenRecordingPermission = PermissionService.hasScreenRecordingPermission
    }

    public func openEditorWindow() {
        NSApp.activate(ignoringOtherApps: true)
        openEditorAction?()
    }

    public static func isTextInputFocused() -> Bool {
        guard let responder = NSApp.keyWindow?.firstResponder else { return false }
        return responder is NSTextView || responder is NSTextField
    }

    @discardableResult
    public func copyActiveDocument(pasteboard: NSPasteboard = .general) -> Bool {
        guard let doc = store.activeDocument else { return false }
        return copyDocument(doc, pasteboard: pasteboard)
    }

    @discardableResult
    public func copyDocument(_ doc: CaptureDocument, pasteboard: NSPasteboard = .general) -> Bool {
        let success = ExportService.copyToClipboard(document: doc, pasteboard: pasteboard)
        if success {
            copyFeedbackCount += 1
        }
        return success
    }

    @discardableResult
    public func pasteFromClipboard(pasteboard: NSPasteboard = .general) -> Int {
        let imported = ImageImportService.extractImages(from: pasteboard)
        guard !imported.isEmpty else { return 0 }
        for item in imported {
            store.addCapture(image: item.image, title: item.title)
        }
        openEditorWindow()
        return imported.count
    }

    public func toggleCaptureHUD() {
        if let hudPanel, hudPanel.isVisible {
            hudPanel.orderOut(nil)
            return
        }

        let screen = NSScreen.screenUnderMouse() ?? NSScreen.main ?? NSScreen.screens[0]
        let size = CGSize(width: 340, height: 175)
        let frame = CGRect(
            x: screen.visibleFrame.midX - size.width / 2,
            y: screen.visibleFrame.maxY - size.height - 60,
            width: size.width,
            height: size.height
        )

        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.contentView = NSHostingView(rootView: CaptureHUDView(appState: self) { [weak panel] in
            panel?.orderOut(nil)
        })
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.hudPanel = panel
    }

    public func startRegionCapture() {
        Task { [self] in
            refreshPermissions()
            let hiddenWindows = await hideWindowsForCapture()
            if captureDelaySeconds > 0 {
                _ = await countdownCoordinator.runCountdown(seconds: captureDelaySeconds)
            }
            regionCoordinator.beginSelection { [weak self] result in
                guard let self else { return }
                guard let result else {
                    self.restoreWindowsAfterCapture(hiddenWindows)
                    return
                }
                switch result {
                case .success(let (rect, screen)):
                    Task { @MainActor in
                        await self.performCapture(title: "Region", windowsToRestore: hiddenWindows) {
                            try await ScreenCaptureService.shared.captureRegion(rect, on: screen)
                        }
                    }
                case .failure(let error):
                    self.restoreWindowsAfterCapture(hiddenWindows)
                    self.presentError(error)
                }
            }
        }
    }

    public func startWindowCapture() {
        Task { [self] in
            refreshPermissions()
            let hiddenWindows = await hideWindowsForCapture()
            do {
                if captureDelaySeconds > 0 {
                    _ = await countdownCoordinator.runCountdown(seconds: captureDelaySeconds)
                }
                let windows = try await ScreenCaptureService.shared.listCapturableWindows()
                windowPickerCoordinator.beginPicking(windows: windows) { [weak self] selectedWindow in
                    guard let self else { return }
                    guard let selectedWindow else {
                        self.restoreWindowsAfterCapture(hiddenWindows)
                        return
                    }
                    let title = selectedWindow.owningApplication?.applicationName ?? "Window"
                    Task { @MainActor in
                        await self.performCapture(title: title, windowsToRestore: hiddenWindows) {
                            try await ScreenCaptureService.shared.captureWindow(selectedWindow)
                        }
                    }
                }
            } catch {
                restoreWindowsAfterCapture(hiddenWindows)
                presentError(error)
            }
        }
    }

    public func startFullscreenCapture() {
        Task {
            refreshPermissions()
            let hiddenWindows = await hideWindowsForCapture()
            if captureDelaySeconds > 0 {
                _ = await countdownCoordinator.runCountdown(seconds: captureDelaySeconds)
            }
            await performCapture(title: "Fullscreen", windowsToRestore: hiddenWindows) {
                try await ScreenCaptureService.shared.captureFullscreen()
            }
        }
    }

    private func hideWindowsForCapture() async -> [NSWindow] {
        var didHideAny = false
        if let hudPanel, hudPanel.isVisible {
            hudPanel.orderOut(nil)
            didHideAny = true
        }

        var hiddenWindows: [NSWindow] = []
        for window in NSApp.windows where window.isVisible && !(window is NSPanel) && window.level == .normal {
            hiddenWindows.append(window)
            window.orderOut(nil)
            didHideAny = true
        }

        if didHideAny {
            // Allow macOS WindowServer/compositor to finish hiding windows before capture/overlays
            try? await Task.sleep(for: .milliseconds(150))
        }
        return hiddenWindows
    }

    private func restoreWindowsAfterCapture(_ windows: [NSWindow]) {
        for window in windows {
            window.makeKeyAndOrderFront(nil)
        }
        if !windows.isEmpty {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func performCapture(
        title: String,
        windowsToRestore: [NSWindow],
        operation: () async throws -> CGImage
    ) async {
        do {
            // Brief yield so overlay panels are fully dismissed from screen compositor
            try? await Task.sleep(for: .milliseconds(90))
            let cgImage = try await operation()
            store.addCapture(image: cgImage, title: title)
            restoreWindowsAfterCapture(windowsToRestore)
            openEditorWindow()
        } catch {
            restoreWindowsAfterCapture(windowsToRestore)
            presentError(error)
        }
    }

    private func presentError(_ error: Error) {
        lastErrorMessage = error.localizedDescription
        let alert = NSAlert()
        alert.messageText = "Capture Failed"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        if !PermissionService.hasScreenRecordingPermission {
            alert.addButton(withTitle: "Open Screen Recording Settings")
        }
        let response = alert.runModal()
        if response == .alertSecondButtonReturn {
            PermissionService.openScreenRecordingSettings()
        }
    }
}

@main
struct CaptureItApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @State private var appState = AppState()

    var body: some Scene {
        Window("Capture It", id: "editor") {
            EditorWindowView(appState: appState)
                .onAppear {
                    wireAppState()
                }
        }
        .defaultSize(width: 1120, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Capture Region") { appState.startRegionCapture() }
                    .keyboardShortcut("1", modifiers: [.command, .shift])
                Button("Capture Window") { appState.startWindowCapture() }
                    .keyboardShortcut("2", modifiers: [.command, .shift])
                Button("Capture Fullscreen") { appState.startFullscreenCapture() }
                    .keyboardShortcut("3", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save...") {
                    if let doc = appState.store.activeDocument {
                        ExportService.saveWithPanel(document: doc)
                    }
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(appState.store.activeDocument == nil)
            }
            CommandGroup(replacing: .pasteboard) {
                Button("Cut") {
                    NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil)
                }
                .keyboardShortcut("x", modifiers: .command)

                Button("Copy") {
                    if AppState.isTextInputFocused() {
                        NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
                    } else {
                        appState.copyActiveDocument()
                    }
                }
                .keyboardShortcut("c", modifiers: .command)

                Button("Paste") {
                    if AppState.isTextInputFocused() {
                        NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
                    } else {
                        appState.pasteFromClipboard()
                    }
                }
                .keyboardShortcut("v", modifiers: .command)

                Button("Delete") {
                    if AppState.isTextInputFocused() {
                        NSApp.sendAction(#selector(NSText.delete(_:)), to: nil, from: nil)
                    } else if let doc = appState.store.activeDocument,
                              doc.editingTextAnnotationID == nil,
                              !doc.selectedAnnotationIDs.isEmpty {
                        doc.deleteSelectedAnnotation()
                        appState.store.persist(document: doc)
                    }
                }

                Divider()

                Button("Select All") {
                    if AppState.isTextInputFocused() {
                        NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
                    }
                }
                .keyboardShortcut("a", modifiers: .command)
            }
        }
    }

    private func wireAppState() {
        appState.openEditorAction = {
            openWindow(id: "editor")
        }
        appDelegate.appState = appState
        appDelegate.setupStatusBarIfNeeded()
        HotkeyManager.shared.registerDefaultHotkeys(
            onRegion: { appState.startRegionCapture() },
            onWindow: { appState.startWindowCapture() },
            onFullscreen: { appState.startFullscreenCapture() },
            onShowEditor: { appState.openEditorWindow() }
        )
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var appState: AppState?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        setupStatusBarIfNeeded()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running in the menu bar like Snagit
        false
    }

    func setupStatusBarIfNeeded() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "Capture It")
        }

        let menu = NSMenu()
        menu.addItem(withTitle: "Capture HUD", action: #selector(showHUD), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Capture Region (⌘⇧1)", action: #selector(captureRegion), keyEquivalent: "")
        menu.addItem(withTitle: "Capture Window (⌘⇧2)", action: #selector(captureWindow), keyEquivalent: "")
        menu.addItem(withTitle: "Capture Fullscreen (⌘⇧3)", action: #selector(captureFullscreen), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Open Editor (⌘⇧0)", action: #selector(openEditor), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Capture It", action: #selector(quitApp), keyEquivalent: "q")

        for menuItem in menu.items where menuItem.action != nil && menuItem.action != #selector(quitApp) {
            menuItem.target = self
        }

        item.menu = menu
        statusItem = item
    }

    @objc private func showHUD() { appState?.toggleCaptureHUD() }
    @objc private func captureRegion() { appState?.startRegionCapture() }
    @objc private func captureWindow() { appState?.startWindowCapture() }
    @objc private func captureFullscreen() { appState?.startFullscreenCapture() }
    @objc private func openEditor() { appState?.openEditorWindow() }
    @objc private func quitApp() { NSApp.terminate(nil) }
}
