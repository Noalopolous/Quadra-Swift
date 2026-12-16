import SwiftUI
import AppKit

/// Gentle feedback when Return gives an error (SPEC-motion.md §8): the card gives one small sideways
/// nudge and a red tint that fades, and VoiceOver reads the error. A repeat restarts nothing and
/// stacks nothing: the nudge just runs on to its next rest. Under Reduce Motion only the tint shows.
struct ErrorFeedback: ViewModifier {
    let count: Int
    let message: String?
    let color: Color
    var cornerRadius: CGFloat = 22
    @State private var tinted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(color.opacity(tinted ? 0.12 : 0))
                .allowsHitTesting(false))
            .animation(reduceMotion ? nil : Motion.nudge) { $0.modifier(Nudge(phase: CGFloat(count))) }
            .onChange(of: count) {
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { tinted = true }
                DispatchQueue.main.async { withAnimation(Motion.linger) { tinted = false } }
                if let message, let window = NSApp.keyWindow {
                    NSAccessibility.post(element: window, notification: .announcementRequested,
                                         userInfo: [.announcement: message,
                                                    .priority: NSAccessibilityPriorityLevel.high.rawValue])
                }
            }
    }
}

/// One cycle of a sine per whole step of `phase`: right, left, rest. At rest on every whole number.
private struct Nudge: GeometryEffect {
    var phase: CGFloat
    var animatableData: CGFloat {
        get { phase }
        set { phase = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 4 * sin(2 * .pi * phase), y: 0))
    }
}
