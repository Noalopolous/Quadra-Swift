import Foundation

/// Numeric calculus: derivatives at a point, definite integrals, limits, sums and products.
/// The integration/summation variable is always `x`.
public enum Calculus {
    static let x = Functions.boundVariable

    // MARK: Derivative

    /// f′(a). Uses the symbolic derivative when possible (exact), otherwise a
    /// Richardson-extrapolated central difference.
    public static func derivative(_ f: Node, at a: Complex, _ ctx: EvalContext) throws -> Complex {
        if ctx.angleMode == .radians, let d = try? Symbolic.differentiate(f, x) {
            if let v = try? Evaluator.evaluate(d, ctx.with(x, a)), v.isFinite { return v }
        }
        return try numericDerivative(f, at: a, ctx)
    }

    static func numericDerivative(_ f: Node, at a: Complex, _ ctx: EvalContext) throws -> Complex {
        func value(_ t: Complex) throws -> Complex { try Evaluator.evaluate(f, ctx.with(x, t)) }
        let scale = max(1, a.magnitude)
        var h = 1e-2 * scale
        // Richardson extrapolation table (Ridders' method).
        var table: [[Complex]] = []
        var best = Complex(.nan)
        var bestErr = Double.infinity
        for i in 0..<10 {
            let d = (try value(a + Complex(h)) - (try value(a - Complex(h)))) / Complex(2 * h)
            var row = [d]
            if i == 0 {
                best = d
            } else {
                var factor = 1.0
                for j in 1...i {
                    factor *= 4
                    let prev = table[i - 1][j - 1]
                    row.append((row[j - 1] * Complex(factor) - prev) / Complex(factor - 1))
                    let err = max((row[j] - row[j - 1]).magnitude, (row[j] - prev).magnitude)
                    if err < bestErr { bestErr = err; best = row[j] }
                }
                if (row[i] - table[i - 1][i - 1]).magnitude >= 2 * bestErr { break }
            }
            table.append(row)
            h /= 2
        }
        guard best.isFinite else { throw CalcError("The derivative doesn't exist there.") }
        return best
    }

    // MARK: Integral

    public static func integrate(_ f: Node, from a: Double, to b: Double, _ ctx: EvalContext) throws -> Complex {
        func value(_ t: Double) throws -> Complex { try Evaluator.evaluate(f, ctx.with(x, Complex(t))) }
        if a == b { return .zero }
        if a > b { return -(try integrate(f, from: b, to: a, ctx)) }
        if a.isNaN || b.isNaN { throw CalcError("Integration bounds must be numbers.") }

        // Map infinite ranges onto finite ones.
        let g: (Double) throws -> Complex
        let lo: Double, hi: Double
        switch (a.isInfinite, b.isInfinite) {
        case (false, false):
            g = value; lo = a; hi = b
        case (false, true):
            // x = a + t/(1-t), t ∈ [0,1)
            g = { t in try value(a + t / (1 - t)) * Complex(1 / ((1 - t) * (1 - t))) }
            lo = 0; hi = 1
        case (true, false):
            // x = b - t/(1-t)
            g = { t in try value(b - t / (1 - t)) * Complex(1 / ((1 - t) * (1 - t))) }
            lo = 0; hi = 1
        case (true, true):
            // x = t/(1-t²), t ∈ (-1,1)
            g = { t in
                let d = 1 - t * t
                return try value(t / d) * Complex((1 + t * t) / (d * d))
            }
            lo = -1; hi = 1
        }

        var evaluations = 0
        var diverged = false
        func adapt(_ l: Double, _ r: Double, _ tol: Double, _ depth: Int) throws -> Complex {
            let (k, err) = try gaussKronrod(g, l, r)
            evaluations += 15
            if err <= tol { return k }
            if depth >= 40 || evaluations > 200_000 {
                if err > 1e-4 * max(1, k.magnitude) { diverged = true }
                return k
            }
            let m = (l + r) / 2
            return try adapt(l, m, tol / 2, depth + 1) + (try adapt(m, r, tol / 2, depth + 1))
        }
        let result = try adapt(lo, hi, 1e-11, 0)
        guard result.isFinite, !diverged else { throw CalcError("The integral diverges.") }
        if abs(result.re) > 1e12 { throw CalcError("The integral appears to diverge.") }
        return result
    }

    // Gauss–Kronrod 7/15 nodes and weights (QUADPACK).
    static let xgk: [Double] = [0.991455371120812639206854697526329, 0.949107912342758524526189684047851,
                                0.864864423359769072789712788640926, 0.741531185599394439863864773280788,
                                0.586087235467691130294144845693013, 0.405845151377397166906606412076961,
                                0.207784955007898467600689403773245, 0.0]
    static let wgk: [Double] = [0.022935322010529224963732008058970, 0.063092092629978553290700663189204,
                                0.104790010322250183839876322541518, 0.140653259715525918745189590510238,
                                0.169004726639267902826583426598550, 0.190350578064785409913256402421014,
                                0.204432940075298892414161999234649, 0.209482141084727828012999174891714]
    static let wg: [Double] = [0.129484966168869693270611432679082, 0.279705391489276667901467771423780,
                               0.381830050505118944950369775488975, 0.417959183673469387755102040816327]

    static func gaussKronrod(_ f: (Double) throws -> Complex, _ a: Double, _ b: Double) throws -> (Complex, Double) {
        let c = (a + b) / 2, h = (b - a) / 2
        let fc = try f(c)
        var kronrod = fc * Complex(wgk[7])
        var gauss = fc * Complex(wg[3])
        for j in 0..<7 {
            let dx = h * xgk[j]
            let sum = try f(c - dx) + (try f(c + dx))
            kronrod = kronrod + sum * Complex(wgk[j])
            if j % 2 == 1 { gauss = gauss + sum * Complex(wg[j / 2]) }
        }
        kronrod = kronrod * Complex(h)
        gauss = gauss * Complex(h)
        return (kronrod, (kronrod - gauss).magnitude)
    }

    // MARK: Limit

    public static func limit(_ f: Node, approaching a: Double, _ ctx: EvalContext) throws -> Complex {
        func value(_ t: Double) -> Complex? {
            guard let v = try? Evaluator.evaluate(f, ctx.with(x, Complex(t))), !v.isNaN else { return nil }
            return v
        }

        if a.isInfinite {
            let sign: Double = a > 0 ? 1 : -1
            let samples = (3...9).compactMap { k in value(sign * pow(10, Double(k))) }
            return try settle(samples, description: "as x → \(a > 0 ? "∞" : "-∞")")
        }

        // Two-sided: approach from both sides with shrinking steps.
        let scale = max(1, abs(a))
        let steps = (3...8).map { scale * pow(10, -Double($0)) }
        let left = steps.compactMap { value(a - $0) }
        let right = steps.compactMap { value(a + $0) }
        let l = try? settle(left, description: "from the left")
        let r = try? settle(right, description: "from the right")
        switch (l, r) {
        case let (l?, r?):
            if close(l, r) { return clean(Complex((l.re + r.re) / 2, (l.im + r.im) / 2)) }
            throw CalcError("The limit doesn't exist: left → \(NumberFormatting.format(l)), right → \(NumberFormatting.format(r)).")
        case let (l?, nil): return l
        case let (nil, r?): return r
        default:
            if let v = value(a), v.isFinite { return v }
            throw CalcError("The limit doesn't exist.")
        }
    }

    static func close(_ a: Complex, _ b: Complex) -> Bool {
        if a.re.isInfinite || b.re.isInfinite { return a == b }
        return (a - b).magnitude <= 1e-5 * max(1, a.magnitude, b.magnitude)
    }

    /// Decide where a sequence of samples is heading.
    static func settle(_ samples: [Complex], description: String) throws -> Complex {
        guard samples.count >= 3 else { throw CalcError("Not enough defined points \(description).") }
        let tail = Array(samples.suffix(3))
        // Diverging to ±∞: magnitudes growing fast with a constant sign.
        let mags = tail.map(\.magnitude)
        if mags[2] > 1e6, mags[2] > mags[1] * 5, mags[1] > mags[0] * 5, tail.allSatisfy(\.isReal) {
            let signs = Set(tail.map { $0.re > 0 })
            if signs.count == 1 { return Complex(signs.first! ? .infinity : -.infinity) }
            throw CalcError("The limit doesn't exist \(description).")
        }
        // Shrinking steadily towards zero (e.g. 1/x as x → ∞).
        if mags[2] < 1e-6, mags[1] > mags[2] * 5, mags[0] > mags[1] * 5 { return .zero }
        if tail.contains(where: { !$0.isFinite }) {
            let last = tail[2]
            if last.re.isInfinite { return last }
            throw CalcError("The limit doesn't exist \(description).")
        }
        if close(tail[1], tail[2]) || close(tail[0], tail[2]) { return clean(tail[2]) }
        throw CalcError("The limit doesn't settle \(description).")
    }

    /// Round away numeric noise from limits (e.g. 0.99999999 → 1).
    static func clean(_ v: Complex) -> Complex {
        func r(_ d: Double) -> Double {
            guard d.isFinite, d != 0 else { return d }
            let digits = 7 - Int(Foundation.floor(log10(abs(d))))
            let p = pow(10, Double(digits))
            return (d * p).rounded() / p
        }
        return Complex(r(v.re), r(v.im))
    }

    // MARK: Sums and products

    public static func series(_ f: Node, from a: Double, to b: Double, product: Bool, _ ctx: EvalContext) throws -> Complex {
        let symbol = product ? "Π" : "Σ"
        guard a.isFinite, a == a.rounded(), b == b.rounded() || b.isInfinite else {
            throw CalcError("\(symbol) bounds must be whole numbers.")
        }
        func term(_ k: Double) throws -> Complex { try Evaluator.evaluate(f, ctx.with(x, Complex(k))) }
        if b < a { return product ? .one : .zero }

        if b.isFinite {
            guard b - a < 1_000_000 else { throw CalcError("Too many terms (limit is 1,000,000).") }
            var acc = product ? Complex.one : Complex.zero
            var k = a
            while k <= b {
                acc = product ? acc * (try term(k)) : acc + (try term(k))
                k += 1
            }
            return acc
        }

        if product {
            // Infinite product: iterate until the factors settle at 1.
            var acc = Complex.one
            var k = a
            for n in 0..<1_000_000 {
                let t = try term(k)
                let next = acc * t
                if n > 10, (next - acc).magnitude <= 1e-15 * max(1, next.magnitude) { return next }
                acc = next
                k += 1
            }
            throw CalcError("The product doesn't converge.")
        }

        // Infinite sum: add terms directly, then estimate the tail with ∫ (midpoint rule).
        var acc = Complex.zero
        var k = a
        for _ in 0..<1000 {
            let t = try term(k)
            acc = acc + t
            k += 1
            if t.magnitude <= 1e-17 * max(1, acc.magnitude) && k - a > 20 { return acc }
        }
        if acc.isReal, let tail = try? integrate(f, from: k - 0.5, to: .infinity, ctx), tail.isReal {
            return acc + tail
        }
        // Fallback (e.g. alternating series): brute force, averaging the last two partial sums.
        var previous = acc
        var lastTerm = Complex.zero
        var priorTerm = Complex.zero
        for _ in 0..<1_000_000 {
            priorTerm = lastTerm
            lastTerm = try term(k)
            previous = acc
            acc = acc + lastTerm
            k += 1
            if lastTerm.magnitude <= 1e-15 * max(1, acc.magnitude) { return acc }
        }
        if lastTerm.magnitude < 1e-5, lastTerm.isReal, lastTerm.re * priorTerm.re < 0 {
            return Complex((acc.re + previous.re) / 2, (acc.im + previous.im) / 2)
        }
        throw CalcError("The series doesn't converge.")
    }
}
