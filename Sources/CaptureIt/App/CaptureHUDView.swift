import SwiftUI

struct CaptureHUDView: View {
    @Bindable var appState: AppState
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Label("Capture It", systemImage: "camera.viewfinder")
                    .font(.headline)
                Spacer()
                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 10) {
                HUDCaptureButton(
                    title: "Region",
                    shortcut: "⌘⇧1",
                    systemImage: "rectangle.dashed",
                    tint: .red
                ) {
                    onClose()
                    appState.startRegionCapture()
                }

                HUDCaptureButton(
                    title: "Window",
                    shortcut: "⌘⇧2",
                    systemImage: "macwindow",
                    tint: .blue
                ) {
                    onClose()
                    appState.startWindowCapture()
                }

                HUDCaptureButton(
                    title: "Fullscreen",
                    shortcut: "⌘⇧3",
                    systemImage: "display",
                    tint: .purple
                ) {
                    onClose()
                    appState.startFullscreenCapture()
                }
            }

            HStack {
                Text("Delay:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Delay", selection: $appState.captureDelaySeconds) {
                    Text("Off").tag(0)
                    Text("3s").tag(3)
                    Text("5s").tag(5)
                    Text("10s").tag(10)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Spacer()

                Button("Editor") {
                    onClose()
                    appState.openEditorWindow()
                }
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 340)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        )
    }
}

private struct HUDCaptureButton: View {
    let title: String
    let shortcut: String
    let systemImage: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption.weight(.semibold))
                Text(shortcut)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}
