import SwiftUI
import AppKit

/// A soft highlight that spreads across a key from where it was pressed, then fades (SPEC-motion.md §4).
/// `flash` changes when the matching key is typed on the keyboard; that spreads from the centre.
/// Under Reduce Motion the key simply tints. Nothing runs once the highlight has faded.
struct KeyRipple: View {
    let pressed: Bool
    let flash: Int
    let pointer: CGPoint?
    let color: Color
    @State private var center: CGPoint = .zero
    @State private var grown = false
    @State private var visible = false
    @State private var token = 0   // the latest start; an older flash's fade-out is ignored
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            let size = 2 * hypot(g.size.width, g.size.height)   // covers the key from any starting point
            let mid = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
            Circle().fill(color)
                .frame(width: size, height: size)
                .scaleEffect(grown ? 1 : 0.04)
                .position(center)
                .opacity(visible ? 1 : 0)
                .onChange(of: pressed) { _, down in
                    if down { start(at: pointer ?? mid) } else { end(token) }
                }
                .onChange(of: flash) {
                    start(at: mid)
                    let started = token
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { if !pressed { end(started) } }
                }
        }
        .clipShape(Capsule())
        .allowsHitTesting(false)
    }

    private func start(at point: CGPoint) {
        token += 1
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { center = point; grown = reduceMotion; visible = true }
        guard !reduceMotion else { return }
        let started = token
        // Next frame, so the small starting circle renders before it spreads.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) {
            if started == token { withAnimation(Motion.spread) { grown = true } }
        }
    }

    private func end(_ started: Int) {
        guard started == token else { return }
        withAnimation(Motion.fade) { visible = false }
    }
}

/// Flashes the keypad key matching a key typed on the keyboard, while the expression field has focus.
struct KeyboardFlash: ViewModifier {
    let tab: CalcTab
    let flash: (String) -> Void
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onAppear {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    MainActor.assumeIsolated {
                        if let id = Self.keyID(for: event), !(id == "AC" && tab.showHistory), let field = tab.field?.field,
                           let window = field.window, event.window === window, window.isKeyWindow,
                           (window.firstResponder as? NSText)?.delegate === field {
                            flash(id)
                        }
                    }
                    return event
                }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
    }

    /// The keypad key id for a typed key, or nil when the keypad has no match.
    static func keyID(for event: NSEvent) -> String? {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return nil }
        switch event.keyCode {
        case 36, 76: return "⏎"   // Return, keypad Enter
        case 51: return "⌫"
        case 53: return "AC"      // Esc
        default: break
        }
        guard let typed = event.charactersIgnoringModifiers, typed.count == 1 else { return nil }
        let id = ["*": "×", "/": "÷", "-": "−"][typed] ?? typed
        return "0123456789.()+×÷−".contains(id) ? id : nil
    }
}
