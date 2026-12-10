import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct EditorWindowView: View {
    @Bindable var appState: AppState
    @State private var showCopiedToast = false
    @State private var showEffectsPopover = false
    @State private var isDropTargeted = false
    @State private var keyMonitor: Any?

    var body: some View {
        VStack(spacing: 0) {
            topToolbar
            Divider()

            if let doc = appState.store.activeDocument {
                HStack(spacing: 0) {
                    CanvasView(document: doc) {
                        appState.store.persist(document: doc)
                    }

                    Divider()

                    ToolPropertiesPanel(document: doc) {
                        appState.store.persist(document: doc)
                    }
                    .frame(width: 240)
                }
                .id(doc.id)
            } else {
                emptyStateView
            }

            RecentTrayView(store: appState.store) { doc in
                copyDocument(doc)
            }
        }
        .frame(minWidth: 1020, minHeight: 650)
        .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .overlay {
            if isDropTargeted {
                ZStack {
                    Color.accentColor.opacity(0.12)
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                        .padding(14)

                    VStack(spacing: 10) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 42, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                        Text("Drop Image to Open in Capture It")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 18)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                    .shadow(radius: 10)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: isDropTargeted)
        .overlay(alignment: .topTrailing) {
            if showCopiedToast {
                Label("Copied to Clipboard", systemImage: "checkmark.circle.fill")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.green.gradient, in: Capsule())
                    .shadow(radius: 8)
                    .padding(.top, 58)
                    .padding(.trailing, 18)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onChange(of: appState.copyFeedbackCount) { _, _ in
            showCopiedFeedbackToast()
        }
        .onAppear {
            installDeleteKeyMonitor()
        }
        .onDisappear {
            if let keyMonitor {
                NSEvent.removeMonitor(keyMonitor)
                self.keyMonitor = nil
            }
        }
    }

    private func installDeleteKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty else {
                return event
            }
            let consumed = MainActor.assumeIsolated {
                // Do not intercept if focus is inside any text edit field
                if AppState.isTextInputFocused() {
                    return false
                }
                guard let doc = appState.store.activeDocument,
                      doc.editingTextAnnotationID == nil else {
                    return false
                }

                // 51 = Backspace, 117 = Forward Delete
                if event.keyCode == 51 || event.keyCode == 117 {
                    guard !doc.selectedAnnotationIDs.isEmpty else { return false }
                    doc.deleteSelectedAnnotation()
                    appState.store.persist(document: doc)
                    return true
                }

                // Single-key shortcuts for unified Arrow / Line tool: A (arrow), L (plain line)
                if let chars = event.charactersIgnoringModifiers?.lowercased() {
                    if chars == "a" {
                        doc.activeTool = .arrow
                        doc.pendingCropRect = nil
                        if doc.currentStartCap == .none && doc.currentEndCap == .none {
                            doc.currentEndCap = .arrow
                        }
                        return true
                    } else if chars == "l" {
                        doc.activeTool = .arrow
                        doc.pendingCropRect = nil
                        doc.currentStartCap = .none
                        doc.currentEndCap = .none
                        return true
                    }
                }
                return false
            }
            return consumed ? nil : event
        }
    }

    private var topToolbar: some View {
        HStack(spacing: 10) {
            Menu {
                Button("Capture Region (⌘⇧1)") { appState.startRegionCapture() }
                Button("Capture Window (⌘⇧2)") { appState.startWindowCapture() }
                Button("Capture Fullscreen (⌘⇧3)") { appState.startFullscreenCapture() }
                Divider()
                Menu("Delay: \(appState.captureDelaySeconds == 0 ? "None" : "\(appState.captureDelaySeconds)s")") {
                    Button("No Delay") { appState.captureDelaySeconds = 0 }
                    Button("3 Seconds") { appState.captureDelaySeconds = 3 }
                    Button("5 Seconds") { appState.captureDelaySeconds = 5 }
                    Button("10 Seconds") { appState.captureDelaySeconds = 10 }
                }
            } label: {
                Label("Capture", systemImage: "camera.viewfinder")
                    .fontWeight(.semibold)
            }
            .menuStyle(.borderedButton)
            .tint(.red)

            Divider().frame(height: 22)

            if let doc = appState.store.activeDocument {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(ToolType.allCases) { tool in
                            ToolButton(
                                tool: tool,
                                isSelected: doc.activeTool == tool
                            ) {
                                doc.activeTool = tool
                                if tool == .arrow && doc.currentEndCap == .round {
                                    doc.currentEndCap = .arrow
                                }
                                if tool != .crop {
                                    doc.pendingCropRect = nil
                                }
                            }
                        }
                    }
                }

                Divider().frame(height: 22)

                // Snagit Image Effects Popover Button
                Button {
                    showEffectsPopover.toggle()
                } label: {
                    Label("Effects", systemImage: "sparkles")
                }
                .buttonStyle(.bordered)
                .tint(doc.effects.hasAnyEffect ? .accentColor : .secondary)
                .popover(isPresented: $showEffectsPopover, arrowEdge: .bottom) {
                    EffectsPopoverView(document: doc) {
                        appState.store.persist(document: doc)
                    }
                }
                .help("Drop Shadow, Torn/Jagged Edge, Border & Rounded Corners")

                Spacer()

                HStack(spacing: 4) {
                    Button {
                        doc.undo()
                        appState.store.persist(document: doc)
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .disabled(!doc.canUndo)
                    .help("Undo (⌘Z)")
                    .keyboardShortcut("z", modifiers: .command)

                    Button {
                        doc.redo()
                        appState.store.persist(document: doc)
                    } label: {
                        Image(systemName: "arrow.uturn.forward")
                    }
                    .disabled(!doc.canRedo)
                    .help("Redo (⌘⇧Z)")
                    .keyboardShortcut("z", modifiers: [.command, .shift])

                    Button {
                        doc.deleteSelectedAnnotation()
                        appState.store.persist(document: doc)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .disabled(doc.selectedAnnotationID == nil)
                    .help("Delete Selected (⌫)")
                    .keyboardShortcut(.delete, modifiers: [])
                }

                Divider().frame(height: 22)

                HStack(spacing: 4) {
                    Button {
                        let current = doc.zoomScale ?? 1.0
                        doc.zoomScale = max(0.2, current - 0.2)
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                    }
                    .help("Zoom Out")

                    Button(doc.zoomScale == nil ? "Fit" : "\(Int((doc.zoomScale ?? 1) * 100))%") {
                        doc.zoomScale = (doc.zoomScale == nil) ? 1.0 : nil
                    }
                    .frame(minWidth: 44)
                    .help("Toggle Fit / 100%")

                    Button {
                        let current = doc.zoomScale ?? 1.0
                        doc.zoomScale = min(4.0, current + 0.2)
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                    }
                    .help("Zoom In")
                }

                Divider().frame(height: 22)

                Button {
                    copyActiveDocument()
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                .buttonStyle(.borderedProminent)
                .help("Copy flattened JPEG image to clipboard (⌘C)")

                Button {
                    saveActiveDocument()
                } label: {
                    Label("Save", systemImage: "square.and.arrow.down")
                }
                .help("Save as JPEG, PNG, or HEIC (⌘S)")
            } else {
                Spacer()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var emptyStateView: some View {
        VStack(spacing: 18) {
            Image(systemName: "camera.viewfinder")
                .font(.system(size: 54))
                .foregroundStyle(.secondary)

            Text("Capture It")
                .font(.title.bold())

            Text("Capture a region, window, or full screen — or paste (⌘V) or drop an image to annotate and share.")
                .foregroundStyle(.secondary)

            if !appState.hasScreenRecordingPermission {
                VStack(spacing: 8) {
                    Label("Screen Recording permission is required to capture your screen.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Button("Grant Screen Recording Access") {
                        PermissionService.requestScreenRecordingPermission()
                        PermissionService.openScreenRecordingSettings()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding()
                .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            }

            HStack(spacing: 12) {
                Button {
                    appState.startRegionCapture()
                } label: {
                    Label("Capture Region (⌘⇧1)", systemImage: "rectangle.dashed")
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    appState.startWindowCapture()
                } label: {
                    Label("Capture Window (⌘⇧2)", systemImage: "macwindow")
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                }

                Button {
                    appState.startFullscreenCapture()
                } label: {
                    Label("Fullscreen (⌘⇧3)", systemImage: "display")
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: NSColor(white: 0.14, alpha: 1.0)))
    }

    private func copyActiveDocument() {
        guard let doc = appState.store.activeDocument else { return }
        copyDocument(doc)
    }

    private func saveActiveDocument() {
        guard let doc = appState.store.activeDocument else { return }
        ExportService.saveWithPanel(document: doc)
    }

    private func copyDocument(_ doc: CaptureDocument) {
        appState.copyDocument(doc)
    }

    private func showCopiedFeedbackToast() {
        withAnimation(.spring(duration: 0.25)) {
            showCopiedToast = true
        }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.easeOut(duration: 0.2)) {
                showCopiedToast = false
            }
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let imageProviders = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) ||
            $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)
        }
        guard !imageProviders.isEmpty else { return false }

        for provider in imageProviders {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    let url: URL?
                    if let data = item as? Data {
                        url = URL(dataRepresentation: data, relativeTo: nil)
                    } else if let directURL = item as? URL {
                        url = directURL
                    } else if let nsURL = item as? NSURL {
                        url = nsURL as URL
                    } else {
                        url = nil
                    }
                    guard let fileURL = url else { return }
                    Task { @MainActor in
                        if let cgImage = ImageImportService.loadImage(from: fileURL) {
                            let title = fileURL.deletingPathExtension().lastPathComponent
                            appState.store.addCapture(
                                image: cgImage,
                                title: title.isEmpty ? "Imported" : title
                            )
                        }
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let data else { return }
                    Task { @MainActor in
                        if let cgImage = ImageImportService.loadImage(from: data) {
                            appState.store.addCapture(image: cgImage, title: "Dropped")
                        }
                    }
                }
            }
        }
        return true
    }
}

private struct EffectsPopoverView: View {
    @Bindable var document: CaptureDocument
    let onCommit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Image Effects", systemImage: "sparkles")
                    .font(.headline)
                Spacer()
                Button("Reset") {
                    document.recordUndoSnapshot()
                    document.effects = ImageEffects()
                    onCommit()
                }
                .controlSize(.small)
                .disabled(!document.effects.hasAnyEffect)
            }

            Divider()

            // Drop Shadow
            Toggle("Drop Shadow", isOn: Binding(
                get: { document.effects.hasDropShadow },
                set: { val in
                    document.recordUndoSnapshot()
                    document.effects.hasDropShadow = val
                    onCommit()
                }
            ))
            .font(.subheadline.weight(.medium))

            if document.effects.hasDropShadow {
                HStack {
                    Text("Blur")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: Binding(
                        get: { document.effects.shadowRadius },
                        set: { val in
                            document.effects.shadowRadius = val
                            onCommit()
                        }
                    ), in: 8...64, step: 2)
                    Text("\(Int(document.effects.shadowRadius))")
                        .font(.caption.monospacedDigit())
                        .frame(width: 28)
                }
            }

            // Torn / Jagged Edge
            VStack(alignment: .leading, spacing: 6) {
                Text("Torn / Jagged Edge")
                    .font(.subheadline.weight(.medium))
                Picker("Torn Edge", selection: Binding(
                    get: { document.effects.tornEdge },
                    set: { val in
                        document.recordUndoSnapshot()
                        document.effects.tornEdge = val
                        onCommit()
                    }
                )) {
                    ForEach(TornEdgeOption.allCases, id: \.self) { opt in
                        Text(opt.label).tag(opt)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            // Rounded Corners
            if document.effects.tornEdge == .none {
                HStack {
                    Text("Corners")
                        .font(.subheadline.weight(.medium))
                    Slider(value: Binding(
                        get: { document.effects.cornerRadius },
                        set: { val in
                            document.effects.cornerRadius = val
                            onCommit()
                        }
                    ), in: 0...40, step: 2)
                    Text("\(Int(document.effects.cornerRadius))px")
                        .font(.caption.monospacedDigit())
                        .frame(width: 38)
                }
            }

            // Border
            Toggle("Border Frame", isOn: Binding(
                get: { document.effects.hasBorder },
                set: { val in
                    document.recordUndoSnapshot()
                    document.effects.hasBorder = val
                    onCommit()
                }
            ))
            .font(.subheadline.weight(.medium))

            if document.effects.hasBorder {
                HStack {
                    Text("Width")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Slider(value: Binding(
                        get: { document.effects.borderWidth },
                        set: { val in
                            document.effects.borderWidth = val
                            onCommit()
                        }
                    ), in: 1...16, step: 1)
                    Text("\(Int(document.effects.borderWidth))px")
                        .font(.caption.monospacedDigit())
                        .frame(width: 34)
                }
            }
        }
        .padding(14)
        .frame(width: 310)
    }
}

private struct ToolButton: View {
    let tool: ToolType
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: tool.systemImage)
                    .font(.system(size: 13, weight: .medium))
                Text(tool.label)
                    .font(.system(size: 9.5, weight: .medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 5)
            .frame(minWidth: 46)
            .frame(height: 38)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(isSelected ? Color.accentColor.opacity(0.2) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5)
            )
            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
        }
        .buttonStyle(.plain)
        .help("\(tool.label) (\(tool.shortcutHint))")
    }
}
