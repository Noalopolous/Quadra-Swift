import SwiftUI

/// The one way panels come and go (SPEC-motion.md §7): history, graph info and the in-window message.
/// A panel slides a few points in from its edge, fades in, and sharpens from a light blur; it leaves
/// the same way, a little faster. Under Reduce Motion it only fades.
extension AnyTransition {
    static func panel(_ edge: Edge) -> AnyTransition {
        let effect = AnyTransition.modifier(active: PanelEffect(edge: edge, shown: false),
                                            identity: PanelEffect(edge: edge, shown: true))
        return .asymmetric(insertion: effect, removal: effect.animation(Motion.exit))
    }
}

private struct PanelEffect: ViewModifier {
    let edge: Edge
    let shown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let distance: CGFloat = 10, blur: CGFloat = 6

    func body(content: Content) -> some View {
        let still = shown || reduceMotion
        let d = still ? 0 : Self.distance
        content
            .offset(x: edge == .leading ? -d : edge == .trailing ? d : 0,
                    y: edge == .top ? -d : edge == .bottom ? d : 0)
            .blur(radius: still ? 0 : Self.blur)
            .opacity(shown ? 1 : 0)
    }
}
