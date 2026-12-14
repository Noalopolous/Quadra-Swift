import Foundation

/// Numeric solving of one-variable equations and inequalities over a search range.
public enum Solver {

    static func samples(for range: ClosedRange<Double>, wide: Bool) -> [Double] {
        if wide {
            // Fine grid near the origin, coarser farther out. Integer multiples keep 0 exact.
            let inner = (-10_000...10_000).map { Double($0) * 0.001 }
            let outerNeg = (-20_000 ... -201).map { Double($0) * 0.05 }
            let outerPos = (201...20_000).map { Double($0) * 0.05 }
            return outerNeg + inner + outerPos
        }
        let n = 20_000
        let step = (range.upperBound - range.lowerBound) / Double(n)
        return (0...n).map { range.lowerBound + Double($0) * step }
    }

    public static func solve(_ difference: Node, _ rel: Relation, variable: String, session: CalcSession) throws -> CalcResult {
        let ctx = session.context
        let f = Evaluator.realFunction(difference, variable: variable, ctx)
        let range = session.solveRange
        let wide = session.mode != .trigonometry
        let xs = samples(for: range, wide: wide)
        let ys = xs.map(f)
        let rangeNote = wide ? "" : " in [\(NumberFormatting.format(clean(range.lowerBound))), \(NumberFormatting.format(clean(range.upperBound)))]"

        if rel == .eq {
            let roots = findRoots(f, xs, ys)
            guard !roots.isEmpty else {
                return CalcResult(kind: .solution, text: "No real solution\(rangeNote)")
            }
            let shown = roots.prefix(12).map { "\(variable) = \(NumberFormatting.format($0))" }
            var text = shown.joined(separator: ",  ")
            if roots.count > 12 { text += ",  …" }
            let fractions = roots.prefix(6).compactMap { NumberFormatting.fraction($0, tolerance: 1e-9) }
            var detail: String? = fractions.isEmpty ? nil : fractions.joined(separator: ",  ")
            if !wide { detail = [detail, "Solutions\(rangeNote)"].compactMap { $0 }.joined(separator: " · ") }
            let value: Complex? = roots.count == 1 ? Complex(roots[0]) : nil
            return CalcResult(kind: .solution, text: text, detail: detail, value: value)
        }

        // Inequality: find runs of samples where the predicate holds, refine the edges.
        // Runs are found with an exact test; whether an edge point is included uses a tolerance.
        let holds: (Double) -> Bool = { x in test(x, 0) }
        let includes: (Double) -> Bool = { x in test(x, 1e-9) }
        func test(_ x: Double, _ tol: Double) -> Bool {
            let y = f(x)
            guard y.isFinite else { return false }
            switch rel {
            case .lt: return y < -tol
            case .le: return y <= tol
            case .gt: return y > tol
            case .ge: return y >= -tol
            case .ne: return abs(y) > tol
            case .eq: return abs(y) <= tol
            }
        }
        let truth = xs.map(holds)
        var intervals: [(lo: Double, loIn: Bool, hi: Double, hiIn: Bool)] = []
        var i = 0
        while i < xs.count {
            guard truth[i] else { i += 1; continue }
            let start = i
            while i + 1 < xs.count && truth[i + 1] { i += 1 }
            let end = i
            var lo = -Double.infinity, loIn = false
            if start > 0 {
                lo = clean(edge(holds, inside: xs[start], outside: xs[start - 1]))
                loIn = includes(lo)
            } else if !wide {
                lo = xs[start]; loIn = true
            }
            var hi = Double.infinity, hiIn = false
            if end < xs.count - 1 {
                hi = clean(edge(holds, inside: xs[end], outside: xs[end + 1]))
                hiIn = includes(hi)
            } else if !wide {
                hi = xs[end]; hiIn = true
            }
            intervals.append((lo, loIn, hi, hiIn))
            i += 1
        }

        guard !intervals.isEmpty else {
            return CalcResult(kind: .solution, text: "No real solution\(rangeNote)")
        }
        let v = variable
        let parts: [String] = intervals.prefix(8).map { iv in
            let lo = NumberFormatting.format(iv.lo), hi = NumberFormatting.format(iv.hi)
            let lop = iv.loIn ? "≤" : "<", hip = iv.hiIn ? "≤" : "<"
            switch (iv.lo.isInfinite, iv.hi.isInfinite) {
            case (true, true): return "all real \(v)"
            case (true, false): return "\(v) \(hip) \(hi)"
            case (false, true): return "\(v) \(iv.loIn ? "≥" : ">") \(lo)"
            case (false, false):
                if abs(iv.lo - iv.hi) < 1e-9 { return "\(v) = \(lo)" }
                return "\(lo) \(lop) \(v) \(hip) \(hi)"
            }
        }
        var text = parts.joined(separator: "  or  ")
        if intervals.count > 8 { text += "  or …" }
        return CalcResult(kind: .solution, text: text, detail: wide ? nil : "Solutions\(rangeNote)")
    }

    /// Bisection on a boolean predicate between a point where it holds and one where it doesn't.
    static func edge(_ holds: (Double) -> Bool, inside: Double, outside: Double) -> Double {
        var a = inside, b = outside
        for _ in 0..<80 {
            let m = (a + b) / 2
            if m == a || m == b { break }
            if holds(m) { a = m } else { b = m }
        }
        return (a + b) / 2
    }

    static func findRoots(_ f: (Double) -> Double, _ xs: [Double], _ ys: [Double]) -> [Double] {
        var roots: [Double] = []
        func add(_ r: Double) {
            let c = clean(r)
            if !roots.contains(where: { abs($0 - c) <= 1e-7 * max(1, abs(c)) }) { roots.append(c) }
        }
        for k in 0..<xs.count {
            let y = ys[k]
            guard y.isFinite else { continue }
            if y == 0 { add(xs[k]); continue }
            if k + 1 < xs.count, ys[k + 1].isFinite, ys[k + 1] != 0, (y < 0) != (ys[k + 1] < 0) {
                // Sign change: bisect, then reject poles (tan-style jumps).
                var a = xs[k], b = xs[k + 1], fa = y
                for _ in 0..<200 {
                    let m = (a + b) / 2
                    if m == a || m == b { break }
                    let fm = f(m)
                    if !fm.isFinite { break }
                    if (fm < 0) == (fa < 0) { a = m; fa = fm } else { b = m }
                }
                let r = (a + b) / 2
                let fr = abs(f(r))
                if fr <= 1e-6 * max(1, min(abs(y), abs(ys[k + 1]))) { add(r) }
            } else if k > 0, k + 1 < xs.count, ys[k - 1].isFinite, ys[k + 1].isFinite,
                      abs(y) < abs(ys[k - 1]), abs(y) <= abs(ys[k + 1]),
                      (ys[k - 1] < 0) == (y < 0), (ys[k + 1] < 0) == (y < 0) {
                // Local minimum of |f| without a sign change: maybe a double root.
                let m = goldenMinimum({ abs(f($0)) }, xs[k - 1], xs[k + 1])
                if abs(f(m)) < 1e-10 { add(m) }
            }
        }
        return roots.sorted()
    }

    static func goldenMinimum(_ g: (Double) -> Double, _ lo: Double, _ hi: Double) -> Double {
        let phi = (sqrt(5) - 1) / 2
        var a = lo, b = hi
        var c = b - phi * (b - a), d = a + phi * (b - a)
        for _ in 0..<120 {
            if g(c) < g(d) { b = d } else { a = c }
            c = b - phi * (b - a)
            d = a + phi * (b - a)
        }
        return (a + b) / 2
    }

    /// Snap numerical noise: 1.9999999999 → 2, and trim to 10 significant digits.
    static func clean(_ x: Double) -> Double {
        guard x.isFinite else { return x }
        if abs(x - x.rounded()) < 1e-9 { return x.rounded() + 0 }
        let digits = 10 - Int(floor(log10(abs(x))))
        let p = pow(10, Double(max(0, min(digits, 15))))
        return (x * p).rounded() / p
    }
}
