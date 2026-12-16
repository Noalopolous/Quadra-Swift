import Foundation

/// One measurement typed with ±: its mean and its uncertainty.
public struct UncertaintySource: Equatable, Sendable {
    public var mean: Double
    public var sigma: Double
}

/// A result that depends on ± measurements: its value, and its slope with respect to each
/// measurement (by source id). Keeping the slopes is what makes x − x come out as 0 ± 0.
public struct UncertainValue: Equatable, Sendable {
    public var value: Double
    public var slopes: [Int: Double]
}

/// First-order (linear) error propagation, treating separate ± measurements as independent:
/// σ = √Σ(∂f/∂k · σₖ)². The slopes are found numerically with the ordinary evaluator, so every
/// function and the angle unit behave exactly as they do without ±.
enum Uncertainty {

    /// Whether `node` needs propagation: it contains a ± or uses a variable that holds a range.
    static func involved(_ node: Node, _ session: CalcSession) -> Bool {
        node.contains(call: "±") || !rangedVariables(node, session).isEmpty
    }

    /// The variables in `node` whose stored value still carries a range. A range is only live while
    /// the plain value beside it matches, so a stale entry can never leak into a later answer.
    static func rangedVariables(_ node: Node, _ session: CalcSession) -> [String: UncertainValue] {
        var out: [String: UncertainValue] = [:]
        for name in node.freeVariables() {
            if let u = session.ranged[name], session.variables[name] == Complex(u.value) { out[name] = u }
        }
        return out
    }

    private static func sourceName(_ id: Int) -> String { "§\(id)" }

    /// Functions with a slope wherever they're defined, so linear propagation applies.
    static let smooth: Set<String> = [
        "sin", "cos", "tan", "sec", "csc", "cot", "asin", "acos", "atan", "asec", "acsc", "acot",
        "sinh", "cosh", "tanh", "ln", "log", "exp", "sqrt", "root", "cbrt", "abs",
    ]

    /// Evaluates `node` with propagation. Each ± in it becomes a new source in the session.
    static func evaluate(_ node: Node, session: inout CalcSession) throws -> (value: UncertainValue, sigma: Double) {
        var ctx = session.context
        var sources = session.sources
        var next = (sources.keys.max() ?? 0) + 1
        let ranged = rangedVariables(node, session)
        for id in ranged.values.flatMap(\.slopes.keys) {
            if let s = sources[id] { ctx.variables[sourceName(id)] = Complex(s.mean) }
        }

        // Swap each ± for a source variable at its mean, and each ranged variable for its linear form.
        func lift(_ n: Node) throws -> Node {
            switch n {
            case .call("±", let args) where args.count == 2:
                guard !involved(args[0], session), !involved(args[1], session) else {
                    throw CalcError("A value with ± can't take another ±. Add it instead: (x) + (0 ± 0.1).")
                }
                let mean = try Evaluator.real(Evaluator.evaluate(args[0], ctx), "±")
                var sigma: Double
                if case .postfix(.percent, let p) = args[1] {     // 12 ± 5% is 5% of 12 (decision D2)
                    sigma = abs(mean) * (try Evaluator.real(Evaluator.evaluate(p, ctx), "±")) / 100
                } else {
                    sigma = try Evaluator.real(Evaluator.evaluate(args[1], ctx), "±")
                }
                guard sigma >= 0 else { throw CalcError("The ± part can't be negative.") }
                guard mean.isFinite, sigma.isFinite else { throw CalcError("The ± values need to be finite numbers.") }
                let id = next
                next += 1
                sources[id] = UncertaintySource(mean: mean, sigma: sigma)
                ctx.variables[sourceName(id)] = Complex(mean)
                return .variable(sourceName(id))
            case .variable(let name):
                guard let u = ranged[name] else { return n }
                // value + Σ slopeₖ·(§k − meanₖ): the same first-order picture the range came from.
                return u.slopes.sorted { $0.key < $1.key }.reduce(Node.number(u.value)) { sum, slope in
                    let shift = Node.binary(.sub, .variable(sourceName(slope.key)), .number(sources[slope.key]?.mean ?? 0))
                    return .binary(.add, sum, .binary(.mul, .number(slope.value), shift))
                }
            case .negate(let a): return .negate(try lift(a))
            case .binary(let op, let a, let b): return .binary(op, try lift(a), try lift(b))
            case .postfix(.factorial, let a) where involved(a, session):
                throw CalcError("± doesn't work with ! yet.")
            case .postfix(let op, let a): return .postfix(op, try lift(a))
            case .call(let f, let args):
                // Steps, jumps and calculus have no single slope to propagate; say so rather than guess.
                if !smooth.contains(f), args.contains(where: { involved($0, session) }) {
                    throw CalcError("± doesn't work with \(f) yet.")
                }
                return .call(f, try args.map(lift))
            case .number, .constant, .placeholder: return n
            }
        }

        let lifted = try lift(node)
        func real(_ c: EvalContext) throws -> Double {
            let v = try Evaluator.evaluate(lifted, c)
            if v.isNaN { throw CalcError("The result is undefined.") }
            guard v.isReal else { throw CalcError("± works with real numbers only.") }
            return v.re
        }
        let value = try real(ctx)

        var slopes: [Int: Double] = [:]
        var variance = 0.0
        let ids = lifted.freeVariables().compactMap { $0.hasPrefix("§") ? Int($0.dropFirst()) : nil }
        for id in ids.sorted() {
            guard let s = sources[id], s.sigma > 0 else { continue }
            // Central difference with a step far inside the range, so it measures the tangent.
            let h = s.sigma * 1e-4
            var up = ctx, down = ctx
            up.variables[sourceName(id)] = Complex(s.mean + h)
            down.variables[sourceName(id)] = Complex(s.mean - h)
            guard let fUp = try? real(up), let fDown = try? real(down) else {
                throw CalcError("The ± can't be worked out here: the result isn't defined on both sides of the value.")
            }
            let slope = (fUp - fDown) / (2 * h)
            if slope != 0 { slopes[id] = slope }
            variance += (slope * s.sigma) * (slope * s.sigma)
        }
        session.sources = sources
        return (UncertainValue(value: value, slopes: slopes), variance.squareRoot())
    }

    /// The uncertainty rounded to 2 significant figures, and the value rounded to the same place:
    /// 12 ± 0.2 → "12.00 ± 0.20", 123456 ± 1234 → "123500 ± 1200".
    static func format(_ value: Double, _ sigma: Double) -> String {
        guard sigma > 0, sigma.isFinite else { return "\(NumberFormatting.format(value)) ± 0" }
        var place = Int(floor(log10(sigma))) - 1
        if (sigma / pow(10, Double(place))).rounded() >= 100 { place += 1 }   // 0.0996 rounds up to 0.10
        let unit = pow(10, Double(place))
        func text(_ x: Double) -> String {
            let t = String(format: "%.\(max(0, -place))f", (x / unit).rounded() * unit)
            return t.hasPrefix("-") && Double(t) == 0 ? String(t.dropFirst()) : t   // no "-0.00"
        }
        return "\(text(value)) ± \(text(sigma))"
    }

    /// The answer for a calculation with ±.
    static func result(_ u: UncertainValue, _ sigma: Double) -> CalcResult {
        var r = CalcResult(kind: .value, text: format(u.value, sigma), value: Complex(u.value))
        r.uncertainty = sigma
        return r
    }
}
