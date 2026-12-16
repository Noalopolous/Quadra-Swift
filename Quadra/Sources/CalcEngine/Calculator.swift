import Foundation

public enum CalcMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case algebra, trigonometry, calculus
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .algebra: return "Algebra"
        case .trigonometry: return "Trigonometry"
        case .calculus: return "Calculus"
        }
    }
}

public struct CalcResult: Equatable, Sendable {
    public enum Kind: String, Sendable { case value, symbolic, assignment, truth, solution, info, error }
    public var kind: Kind
    public var text: String
    /// Secondary line, e.g. the fraction form "3/4".
    public var detail: String?
    public var value: Complex?
    /// Unit written after the number, e.g. "km" for a conversion.
    public var unit: String?
    /// Rounded by the approximation button; shown with ≈ instead of =.
    public var isApproximation = false
    /// The ± part of a result worked out from uncertain inputs; nil for ordinary results.
    public var uncertainty: Double?

    public init(kind: Kind, text: String, detail: String? = nil, value: Complex? = nil, unit: String? = nil) {
        self.kind = kind
        self.text = text
        self.detail = detail
        self.value = value
        self.unit = unit
    }

    /// The exact form of a numeric result (π/3, √2/2, 3/4), or nil when there isn't a neater one.
    public var exactText: String? {
        guard kind == .value, !isApproximation, uncertainty == nil, let v = value, let exact = NumberFormatting.exact(v) else { return nil }
        return unit.map { "\(exact) \($0)" } ?? exact
    }

    /// The same result rounded to `places` decimal places (negative: to tens, hundreds…).
    public func approximated(places: Int) -> CalcResult {
        // A ± answer is already rounded to its uncertainty (decision D3).
        guard kind == .value, uncertainty == nil, let v = value else { return self }
        var r = self
        r.text = NumberFormatting.approximate(v, places: places) + (unit.map { " \($0)" } ?? "")
        r.detail = "Rounded to the nearest \(NumberFormatting.placeName(places)) from \(text)"
        r.isApproximation = true
        return r
    }

    public static func error(_ message: String) -> CalcResult { CalcResult(kind: .error, text: message) }
    public var isError: Bool { kind == .error }
}

/// Per-tab state the engine reads and updates: stored variables (including `ans`),
/// the angle unit, and the active mode.
public struct CalcSession: Sendable {
    public var variables: [String: Complex] = [:]
    public var angleMode: AngleMode = .radians
    public var mode: CalcMode = .algebra
    /// Every ± measurement typed in this session, by id.
    public var sources: [Int: UncertaintySource] = [:]
    /// Variables (and ans) whose value carries a range, with their slope to each measurement.
    public var ranged: [String: UncertainValue] = [:]

    public init(mode: CalcMode = .algebra, angleMode: AngleMode = .radians) {
        self.mode = mode
        self.angleMode = angleMode
    }

    /// Degrees only apply in Trigonometry mode; Algebra and Calculus are always radians.
    public var context: EvalContext {
        EvalContext(variables: variables, angleMode: mode == .trigonometry ? angleMode : .radians)
    }

    /// The x-range searched when solving equations.
    public var solveRange: ClosedRange<Double> {
        guard mode == .trigonometry else { return -1000...1000 }
        return context.angleMode == .degrees ? -360...360 : -2 * .pi...2 * .pi
    }
}

public enum Calculator {

    public static func evaluate(_ input: String, session: inout CalcSession) -> CalcResult {
        do {
            let statement = try Parser.parse(input)
            switch statement {
            case .expression(let node):
                return try evaluateExpression(node, session: &session)
            case .relation(let lhs, let rel, let rhs):
                return try evaluateRelation(lhs, rel, rhs, session: &session)
            }
        } catch let e as CalcError {
            return .error(e.message)
        } catch {
            return .error(error.localizedDescription)
        }
    }

    static func checkPlaceholders(_ nodes: Node...) throws {
        if nodes.contains(where: \.containsPlaceholder) {
            throw CalcError("Fill in every □ first (Tab jumps between them).")
        }
    }

    static func unknowns(_ node: Node, _ session: CalcSession) -> Set<String> {
        node.freeVariables().subtracting(session.variables.keys)
    }

    static func evaluateExpression(_ node: Node, session: inout CalcSession) throws -> CalcResult {
        try checkPlaceholders(node)
        let free = unknowns(node, session)

        if node.contains(call: "d/dx") && session.variables[Functions.boundVariable] == nil {
            let expanded = Symbolic.simplify(try expandDerivatives(node))
            return CalcResult(kind: .symbolic, text: Symbolic.format(expanded))
        }
        if !free.isEmpty {
            let names = free.sorted().joined(separator: ", ")
            let hint = session.mode == .algebra ? "solve with =" : "press Graph"
            throw CalcError("\(names) \(free.count == 1 ? "has" : "have") no value. Set it with “\(free.sorted()[0]) = 2”, or \(hint).")
        }

        if Uncertainty.involved(node, session) {
            let (u, sigma) = try Uncertainty.evaluate(node, session: &session)
            session.variables["ans"] = Complex(u.value)
            session.ranged["ans"] = u
            return Uncertainty.result(u, sigma)
        }
        let v = try Evaluator.evaluate(node, session.context)
        if v.isNaN { throw CalcError("The result is undefined.") }
        session.variables["ans"] = v
        session.ranged["ans"] = nil
        var detail: String?
        if v.isReal, let f = NumberFormatting.fraction(v.re) { detail = f }
        return CalcResult(kind: .value, text: NumberFormatting.format(v), detail: detail, value: v)
    }

    /// Replaces every d/dx(f) with its simplified symbolic derivative.
    static func expandDerivatives(_ node: Node) throws -> Node {
        switch node {
        case .call("d/dx", let args):
            return Symbolic.simplify(try Symbolic.differentiate(try expandDerivatives(args[0]), Functions.boundVariable))
        case .call(let name, let args):
            return .call(name, try args.map(expandDerivatives))
        case .negate(let a): return .negate(try expandDerivatives(a))
        case .postfix(let op, let a): return .postfix(op, try expandDerivatives(a))
        case .binary(let op, let a, let b): return .binary(op, try expandDerivatives(a), try expandDerivatives(b))
        default: return node
        }
    }

    static func evaluateRelation(_ lhs: Node, _ rel: Relation, _ rhs: Node, session: inout CalcSession) throws -> CalcResult {
        try checkPlaceholders(lhs, rhs)

        // Assignment: x = 5
        if rel == .eq, case .variable(let name) = lhs, name != "ans",
           !rhs.freeVariables().contains(name), unknowns(rhs, session).isEmpty {
            if Uncertainty.involved(rhs, session) {
                let (u, sigma) = try Uncertainty.evaluate(rhs, session: &session)
                session.variables[name] = Complex(u.value)
                session.ranged[name] = u
                var r = CalcResult(kind: .assignment, text: "\(name) = \(Uncertainty.format(u.value, sigma))", value: Complex(u.value))
                r.uncertainty = sigma
                return r
            }
            let v = try Evaluator.evaluate(rhs, session.context)
            session.variables[name] = v
            session.ranged[name] = nil
            return CalcResult(kind: .assignment, text: "\(name) = \(NumberFormatting.format(v))", value: v)
        }

        if Uncertainty.involved(lhs, session) || Uncertainty.involved(rhs, session) {
            throw CalcError("± doesn't work in equations or comparisons yet.")
        }
        let free = unknowns(lhs, session).union(unknowns(rhs, session))

        // y = f(x) defines a curve.
        if rel == .eq, lhs == .variable("y"), free == ["y", "x"] || free == ["y"] {
            let hint = session.mode == .algebra ? "Switch to Trigonometry or Calculus and press Graph to plot it." : "Press Graph to plot it."
            return CalcResult(kind: .info, text: "y = \(Symbolic.format(rhs))", detail: hint)
        }

        switch free.count {
        case 0:
            let l = try Evaluator.evaluate(lhs, session.context)
            let r = try Evaluator.evaluate(rhs, session.context)
            let truth = try compare(l, rel, r)
            return CalcResult(kind: .truth, text: truth ? "true" : "false",
                              detail: "\(NumberFormatting.format(l)) \(rel.rawValue) \(NumberFormatting.format(r))")
        case 1:
            let variable = free.first!
            let difference = Node.binary(.sub, lhs, rhs)
            return try Solver.solve(difference, rel, variable: variable, session: session)
        default:
            throw CalcError("Too many unknowns (\(free.sorted().joined(separator: ", "))). Assign all but one, e.g. “y = 2”.")
        }
    }

    static func compare(_ l: Complex, _ rel: Relation, _ r: Complex) throws -> Bool {
        let tolerance = 1e-9 * max(1, l.magnitude, r.magnitude)
        switch rel {
        case .eq: return (l - r).magnitude <= tolerance
        case .ne: return (l - r).magnitude > tolerance
        default:
            guard let a = l.realValue, let b = r.realValue else {
                throw CalcError("Complex numbers can't be ordered with \(rel.rawValue).")
            }
            switch rel {
            case .lt: return a < b - tolerance
            case .le: return a <= b + tolerance
            case .gt: return a > b + tolerance
            default: return a >= b - tolerance
            }
        }
    }

    // MARK: Graphing

    public struct Curve: Sendable, Equatable {
        public var label: String
        public var node: Node
    }

    public struct GraphPlan: Sendable {
        public var curves: [Curve]          // first one is the main function
        public var shade: ClosedRange<Double>?
        public var tangentAt: Double?
        public var context: EvalContext     // x is left free
        public var variable: String         // as the user wrote it (x, θ, t…)

        public func function(_ index: Int = 0) -> (Double) -> Double {
            Evaluator.realFunction(curves[index].node, context)
        }
    }

    /// Works out what to draw for an input: y = f(x), both sides of an equation,
    /// ∫(f, a, b) with shading, deriv(f, a) with a tangent, or d/dx(f) alongside f.
    public static func graphPlan(for input: String, session: CalcSession) throws -> GraphPlan {
        let statement = try Parser.parse(input)
        var ctx = session.context

        var nodes: [Node]
        var labels: [String]
        switch statement {
        case .expression(let n):
            nodes = [n]; labels = [""]
        case .relation(.variable("y"), .eq, let rhs):
            nodes = [rhs]; labels = ["y"]
        case .relation(let lhs, .eq, .variable("y")):
            nodes = [lhs]; labels = ["y"]
        case .relation(let lhs, _, let rhs):
            nodes = [lhs, rhs]; labels = ["left", "right"]
        }
        try nodes.forEach { try checkPlaceholders($0) }

        // Pick the variable to put on the x-axis.
        let mentioned = nodes.reduce(into: Set<String>()) { $0.formUnion($1.freeVariables()) }
            .subtracting(["ans", "y"])
        let candidates = mentioned.subtracting(session.variables.keys)
        let variable: String
        if mentioned.contains("x") { variable = "x" }
        else if candidates.count == 1 { variable = candidates.first! }
        else if mentioned.count == 1 { variable = mentioned.first! }
        else { variable = "x" }
        // The axis variable is free to vary; anything else carrying a range can't be drawn yet.
        let ranged = nodes.flatMap { Uncertainty.rangedVariables($0, session).keys }.filter { $0 != variable && $0 != "x" }
        if nodes.contains(where: { $0.contains(call: "±") }) || !ranged.isEmpty {
            throw CalcError("± values can't be graphed yet.")
        }
        if variable != "x" {
            nodes = nodes.map { $0.substituting(variable, with: .variable("x")) }
        }
        ctx.variables.removeValue(forKey: "x")
        ctx.variables.removeValue(forKey: variable)

        var plan = GraphPlan(curves: [], shade: nil, tangentAt: nil, context: ctx, variable: variable)
        let main = nodes[0]
        switch main {
        case .call("∫", let args):
            let a = try Evaluator.real(Evaluator.evaluate(args[1], ctx), "∫ bounds")
            let b = try Evaluator.real(Evaluator.evaluate(args[2], ctx), "∫ bounds")
            plan.curves = [Curve(label: "f(\(variable)) = \(Symbolic.format(args[0]))", node: args[0])]
            if a.isFinite && b.isFinite { plan.shade = min(a, b)...max(a, b) }
        case .call("deriv", let args):
            let a = try Evaluator.real(Evaluator.evaluate(args[1], ctx), "deriv")
            plan.curves = [Curve(label: "f(\(variable)) = \(Symbolic.format(args[0]))", node: args[0])]
            plan.tangentAt = a
        case .call("d/dx", let args):
            plan.curves = [Curve(label: "f(\(variable)) = \(Symbolic.format(args[0]))", node: args[0])]
            if let d = try? Symbolic.simplify(Symbolic.differentiate(expandDerivatives(args[0]))) {
                plan.curves.append(Curve(label: "f′(\(variable)) = \(Symbolic.format(d))", node: d))
            }
        case .call("lim", let args):
            plan.curves = [Curve(label: "f(\(variable)) = \(Symbolic.format(args[0]))", node: args[0])]
        default:
            for (i, n) in nodes.enumerated() {
                let expanded = (try? expandDerivatives(n)) ?? n
                let name = labels[i].isEmpty ? "f(\(variable))" : labels[i]
                plan.curves.append(Curve(label: "\(name) = \(Symbolic.format(expanded))", node: expanded))
            }
        }
        return plan
    }
}
