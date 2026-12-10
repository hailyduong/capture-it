import AppKit
import SwiftUI

@MainActor
public final class CountdownCoordinator {
    private var panel: NSPanel?

    public func runCountdown(seconds: Int) async -> Bool {
        guard seconds > 0 else { return true }
        let screen = NSScreen.screenUnderMouse() ?? NSScreen.main ?? NSScreen.screens[0]
        let size = CGSize(width: 140, height: 140)
        let frame = CGRect(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.midY - size.height / 2,
            width: size.width,
            height: size.height
        )

        let model = CountdownModel(remaining: seconds)
        let hosting = NSHostingView(rootView: CountdownPillView(model: model))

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
        panel.ignoresMouseEvents = true
        panel.contentView = hosting
        panel.orderFrontRegardless()
        self.panel = panel

        for value in stride(from: seconds, through: 1, by: -1) {
            model.remaining = value
            try? await Task.sleep(for: .seconds(1))
        }

        panel.orderOut(nil)
        self.panel = nil
        return true
    }
}

@MainActor
@Observable
private final class CountdownModel {
    var remaining: Int
    init(remaining: Int) { self.remaining = remaining }
}

private struct CountdownPillView: View {
    let model: CountdownModel

    var body: some View {
        ZStack {
            Circle()
                .fill(.ultraThinMaterial)
                .overlay(
                    Circle().stroke(Color.white.opacity(0.25), lineWidth: 2)
                )
            VStack(spacing: 2) {
                Text("\(model.remaining)")
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("CAPTURING")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 132, height: 132)
    }
}
