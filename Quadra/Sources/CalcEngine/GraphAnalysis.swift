import Foundation

/// Reads the shape of a periodic graph: period, amplitude, midline and phase shift.
public enum GraphAnalysis {
    public struct Wave: Equatable, Sendable {
        public var period: Double
        public var amplitude: Double?   // nil when the graph is unbounded (tan, sec…)
        public var midline: Double?
        public var phaseShift: Double?  // only for a single trig call with a linear argument, e.g. sin(3x − π/2)
    }

    /// nil when the function isn't periodic (or its period is longer than 8π / 1440°).
    public static func wave(of node: Node, _ ctx: EvalContext) -> Wave? {
        let f = Evaluator.realFunction(node, ctx)
        let unit = ctx.angleMode == .degrees ? 180.0 : Double.pi
        guard let period = period(f, unit: unit) else { return nil }
        var wave = Wave(period: period, amplitude: nil, midline: nil, phaseShift: phaseShift(node, ctx))
        if let (lo, hi) = range(f, over: period) {
            wave.amplitude = clean((hi - lo) / 2)
            wave.midline = clean((hi + lo) / 2)
        }
        return wave
    }

    /// "2π/3", "−π/6", "π"… for multiples of π; degrees get a ° sign; anything else is a decimal.
    public static func piText(_ v: Double, degrees: Bool = false) -> String {
        let minus = v < 0 ? "−" : ""
        if degrees { return minus + NumberFormatting.format(abs(rounded(v))) + "°" }
        if abs(v) < 1e-12 { return "0" }
        let q = abs(v) / .pi
        for d in 1...24 {
            let n = (q * Double(d)).rounded()
            if n > 0, abs(q * Double(d) - n) < 1e-7 * Double(d) {
                return minus + (n == 1 ? "" : "\(Int(n))") + "π" + (d == 1 ? "" : "/\(d)")
            }
        }
        return minus + NumberFormatting.format(abs(rounded(v)))
    }

    /// x values in the range where f and g meet; nil when they're the same curve there.
    public static func intersections(_ f: @escaping (Double) -> Double, _ g: @escaping (Double) -> Double,
                                     in range: ClosedRange<Double>) -> [Double]? {
        let h = { f($0) - g($0) }
        let n = 1000, span = range.upperBound - range.lowerBound
        let xs = (0...n).map { range.lowerBound + span * Double($0) / Double(n) }
        let ys = xs.map(h)
        let finite = ys.filter(\.isFinite)
        if !finite.isEmpty, finite.allSatisfy({ abs($0) < 1e-9 }) { return nil }
        return Solver.findRoots(h, xs, ys)
    }

    /// Local maxima and minima of f inside the range (x, and true for a maximum).
    public static func turningPoints(_ f: (Double) -> Double, in range: ClosedRange<Double>) -> [(x: Double, isMax: Bool)] {
        let n = 800, span = range.upperBound - range.lowerBound
        let xs = (0...n).map { range.lowerBound + span * Double($0) / Double(n) }
        let ys = xs.map(f)
        var out: [(x: Double, isMax: Bool)] = []
        for k in 1..<n {
            let (a, y, b) = (ys[k - 1], ys[k], ys[k + 1])
            guard a.isFinite, y.isFinite, b.isFinite, abs(y) < 1e6 else { continue }
            let isMax = y > a && y >= b, isMin = y < a && y <= b
            guard isMax || isMin else { continue }
            let x = minimize({ isMax ? -f($0) : f($0) }, xs[k - 1], xs[k + 1])
            // A pole (tan) looks like a peak in the samples, but its refined value blows up.
            let fx = f(x)
            guard fx.isFinite, abs(fx - y) <= max(abs(y - a), abs(y - b)) * 2 + 1e-12 else { continue }
            out.append((clean(rounded(x)), isMax))
        }
        return out
    }

    // MARK: Internals

    /// Smallest T > 0 with f(x + T) = f(x): scan for the first dip in the mismatch, then refine it.
    static func period(_ f: (Double) -> Double, unit: Double) -> Double? {
        let xs = (0..<64).map { unit * (-2.3 + 4.7 * Double($0) / 64) }
        let ys = xs.map(f)
        let finite = ys.filter(\.isFinite)
        guard finite.count > 32, let lo = finite.min(), let hi = finite.max(),
              hi - lo > 1e-9 * max(1, abs(hi)) else { return nil }   // constant

        func mismatch(_ t: Double) -> Double {
            var total = 0.0
            for (x, y) in zip(xs, ys) {
                let z = f(x + t)
                switch (y.isFinite, z.isFinite) {
                case (true, true): total += min(1, abs(z - y) / (1 + abs(y) + abs(z)))
                case (false, false): break
                default: total += 1
                }
            }
            return total / Double(xs.count)
        }

        let steps = 4000, h = 8 * unit / Double(steps)
        var prev = mismatch(h), cur = mismatch(2 * h)
        for k in 2..<steps {
            let next = mismatch(Double(k + 1) * h)
            if cur < prev, cur <= next, cur < 0.05 {
                let t = minimize(mismatch, Double(k - 1) * h, Double(k + 1) * h)
                if mismatch(t) < 1e-7 { return snap(t, unit: unit) }
            }
            (prev, cur) = (cur, next)
        }
        return nil
    }

    /// Lowest and highest value over one period; nil if the graph runs off to infinity.
    static func range(_ f: (Double) -> Double, over period: Double) -> (Double, Double)? {
        let n = 720, h = period / Double(n)
        let ys = (0...n).map { f(Double($0) * h) }
        guard ys.allSatisfy({ $0.isFinite && abs($0) < 1e6 }),
              let iMin = ys.indices.min(by: { ys[$0] < ys[$1] }),
              let iMax = ys.indices.max(by: { ys[$0] < ys[$1] }) else { return nil }
        let xMin = minimize(f, Double(iMin) * h - h, Double(iMin) * h + h)
        let xMax = minimize({ -f($0) }, Double(iMax) * h - h, Double(iMax) * h + h)
        return (min(f(xMin), ys[iMin]), max(f(xMax), ys[iMax]))
    }

    /// For a single sin/cos/tan/… whose argument is b·x + c, the shift is −c/b.
    static func phaseShift(_ node: Node, _ ctx: EvalContext) -> Double? {
        var calls: [Node] = []
        collectTrig(node, into: &calls)
        guard calls.count == 1, case .call(_, let args) = calls[0], let arg = args.first else { return nil }
        let g = Evaluator.realFunction(arg, ctx)
        let c = g(0), b = g(1) - c
        guard b.isFinite, c.isFinite, abs(b) > 1e-12,
              [-7.0, 3, 10].allSatisfy({ abs(g($0) - (c + b * $0)) <= 1e-9 * (1 + abs(g($0))) })
        else { return nil }
        return clean(-c / b)
    }

    private static func collectTrig(_ node: Node, into calls: inout [Node]) {
        switch node {
        case .number, .variable, .constant, .placeholder: break
        case .negate(let a), .postfix(_, let a): collectTrig(a, into: &calls)
        case .binary(_, let a, let b): collectTrig(a, into: &calls); collectTrig(b, into: &calls)
        case .call(let name, let args):
            if ["sin", "cos", "tan", "sec", "csc", "cot"].contains(name) { calls.append(node) }
            else { args.forEach { collectTrig($0, into: &calls) } }
        }
    }

    /// Golden-section search for the minimum of g on [a, b].
    private static func minimize(_ g: (Double) -> Double, _ a: Double, _ b: Double) -> Double {
        let r = (sqrt(5) - 1) / 2
        var (a, b) = (a, b)
        for _ in 0..<80 where b - a > 1e-13 * max(1, abs(a)) {
            let c = b - r * (b - a), d = a + r * (b - a)
            if g(c) < g(d) { b = d } else { a = c }
        }
        return (a + b) / 2
    }

    /// Snap to an exact simple fraction of π (or 180°), or of 1, when within rounding error.
    private static func snap(_ t: Double, unit: Double) -> Double {
        for u in [unit, 1] {
            for d in 1...24 {
                let n = (t / u * Double(d)).rounded()
                if n > 0, abs(t / u * Double(d) - n) < 1e-6 { return n / Double(d) * u }
            }
        }
        return t
    }

    static func rounded(_ v: Double) -> Double { (v * 1e9).rounded() / 1e9 }

    static func clean(_ v: Double) -> Double { abs(v) < 1e-9 ? 0 : v }
}
