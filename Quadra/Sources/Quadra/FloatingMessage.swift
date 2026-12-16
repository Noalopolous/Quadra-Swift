import AppKit
import SwiftUI

/// A short message near the top of the screen, for Services run from other apps.
/// It never takes focus or brings Quadra forward, ignores the mouse, and fades after about 2 seconds.
@MainActor
enum FloatingMessage {
    private static var panel: NSPanel?
    private static var hideTask: Task<Void, Never>?
    private(set) static var isShowing = false

    static func show(_ text: String) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let host = NSHostingView(rootView: Bubble(text: text))
        panel.contentView = host
        let size = host.fittingSize
        // The screen the pointer is on: where the user is working.
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            panel.setFrame(NSRect(x: visible.midX - size.width / 2, y: visible.maxY - size.height - 24,
                                  width: size.width, height: size.height), display: true)
        }
        // Quadra may be hidden after a background launch; showing a panel must not activate it.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.alphaValue = animate ? 0 : 1
        panel.orderFrontRegardless()
        isShowing = true
        if animate { NSAnimationContext.runAnimationGroup { $0.duration = Motion.fadeSeconds; panel.animator().alphaValue = 1 } }
        NSAccessibility.post(element: panel, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])

        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            if animate {
                await NSAnimationContext.runAnimationGroup { $0.duration = Motion.exitSeconds; panel.animator().alphaValue = 0 }
            }
            if !Task.isCancelled { panel.orderOut(nil); isShowing = false }
        }
    }

    private static func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        return p
    }

    private struct Bubble: View {
        let text: String
        var body: some View {
            Text(text)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .frame(maxWidth: 420)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
                .padding(8)   // room for the shadow
                .fixedSize()
        }
    }
}
