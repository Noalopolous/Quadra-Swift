import Foundation

extension GraphAnalysis {
    public struct Asymptote: Equatable, Sendable, Identifiable {
        public enum Kind: Sendable { case vertical, horizontal, oblique }
        public var kind: Kind
        /// Vertical: where the lines sit inside the range asked about.
        public var xs: [Double] = []
        /// Horizontal (slope 0) and slant: y = slope·x + intercept.
        public var slope: Double = 0
        public var intercept: Double = 0
        public var equation: String
        /// "as x → ±∞" style note for horizontal and slant lines.
        public var side: String = ""
        /// The working, one short step per line.
        public var steps: [String]
        public var id: String { equation + side }
    }

    /// Vertical asymptotes inside `range`, plus horizontal or slant ones as x → ±∞, each with its working.
    public static func asymptotes(of node: Node, _ ctx: EvalContext, in range: ClosedRange<Double>) -> [Asymptote] {
        let f = Evaluator.realFunction(node, ctx)
        let num: (Double) -> String = { ctx.angleMode == .degrees ? NumberFormatting.format(rounded($0)) : piText($0) }
        return vertical(node, f, ctx, range, num) + atInfinity(node, f, ctx)
    }

    // MARK: Vertical

    private struct Danger {
        let zeroOf: Node       // where this is 0, f may blow up
        let steps: [String]    // why
        let numerator: Node?   // for a fraction, to tell holes from asymptotes
    }

    private static func dangers(_ n: Node, into out: inout [Danger]) {
        let fmt = Symbolic.format
        switch n {
        case .binary(.div, let top, let bottom):
            out.append(Danger(zeroOf: bottom, steps: ["Set the denominator to 0:  \(fmt(bottom)) = 0"], numerator: top))
        case .binary(.pow, let base, let e):
            if base.freeVariables().contains("x"), let p = try? Evaluator.evaluate(e, EvalContext()), p.isReal, p.re < 0 {
                out.append(Danger(zeroOf: base, steps: ["A negative power divides by the base:  \(fmt(base)) = 0"], numerator: nil))
            }
        case .call(let name, let args) where ["tan", "sec", "cot", "csc"].contains(name) && args.count == 1:
            let u = args[0], usesCos = name == "tan" || name == "sec"
            let ratio = ["tan": "sin(u)/cos(u)", "sec": "1/cos(u)", "cot": "cos(u)/sin(u)", "csc": "1/sin(u)"][name]!
            out.append(Danger(zeroOf: .call(usesCos ? "cos" : "sin", [u]),
                              steps: ["\(name)(u) = \(ratio), undefined where \(usesCos ? "cos" : "sin")(u) = 0",
                                      "Here u = \(fmt(u)), so solve \(usesCos ? "cos" : "sin")(\(fmt(u))) = 0"],
                              numerator: nil))
        case .call(let name, let args) where (name == "ln" || name == "log") && !args.isEmpty:
            out.append(Danger(zeroOf: args[0], steps: ["\(name)(u) → −∞ as u → 0⁺:  \(fmt(args[0])) = 0"], numerator: nil))
        default: break
        }
        switch n {
        case .negate(let a), .postfix(_, let a): dangers(a, into: &out)
        case .binary(_, let a, let b): dangers(a, into: &out); dangers(b, into: &out)
        case .call(let name, let args) where !Functions.bindsX.contains(name): args.forEach { dangers($0, into: &out) }
        default: break
        }
    }

    /// f grows without bound on at least one side of x = r.
    static func isPole(_ f: (Double) -> Double, at r: Double) -> Bool {
        let s = max(1, abs(r))
        for side in [1.0, -1.0] {
            let v = [1e-3, 1e-6, 1e-10].map { abs(f(r + side * s * $0)) }
            if v.allSatisfy(\.isFinite), v[0] < v[1], v[1] < v[2], v[2] > v[0] + 5 { return true }
        }
        return false
    }

    private static func vertical(_ node: Node, _ f: @escaping (Double) -> Double, _ ctx: EvalContext,
                                 _ range: ClosedRange<Double>, _ num: (Double) -> String) -> [Asymptote] {
        var list: [Danger] = []
        dangers(node, into: &list)
        var seen: [Double] = []
        var out: [Asymptote] = []
        let n = 2000, span = range.upperBound - range.lowerBound
        let xs = (0...n).map { range.lowerBound + span * Double($0) / Double(n) }
        for d in list {
            let g = Evaluator.realFunction(d.zeroOf, ctx)
            let roots = Solver.findRoots(g, xs, xs.map(g))
            guard !roots.isEmpty else { continue }
            let poles = roots.filter { r in isPole(f, at: r) && !seen.contains { abs($0 - r) < 1e-7 * max(1, abs(r)) } }
            let holes = roots.filter { r in !isPole(f, at: r) && d.numerator.map { abs(Evaluator.realFunction($0, ctx)(r)) < 1e-9 } == true }
            guard !poles.isEmpty else { continue }
            seen += poles

            let equation = xList(poles, num)
            var steps = d.steps
            steps.append("Solve:  " + xList(roots, num))
            for h in holes { steps.append("x = \(num(h)) also makes the top 0, so it's a hole, not an asymptote") }
            steps.append("Check: f(x) → ±∞ right next to it, so " + equation + (poles.count == 1 ? " is a vertical asymptote" : " are vertical asymptotes"))
            out.append(Asymptote(kind: .vertical, xs: poles, equation: equation, steps: steps))
        }
        return out
    }

    /// "x = 2", "x = −1, 3", or "x = π/2 + kπ" for an evenly spaced run.
    private static func xList(_ xs: [Double], _ num: (Double) -> String) -> String {
        if xs.count >= 3 {
            let gap = xs[1] - xs[0]
            if xs.indices.dropFirst().allSatisfy({ abs(xs[$0] - xs[$0 - 1] - gap) < 1e-6 * max(1, gap) }) {
                var base = xs[0] - gap * (xs[0] / gap).rounded(.down)
                if base > gap / 2 + 1e-9 { base -= gap }
                let g = num(gap)
                let k = g.hasPrefix("π") ? "k" + g : g.hasSuffix("°") ? "k·" + g : "k·" + g
                return abs(base) < 1e-9 ? "x = \(k)" : "x = \(num(base)) + \(k)"
            }
        }
        return "x = " + xs.map(num).joined(separator: ", ")
    }

    // MARK: Horizontal and slant

    private static func isPolynomial(_ n: Node) -> Bool {
        switch n {
        case .number, .constant: return true
        case .variable: return true
        case .negate(let a): return isPolynomial(a)
        case .binary(.add, let a, let b), .binary(.sub, let a, let b), .binary(.mul, let a, let b):
            return isPolynomial(a) && isPolynomial(b)
        case .binary(.pow, let a, .number(let e)): return e >= 0 && e == e.rounded() && isPolynomial(a)
        default: return false
        }
    }

    /// Degree and leading coefficient of a polynomial in x, read off its growth.
    private static func leading(_ p: Node, _ ctx: EvalContext) -> (degree: Int, coefficient: Double)? {
        let g = Evaluator.realFunction(p, ctx)
        let X = 1e4
        let a = g(X), b = g(2 * X)
        guard a.isFinite, b.isFinite else { return nil }
        if abs(a) < 1e-12 { return nil }
        let d = Int((log2(abs(b / a))).rounded())
        guard d >= 0 else { return nil }
        let c = g(1e5) / pow(1e5, Double(d))
        return (d, (c * 1e4).rounded() / 1e4)
    }

    private static func limit(_ f: (Double) -> Double, sign: Double) -> Double? {
        // Powers of ten can share an angle (10⁴°, 10⁶° and 10⁸° are all 280°), so √2·10⁸ checks a wave isn't settling.
        let v = [1e4, 1e6, 1e8, 2.0.squareRoot() * 1e8].map { f(sign * $0) }
        guard v.allSatisfy(\.isFinite), abs(v[2] - v[1]) <= 1e-5 * max(1, abs(v[2])),
              abs(v[3] - v[2]) <= 1e-5 * max(1, abs(v[2])),
              abs(v[1] - v[0]) <= 1e-2 * max(1, abs(v[2])) else { return nil }
        return clean((v[2] * 1e6).rounded() / 1e6)
    }

    private static func slant(_ f: (Double) -> Double, sign: Double) -> (m: Double, b: Double)? {
        let s1 = f(sign * 1e6) / (sign * 1e6), s2 = f(sign * 1e8) / (sign * 1e8)
        guard s1.isFinite, s2.isFinite, abs(s1 - s2) < 1e-5 * max(1, abs(s2)) else { return nil }
        let m = (s2 * 1e5).rounded() / 1e5
        guard m != 0, abs(m) < 1e6 else { return nil }
        let r = 2.0.squareRoot() * 1e7
        let b1 = f(sign * 1e5) - m * sign * 1e5, b2 = f(sign * 1e7) - m * sign * 1e7, b3 = f(sign * r) - m * sign * r
        guard b1.isFinite, b2.isFinite, b3.isFinite, abs(b1 - b2) < 1e-3 * max(1, abs(b2)),
              abs(b3 - b2) < 1e-3 * max(1, abs(b2)) else { return nil }
        return (m, clean((b2 * 1e4).rounded() / 1e4))
    }

    private static func line(_ m: Double, _ b: Double) -> String {
        let f: (Double) -> String = { NumberFormatting.format($0) }
        let mx = m == 0 ? "" : m == 1 ? "x" : m == -1 ? "−x" : "\(f(m))x"
        if mx.isEmpty { return "y = \(f(b))" }
        return b == 0 ? "y = \(mx)" : "y = \(mx) \(b < 0 ? "−" : "+") \(f(abs(b)))"
    }

    private static func atInfinity(_ node: Node, _ f: (Double) -> Double, _ ctx: EvalContext) -> [Asymptote] {
        let fmt: (Double) -> String = { NumberFormatting.format($0) }
        var ratio: (top: (degree: Int, coefficient: Double), bottom: (degree: Int, coefficient: Double))?
        if case .binary(.div, let t, let b) = node, isPolynomial(t), isPolynomial(b),
           let lt = leading(t, ctx), let lb = leading(b, ctx) { ratio = (lt, lb) }

        var out: [Asymptote] = []
        var done: [Double: Bool] = [:]
        for sign in [1.0, -1.0] where done[sign] == nil {
            let other = -sign
            let label = sign > 0 ? "x → ∞" : "x → −∞"
            if let L = limit(f, sign: sign) {
                let both = limit(f, sign: other).map { abs($0 - L) < 1e-9 } ?? false
                if both { done[other] = true }
                let side = both ? "as x → ±∞" : "as \(label)"
                var steps: [String]
                if let r = ratio {
                    steps = ["Compare degrees: top \(r.top.degree), bottom \(r.bottom.degree)"]
                    steps.append(r.top.degree < r.bottom.degree
                        ? "The bottom grows faster, so f(x) → 0"
                        : "Same degree, so divide the leading terms:  \(fmt(r.top.coefficient)) ÷ \(fmt(r.bottom.coefficient)) = \(fmt(L))")
                } else {
                    let x = sign > 0 ? ["10⁴", "10⁸"] : ["−10⁴", "−10⁸"]
                    steps = ["Try big x:  f(\(x[0])) ≈ \(fmt((f(sign * 1e4) * 1e6).rounded() / 1e6)),  f(\(x[1])) ≈ \(fmt(L))",
                             "The values settle, so f(x) → \(fmt(L)) \(side)"]
                }
                steps.append("So y = \(fmt(L)) is a horizontal asymptote \(side)")
                out.append(Asymptote(kind: .horizontal, intercept: L, equation: "y = \(fmt(L))", side: side, steps: steps))
            } else if let (m, b) = slant(f, sign: sign) {
                let both = slant(f, sign: other).map { abs($0.m - m) < 1e-9 && abs($0.b - b) < 1e-6 } ?? false
                if both { done[other] = true }
                let side = both ? "as x → ±∞" : "as \(label)"
                var steps: [String] = []
                if let r = ratio {
                    steps.append("Compare degrees: top \(r.top.degree) is one more than bottom \(r.bottom.degree), so there's a slant asymptote")
                }
                steps.append("Slope:  m = lim f(x)/x = \(fmt(m))")
                steps.append("Intercept:  b = lim (f(x) − \(m == 1 ? "" : fmt(m))x) = \(fmt(b))")
                steps.append("So \(line(m, b)) is a slant asymptote \(side)")
                out.append(Asymptote(kind: .oblique, slope: m, intercept: b, equation: line(m, b), side: side, steps: steps))
            }
        }
        return out
    }
}
