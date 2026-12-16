import Foundation

public enum AngleMode: String, Sendable, Codable, CaseIterable {
    case radians, degrees
}

/// Everything evaluation depends on besides the expression itself.
public struct EvalContext: Sendable {
    public var variables: [String: Complex]
    public var angleMode: AngleMode

    public init(variables: [String: Complex] = [:], angleMode: AngleMode = .radians) {
        self.variables = variables
        self.angleMode = angleMode
    }

    func with(_ name: String, _ value: Complex) -> EvalContext {
        var copy = self
        copy.variables[name] = value
        return copy
    }
}

public enum Evaluator {
    public static func evaluate(_ node: Node, _ ctx: EvalContext) throws -> Complex {
        switch node {
        case .number(let v):
            return Complex(v)
        case .placeholder:
            throw CalcError("Fill in every □ first (Tab jumps between them).")
        case .constant(let name):
            switch name {
            case "pi": return Complex(.pi)
            case "e": return Complex(M_E)
            case "i": return .i
            case "inf": return Complex(.infinity)
            default: throw CalcError("Unknown constant \(name).")
            }
        case .variable(let name):
            if let v = ctx.variables[name] { return v }
            if name == "ans" { throw CalcError("There's no previous answer yet.") }
            throw CalcError("\(name) has no value. Set it with “\(name) = 2”, or solve an equation with =.")
        case .negate(let a):
            return -(try evaluate(a, ctx))
        case .binary(let op, let a, let b):
            let l = try evaluate(a, ctx), r = try evaluate(b, ctx)
            switch op {
            case .add: return l + r
            case .sub: return l - r
            case .mul: return l * r
            case .div:
                if r == .zero { throw CalcError("Division by zero.") }
                return l / r
            case .pow:
                if l == .zero && r.re < 0 && r.im == 0 { throw CalcError("Division by zero.") }
                return Complex.pow(l, r)
            }
        case .postfix(let op, let a):
            let v = try evaluate(a, ctx)
            switch op {
            case .percent: return v / Complex(100)
            case .degree: return ctx.angleMode == .degrees ? v : v * Complex(.pi / 180)
            case .factorial:
                guard let x = v.realValue else { throw CalcError("Factorial needs a real number.") }
                return Complex(try factorial(x))
            }
        case .call(let name, let args):
            return try call(name, args, ctx)
        }
    }

    /// Evaluates a real-valued function of one variable; returns NaN where the
    /// expression is undefined or complex. Used by plotting and numeric methods.
    public static func realFunction(_ node: Node, variable: String = "x", _ ctx: EvalContext) -> (Double) -> Double {
        return { x in
            guard let v = try? evaluate(node, ctx.with(variable, Complex(x))), v.isReal else { return .nan }
            return v.re
        }
    }

    static func factorial(_ x: Double) throws -> Double {
        if x == x.rounded() {
            if x < 0 { throw CalcError("Factorial isn't defined for negative integers.") }
            if x > 170 { return .infinity }
            var r = 1.0
            var k = 2.0
            while k <= x { r *= k; k += 1 }
            return r
        }
        return tgamma(x + 1)
    }

    // MARK: Function calls

    static func real(_ v: Complex, _ fn: String) throws -> Double {
        guard let r = v.realValue else { throw CalcError("\(fn) needs a real number.") }
        return r
    }

    static func call(_ name: String, _ args: [Node], _ ctx: EvalContext) throws -> Complex {
        // Calculus functions get their first argument unevaluated.
        switch name {
        case "±":
            // Only Calculator's propagation reads ±; graphs, solving and calculus would drop the range.
            throw CalcError("± works in calculations, but not yet in graphs, equations or calculus.")
        case "d/dx":
            guard let x = ctx.variables[Functions.boundVariable] else {
                throw CalcError("d/dx needs a value for x here. Use f′(a) = deriv(f, a) for a number.")
            }
            return try Calculus.derivative(args[0], at: x, ctx)
        case "deriv":
            let a = try evaluate(args[1], ctx)
            return try Calculus.derivative(args[0], at: a, ctx)
        case "∫":
            let a = try real(evaluate(args[1], ctx), "∫ bounds")
            let b = try real(evaluate(args[2], ctx), "∫ bounds")
            return try Calculus.integrate(args[0], from: a, to: b, ctx)
        case "lim":
            let a = try real(evaluate(args[1], ctx), "lim")
            return try Calculus.limit(args[0], approaching: a, ctx)
        case "Σ", "Π":
            let a = try real(evaluate(args[1], ctx), name)
            let b = try real(evaluate(args[2], ctx), name)
            return try Calculus.series(args[0], from: a, to: b, product: name == "Π", ctx)
        default: break
        }

        let values = try args.map { try evaluate($0, ctx) }
        let v = values.first ?? .zero
        let toRad: (Complex) -> Complex = { ctx.angleMode == .degrees ? $0 * Complex(.pi / 180) : $0 }
        let fromRad: (Complex) -> Complex = { ctx.angleMode == .degrees ? $0 * Complex(180 / .pi) : $0 }

        switch name {
        case "sin", "cos", "tan", "sec", "csc", "cot":
            if ctx.angleMode == .degrees, let deg = v.realValue, let exact = exactTrig(name, degrees: deg) {
                guard exact.isFinite else { throw CalcError("\(name)(\(NumberFormatting.format(deg))°) is undefined.") }
                return Complex(exact)
            }
            let r = toRad(v)
            // sin(π) is 1.2e-16 in floating point; snap that noise to 0.
            let snap: (Complex) -> Complex = { z in
                Complex(abs(z.re) < 1e-15 ? 0 : z.re, abs(z.im) < 1e-15 ? 0 : z.im)
            }
            let s = snap(Complex.sin(r)), c = snap(Complex.cos(r))
            switch name {
            case "sin": return s
            case "cos": return c
            case "tan":
                if c == .zero { throw CalcError("tan is undefined there.") }
                if s == .zero { return .zero }
                return r.im == 0 ? Complex(Foundation.tan(r.re)) : Complex.tan(r)
            case "sec":
                if c == .zero { throw CalcError("sec is undefined there.") }
                return Complex.one / c
            case "csc":
                if s == .zero { throw CalcError("csc is undefined there.") }
                return Complex.one / s
            default:
                if s == .zero { throw CalcError("cot is undefined there.") }
                return c / s
            }
        case "asin": return fromRad(Complex.asin(v))
        case "acos": return fromRad(Complex.acos(v))
        case "atan":
            if values.count == 2 {
                return fromRad(Complex(atan2(try real(values[0], "atan"), try real(values[1], "atan"))))
            }
            return fromRad(Complex.atan(v))
        case "asec": return fromRad(Complex.acos(Complex.one / v))
        case "acsc": return fromRad(Complex.asin(Complex.one / v))
        case "acot": return fromRad(Complex.atan(Complex.one / v))
        case "sinh": return Complex.sinh(v)
        case "cosh": return Complex.cosh(v)
        case "tanh": return Complex.tanh(v)
        case "ln":
            if v == .zero { throw CalcError("ln(0) is undefined.") }
            return Complex.log(v)
        case "log":
            if values.count == 2 {
                // log(base, x)
                let base = values[0], x = values[1]
                if x == .zero || base == .zero || base == .one { throw CalcError("That logarithm is undefined.") }
                if let b = base.realValue, let xr = x.realValue, b > 0, xr > 0 {
                    return Complex(Foundation.log(xr) / Foundation.log(b))
                }
                return Complex.log(x) / Complex.log(base)
            }
            if v == .zero { throw CalcError("log(0) is undefined.") }
            if let r = v.realValue, r > 0 { return Complex(log10(r)) }
            return Complex.log(v) / Complex(Foundation.log(10))
        case "exp": return Complex.exp(v)
        case "sqrt": return Complex.sqrt(v)
        case "cbrt": return Complex(Foundation.cbrt(try real(v, "cbrt")))
        case "root":
            // root(n, x): the n-th root of x
            let n = values[0], x = values[1]
            if n == .zero { throw CalcError("The 0th root is undefined.") }
            if let nr = n.realValue, let xr = x.realValue, xr < 0, nr == nr.rounded(),
               Int(nr) % 2 != 0 {
                return Complex(-Foundation.pow(-xr, 1 / nr))
            }
            if n == Complex(2) { return Complex.sqrt(x) }
            return Complex.pow(x, Complex.one / n)
        case "abs": return Complex(v.magnitude)
        case "floor": return Complex(Foundation.floor(try real(v, "floor")))
        case "ceil": return Complex(Foundation.ceil(try real(v, "ceil")))
        case "round": return Complex(Foundation.round(try real(v, "round")))
        case "sign":
            let r = try real(v, "sign")
            return Complex(r > 0 ? 1 : (r < 0 ? -1 : 0))
        case "re": return Complex(v.re)
        case "im": return Complex(v.im)
        case "conj": return Complex(v.re, -v.im)
        case "arg": return fromRad(Complex(v.argument))
        case "min", "max":
            let reals = try values.map { try real($0, name) }
            return Complex(name == "min" ? reals.min()! : reals.max()!)
        case "mod":
            let a = try real(values[0], "mod"), b = try real(values[1], "mod")
            if b == 0 { throw CalcError("mod by zero.") }
            let r = a.truncatingRemainder(dividingBy: b)
            return Complex(r != 0 && (r < 0) != (b < 0) ? r + b : r)
        case "gcd", "lcm":
            let a = try integer(values[0], name), b = try integer(values[1], name)
            let g = gcd(abs(a), abs(b))
            if name == "gcd" { return Complex(Double(g)) }
            return Complex(g == 0 ? 0 : Double(abs(a / g * b)))
        case "nCr", "nPr":
            let n = try integer(values[0], name), k = try integer(values[1], name)
            guard n >= 0, k >= 0, k <= n else { throw CalcError("\(name) needs 0 ≤ r ≤ n.") }
            var result = 1.0
            if name == "nPr" {
                for j in 0..<k { result *= Double(n - j) }
            } else {
                let kk = min(k, n - k)
                if kk > 0 { for j in 1...kk { result = result * Double(n - kk + j) / Double(j) } }
                result = result.rounded()
            }
            return Complex(result)
        default:
            throw CalcError("Unknown function \(name).")
        }
    }

    static func integer(_ v: Complex, _ fn: String) throws -> Int {
        guard let r = v.realValue, r == r.rounded(), abs(r) < 1e15 else {
            throw CalcError("\(fn) needs whole numbers.")
        }
        return Int(r)
    }

    static func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? a : gcd(b, a % b) }

    /// Exact values at multiples of 30° and 45° so that sin(30°) = 0.5 and tan(90°) is undefined.
    static func exactTrig(_ name: String, degrees: Double) -> Double? {
        var d = degrees.truncatingRemainder(dividingBy: 360)
        if d < 0 { d += 360 }
        let table: [Double: (Double, Double)] = [
            0: (0, 1), 30: (0.5, 3.0.squareRoot() / 2), 45: (0.5.squareRoot(), 0.5.squareRoot()),
            60: (3.0.squareRoot() / 2, 0.5), 90: (1, 0), 120: (3.0.squareRoot() / 2, -0.5),
            135: (0.5.squareRoot(), -0.5.squareRoot()), 150: (0.5, -3.0.squareRoot() / 2), 180: (0, -1),
            210: (-0.5, -3.0.squareRoot() / 2), 225: (-0.5.squareRoot(), -0.5.squareRoot()),
            240: (-3.0.squareRoot() / 2, -0.5), 270: (-1, 0), 300: (-3.0.squareRoot() / 2, 0.5),
            315: (-0.5.squareRoot(), 0.5.squareRoot()), 330: (-0.5, 3.0.squareRoot() / 2),
        ]
        guard let (s, c) = table[d] else { return nil }
        switch name {
        case "sin": return s
        case "cos": return c
        case "tan": return c == 0 ? .infinity : (s == 0 ? 0 : s / c)
        case "sec": return c == 0 ? .infinity : 1 / c
        case "csc": return s == 0 ? .infinity : 1 / s
        case "cot": return s == 0 ? .infinity : (c == 0 ? 0 : c / s)
        default: return nil
        }
    }
}
