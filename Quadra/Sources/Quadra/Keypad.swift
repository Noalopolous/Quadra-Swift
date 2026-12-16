import SwiftUI
import CalcEngine

enum KeyRole { case function, number, op, control, accent }

enum KeyAction {
    case insert(String)            // plain text or a template with □
    case postfix(String)           // needs something before it: ^(□), !, %, °
    case binary(String)            // + − × ÷ continue from ans
    case backspace, clear, submit, toggleAngle, graph
}

struct KeySpec: Identifiable {
    let id: String
    let label: Text
    let action: KeyAction
    let role: KeyRole
    let help: String

    init(_ id: String, _ label: Text? = nil, _ action: KeyAction, role: KeyRole = .function, help: String = "") {
        self.id = id
        self.label = label ?? Text(id)
        self.action = action
        self.role = role
        self.help = help
    }
}

/// Label helpers for superscripts/subscripts on keys.
private func sup(_ base: String, _ exponent: String) -> Text {
    Text(base) + Text(exponent).font(.system(size: 11, weight: .medium)).baselineOffset(8)
}
private func sub(_ base: String, _ subscriptText: String) -> Text {
    Text(base) + Text(subscriptText).font(.system(size: 11, weight: .medium)).baselineOffset(-5)
}

enum Keypad {
    /// Columns 4–7 of rows 1–4 and row 5 are the same in every mode.
    static func rows(for mode: CalcMode, angle: AngleMode) -> [[KeySpec]] {
        let left = leftColumns(for: mode, angle: angle)
        let right: [[KeySpec]] = [
            [KeySpec("(", nil, .insert("("), role: .op), KeySpec(")", nil, .insert(")"), role: .op),
             KeySpec("⌫", Text(Image(systemName: "delete.left")), .backspace, role: .control, help: "Delete (⌫)"),
             KeySpec("AC", nil, .clear, role: .control, help: "Clear (Esc)")],
            [num("7"), num("8"), num("9"), KeySpec("÷", nil, .binary("÷"), role: .op)],
            [num("4"), num("5"), num("6"), KeySpec("×", nil, .binary("×"), role: .op)],
            [num("1"), num("2"), num("3"), KeySpec("−", nil, .binary("−"), role: .op)],
            [num("0"), num("."),
             KeySpec("⏎", Text(Image(systemName: "return")), .submit, role: .accent, help: "Evaluate (Return)"),
             KeySpec("+", nil, .binary("+"), role: .op)],
        ]
        return (0..<5).map { left[$0] + right[$0] }
    }

    private static func num(_ s: String) -> KeySpec { KeySpec(s, nil, .insert(s), role: .number) }

    private static let sharedBottom: [KeySpec] = [
        KeySpec("x", nil, .insert("x"), help: "Variable x"),
        KeySpec("y", nil, .insert("y"), help: "Variable y"),
        KeySpec("=", nil, .insert(" = "), help: "Equals: assign (x = 3), solve (2x + 1 = 7), or define y = f(x)"),
    ]

    static func leftColumns(for mode: CalcMode, angle: AngleMode) -> [[KeySpec]] {
        switch mode {
        case .algebra:
            return [
                [KeySpec("x^□", sup("x", "□"), .postfix("^(□)"), help: "Power"),
                 KeySpec("ⁿ√□", Text("ⁿ√□"), .insert("root(□, □)"), help: "n-th root: root(n, x)"),
                 KeySpec("<", nil, .insert(" < "))],
                [KeySpec("□/□", Text("□⁄□"), .insert("(□)/(□)"), help: "Fraction"),
                 KeySpec("|□|", nil, .insert("abs(□)"), help: "Absolute value"),
                 KeySpec("≤", nil, .insert(" ≤ "))],
                [KeySpec("log_□", sub("log", "□"), .insert("log(□, □)"), help: "Logarithm: log(base, x)"),
                 KeySpec("□!", nil, .postfix("!"), help: "Factorial"),
                 KeySpec(">", nil, .insert(" > "))],
                [KeySpec("i", nil, .insert("i"), help: "Imaginary unit"),
                 KeySpec("%", nil, .postfix("%"), help: "Percent (÷100)"),
                 KeySpec("≥", nil, .insert(" ≥ "))],
                sharedBottom,
            ]
        case .trigonometry:
            return [
                [KeySpec("sin", nil, .insert("sin(□)")),
                 KeySpec("cos", nil, .insert("cos(□)")),
                 KeySpec("tan", nil, .insert("tan(□)"))],
                [KeySpec("sin⁻¹", sup("sin", "-1"), .insert("asin(□)"), help: "Inverse sine"),
                 KeySpec("cos⁻¹", sup("cos", "-1"), .insert("acos(□)"), help: "Inverse cosine"),
                 KeySpec("tan⁻¹", sup("tan", "-1"), .insert("atan(□)"), help: "Inverse tangent")],
                [KeySpec("π", nil, .insert("π")),
                 KeySpec("x^□", sup("x", "□"), .postfix("^(□)"), help: "Power, e.g. sin(x)^2"),
                 KeySpec("√□", nil, .insert("√(□)"), help: "Square root")],
                [KeySpec("angle", Text(angle == .degrees ? "DEG" : "RAD"), .toggleAngle,
                         help: "Switch between degrees and radians"),
                 KeySpec("°", nil, .postfix("°"), help: "Degrees: 30° works in either angle unit"),
                 KeySpec("graph", Text(Image(systemName: "chart.xyaxis.line")), .graph,
                         help: "Graph the expression (⌘G)")],
                sharedBottom,
            ]
        case .calculus:
            return [
                [KeySpec("d/dx", Text("d⁄dx"), .insert("d/dx(□)"), help: "Derivative (symbolic)"),
                 KeySpec("f′(a)", nil, .insert("deriv(□, □)"), help: "Derivative at a point: deriv(f, a)"),
                 KeySpec("∫", sub("∫", "a") + Text("ᵇ").font(.system(size: 11)), .insert("∫(□, □, □)"),
                         help: "Definite integral: ∫(f, a, b)")],
                [KeySpec("lim", nil, .insert("lim(□, □)"), help: "Limit as x → a: lim(f, a)"),
                 KeySpec("Σ", nil, .insert("Σ(□, □, □)"), help: "Sum over x = a…b: Σ(f, a, b)"),
                 KeySpec("∞", nil, .insert("∞"), help: "Infinity, for limits, integrals and sums")],
                [KeySpec("ln", nil, .insert("ln(□)"), help: "Natural log"),
                 KeySpec("e", nil, .insert("e"), help: "Euler's number"),
                 KeySpec("e^□", sup("e", "□"), .insert("e^(□)"), help: "Exponential")],
                [KeySpec("x^□", sup("x", "□"), .postfix("^(□)"), help: "Power"),
                 KeySpec("√□", nil, .insert("√(□)"), help: "Square root"),
                 KeySpec("graph", Text(Image(systemName: "chart.xyaxis.line")), .graph,
                         help: "Graph, with integral shading and tangent lines (⌘G)")],
                sharedBottom,
            ]
        }
    }
}

struct KeypadView: View {
    @ObservedObject var tab: CalcTab
    @EnvironmentObject var model: AppModel
    let palette: Palette
    @State private var flashes: [String: Int] = [:]   // bumped when a key is typed on the keyboard

    var body: some View {
        let rows = Keypad.rows(for: tab.mode, angle: tab.session.angleMode)
        VStack(spacing: 8) {
            ForEach(rows.indices, id: \.self) { r in
                HStack(spacing: 8) {
                    // Keyed by position, not by key: each button stays put and only its label
                    // crossfades. Keyed by id, keys shared between modes slid across the grid
                    // while the rest faded out and back in.
                    ForEach(rows[r].indices, id: \.self) { c in
                        let key = rows[r][c]
                        Button { press(key) } label: {
                            key.label
                                .font(.system(size: 17, weight: key.role == .number ? .regular : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .buttonStyle(PillKeyStyle(role: key.role, palette: palette, highlighted: isHighlighted(key),
                                                  flash: flashes[key.id] ?? 0))
                        .help(key.help)
                        .accessibilityLabel(key.help.isEmpty ? key.id : key.help)
                    }
                }
            }
        }
        .animation(Motion.move, value: tab.mode)
        .modifier(KeyboardFlash(tab: tab) { flashes[$0, default: 0] += 1 })
    }

    private func isHighlighted(_ key: KeySpec) -> Bool {
        key.id == "graph"
    }

    private func press(_ key: KeySpec) {
        guard let field = tab.field else { return }
        switch key.action {
        case .insert(let s): field.insert(s)
        case .postfix(let s): field.insert(s, needsOperand: true, isBinaryOperator: s.hasPrefix("^"))
        case .binary(let s): field.insert(s, isBinaryOperator: true)
        case .backspace: field.deleteBackward()
        case .clear: tab.clear()
        case .submit: tab.submit()
        case .toggleAngle: tab.toggleAngleMode()
        case .graph: model.openGraph()
        }
    }
}

struct PillKeyStyle: ButtonStyle {
    let role: KeyRole
    let palette: Palette
    var highlighted = false
    var flash = 0

    func makeBody(configuration: Configuration) -> some View {
        PillKey(configuration: configuration, role: role, palette: palette, highlighted: highlighted, flash: flash)
    }
}

private struct PillKey: View {
    let configuration: ButtonStyleConfiguration
    let role: KeyRole
    let palette: Palette
    let highlighted: Bool
    let flash: Int
    @State private var hovering = false
    @State private var pointer: CGPoint?

    var body: some View {
        let pressed = configuration.isPressed
        let base: Color = {
            switch role {
            case .function: return palette.functionKey
            case .number: return palette.numberKey
            case .op: return palette.operatorKey
            case .control: return palette.controlKey
            case .accent: return pressed ? palette.accentPressed : palette.accent
            }
        }()
        let foreground: Color = role == .accent ? palette.onAccent : (highlighted ? palette.accent : palette.text)
        return configuration.label
            .foregroundStyle(foreground)
            .background(
                Capsule()
                    .fill(base)
                    // The hover tint fades rather than snapping: while the window animates open for
                    // the docked graph, AppKit re-checks hover each frame and the key under the
                    // pointer (the graph key you just clicked) flickered between states.
                    // Scoped animations touch only the opacity, never the tint's frame, so the
                    // tint can't drift away from its key while the keypad is moving.
                    .overlay(Capsule().fill(palette.keyHover)
                        .animation(Motion.fade) {
                            $0.opacity(role != .accent && (hovering || pressed) ? 1 : 0)
                        })
                    // The press highlight spreads from the pointer (KeyFeedback.swift).
                    .overlay(KeyRipple(pressed: pressed, flash: flash, pointer: pointer,
                                       color: role == .accent ? palette.onAccent.opacity(0.14) : palette.keyHover))
            )
            .contentShape(Capsule())
            // Scoped to the scale: an implicit animation on `pressed` also caught the layout
            // change the press triggers (docking the graph), moving this key ahead of the rest.
            .animation(Motion.tap) { $0.scaleEffect(pressed ? 0.96 : 1) }
            .onContinuousHover { phase in
                if case .active(let p) = phase { hovering = true; pointer = p } else { hovering = false; pointer = nil }
            }
    }
}
