import Foundation

/// Symbolic differentiation, simplification and pretty-printing.
public enum Symbolic {

    // MARK: Differentiation

    public static func differentiate(_ n: Node, _ v: String = "x") throws -> Node {
        func free(_ node: Node) -> Bool { !node.freeVariables().contains(v) }
        func d(_ node: Node) throws -> Node { try differentiate(node, v) }

        switch n {
        case .number, .constant:
            return .number(0)
        case .placeholder:
            throw CalcError("Fill in every □ first.")
        case .variable(let name):
            return .number(name == v ? 1 : 0)
        case .negate(let a):
            return .negate(try d(a))
        case .binary(let op, let a, let b):
            switch op {
            case .add: return .binary(.add, try d(a), try d(b))
            case .sub: return .binary(.sub, try d(a), try d(b))
            case .mul:
                return .binary(.add, .binary(.mul, try d(a), b), .binary(.mul, a, try d(b)))
            case .div:
                return .binary(.div,
                               .binary(.sub, .binary(.mul, try d(a), b), .binary(.mul, a, try d(b))),
                               .binary(.pow, b, .number(2)))
            case .pow:
                if free(b) {
                    // d(u^n) = n·u^(n-1)·u′
                    return .binary(.mul, .binary(.mul, b, .binary(.pow, a, .binary(.sub, b, .number(1)))), try d(a))
                }
                if free(a) {
                    if a == .constant("e") { return .binary(.mul, n, try d(b)) }
                    return .binary(.mul, .binary(.mul, n, .call("ln", [a])), try d(b))
                }
                // d(u^v) = u^v·(v′·ln u + v·u′/u)
                return .binary(.mul, n, .binary(.add,
                                                .binary(.mul, try d(b), .call("ln", [a])),
                                                .binary(.div, .binary(.mul, b, try d(a)), a)))
            }
        case .postfix(let op, let a):
            switch op {
            case .percent: return .binary(.div, try d(a), .number(100))
            case .degree: return .binary(.mul, try d(a), .binary(.div, .constant("pi"), .number(180)))
            case .factorial: throw CalcError("Can't differentiate a factorial symbolically.")
            }
        case .call(let name, let args):
            if name == "d/dx" { return try d(try d(args[0])) }
            if name == "root" {
                return try d(.binary(.pow, args[1], .binary(.div, .number(1), args[0])))
            }
            if name == "log" && args.count == 2 {
                guard free(args[0]) else { throw CalcError("Can't differentiate a variable log base.") }
                let u = args[1]
                return .binary(.div, try d(u), .binary(.mul, u, .call("ln", [args[0]])))
            }
            guard args.count == 1 else { throw CalcError("Can't differentiate \(name) symbolically.") }
            let u = args[0]
            let du = try d(u)
            if du == .number(0) && free(u) { return .number(0) }
            let outer: Node
            switch name {
            case "sin": outer = .call("cos", [u])
            case "cos": outer = .negate(.call("sin", [u]))
            case "tan": outer = .binary(.pow, .call("sec", [u]), .number(2))
            case "sec": outer = .binary(.mul, .call("sec", [u]), .call("tan", [u]))
            case "csc": outer = .negate(.binary(.mul, .call("csc", [u]), .call("cot", [u])))
            case "cot": outer = .negate(.binary(.pow, .call("csc", [u]), .number(2)))
            case "asin": outer = .binary(.div, .number(1), .call("sqrt", [.binary(.sub, .number(1), .binary(.pow, u, .number(2)))]))
            case "acos": outer = .negate(.binary(.div, .number(1), .call("sqrt", [.binary(.sub, .number(1), .binary(.pow, u, .number(2)))])))
            case "atan": outer = .binary(.div, .number(1), .binary(.add, .number(1), .binary(.pow, u, .number(2))))
            case "sinh": outer = .call("cosh", [u])
            case "cosh": outer = .call("sinh", [u])
            case "tanh": outer = .binary(.div, .number(1), .binary(.pow, .call("cosh", [u]), .number(2)))
            case "ln": outer = .binary(.div, .number(1), u)
            case "log": outer = .binary(.div, .number(1), .binary(.mul, u, .call("ln", [.number(10)])))
            case "exp": outer = .call("exp", [u])
            case "sqrt": outer = .binary(.div, .number(1), .binary(.mul, .number(2), .call("sqrt", [u])))
            case "cbrt": outer = .binary(.div, .number(1), .binary(.mul, .number(3), .binary(.pow, .call("cbrt", [u]), .number(2))))
            case "abs": outer = .binary(.div, u, .call("abs", [u]))
            default: throw CalcError("Can't differentiate \(name) symbolically.")
            }
            return .binary(.mul, outer, du)
        }
    }

    // MARK: Simplification

    public static func simplify(_ n: Node) -> Node {
        var current = n
        for _ in 0..<10 {
            let next = step(current)
            if next == current { break }
            current = next
        }
        return current
    }

    static func num(_ n: Node) -> Double? {
        if case .number(let v) = n { return v }
        return nil
    }

    static func step(_ n: Node) -> Node {
        switch n {
        case .number, .variable, .constant, .placeholder:
            return n
        case .negate(let a):
            let s = step(a)
            if let v = num(s) { return .number(-v) }
            if case .negate(let inner) = s { return inner }
            if case .binary(.mul, .number(let c), let r) = s { return .binary(.mul, .number(-c), r) }
            return .negate(s)
        case .binary(.add, _, _), .binary(.sub, _, _):
            return rebuildSum(collectTerms(n, sign: 1))
        case .binary(.mul, _, _):
            return rebuildProduct(n)
        case .binary(.div, let a, let b):
            let l = step(a), r = step(b)
            if let rv = num(r), rv == 1 { return l }
            if let lv = num(l), lv == 0 { return .number(0) }
            if l == r { return .number(1) }
            if let lv = num(l), let rv = num(r), rv != 0, isNice(lv / rv) { return .number(lv / rv) }
            if case .binary(.mul, .number(let c), let rest) = l, let rv = num(r), rv != 0, isNice(c / rv) {
                return c / rv == 1 ? rest : .binary(.mul, .number(c / rv), rest)
            }
            return .binary(.div, l, r)
        case .binary(.pow, let a, let b):
            let base = step(a), e = step(b)
            if let ev = num(e) {
                if ev == 0 { return .number(1) }
                if ev == 1 { return base }
            }
            if let bv = num(base) {
                if bv == 1 { return .number(1) }
                if bv == 0, let ev = num(e), ev > 0 { return .number(0) }
                if let ev = num(e), ev == ev.rounded(), abs(ev) <= 64 {
                    let r = pow(bv, ev)
                    if isNice(r) { return .number(r) }
                }
            }
            if case .binary(.pow, let inner, let e1) = base, let v1 = num(e1), let v2 = num(e) {
                return .binary(.pow, inner, .number(v1 * v2))
            }
            return .binary(.pow, base, e)
        case .postfix(let op, let a):
            return .postfix(op, step(a))
        case .call(let name, let args):
            let s = args.map(step)
            if s.count == 1 {
                let u = s[0]
                switch (name, u) {
                case ("ln", .constant("e")): return .number(1)
                case ("ln", .number(1)), ("sin", .number(0)), ("tan", .number(0)): return .number(0)
                case ("cos", .number(0)), ("exp", .number(0)): return .number(1)
                case ("exp", .number(1)): return .constant("e")
                case ("sqrt", .number(let v)) where v >= 0 && sqrt(v) == sqrt(v).rounded(): return .number(sqrt(v))
                default: break
                }
            }
            return .call(name, s)
        }
    }

    /// Values we're happy to fold into a literal (short decimals).
    static func isNice(_ v: Double) -> Bool {
        guard v.isFinite else { return false }
        let scaled = v * 1e6
        return abs(scaled - scaled.rounded()) < 1e-6 && abs(v) < 1e12
    }

    // Sums: flatten to (coefficient, term) pairs and combine like terms.
    static func collectTerms(_ n: Node, sign: Double) -> [(Double, Node?)] {
        switch n {
        case .binary(.add, let a, let b): return collectTerms(a, sign: sign) + collectTerms(b, sign: sign)
        case .binary(.sub, let a, let b): return collectTerms(a, sign: sign) + collectTerms(b, sign: -sign)
        default:
            let s = step(n)
            switch s {
            case .binary(.add, _, _), .binary(.sub, _, _): return collectTerms(s, sign: sign)
            case .negate(let inner): return collectTerms(inner, sign: -sign)
            case .number(let v): return [(sign * v, nil)]
            case .binary(.mul, .number(let c), let rest): return [(sign * c, rest)]
            default: return [(sign, s)]
            }
        }
    }

    static func rebuildSum(_ terms: [(Double, Node?)]) -> Node {
        var combined: [(Double, Node)] = []
        var constant = 0.0
        for (c, t) in terms {
            guard let t else { constant += c; continue }
            if let idx = combined.firstIndex(where: { $0.1 == t }) {
                combined[idx].0 += c
            } else {
                combined.append((c, t))
            }
        }
        combined.removeAll { $0.0 == 0 }
        var parts = combined.map { (c: $0.0, t: Optional($0.1)) }
        if constant != 0 || parts.isEmpty { parts.append((constant, nil)) }

        func node(_ c: Double, _ t: Node?) -> Node {
            guard let t else { return .number(c) }
            if c == 1 { return t }
            return .binary(.mul, .number(c), t)
        }
        var result: Node
        let first = parts[0]
        if first.c < 0, let t = first.t {
            result = .negate(node(-first.c, t))
        } else {
            result = node(first.c, first.t)
        }
        for p in parts.dropFirst() {
            if p.c < 0 {
                result = .binary(.sub, result, node(-p.c, p.t))
            } else {
                result = .binary(.add, result, node(p.c, p.t))
            }
        }
        return result
    }

    // Products: flatten to coefficient × base^exponent and merge equal bases.
    static func rebuildProduct(_ n: Node) -> Node {
        var coefficient = 1.0
        var factors: [(base: Node, exp: Node)] = []

        func flatten(_ node: Node) {
            switch node {
            case .binary(.mul, let a, let b):
                flatten(a); flatten(b)
            default:
                let s = step(node)
                switch s {
                case .binary(.mul, let a, let b): flatten(a); flatten(b)
                case .number(let v): coefficient *= v
                case .negate(let inner): coefficient *= -1; flatten(inner)
                case .binary(.pow, let base, let e): add(base, e)
                default: add(s, .number(1))
                }
            }
        }
        func add(_ base: Node, _ e: Node) {
            if let idx = factors.firstIndex(where: { $0.base == base }) {
                factors[idx].exp = step(.binary(.add, factors[idx].exp, e))
            } else {
                factors.append((base, e))
            }
        }
        flatten(n)
        if coefficient == 0 { return .number(0) }
        factors.removeAll { num($0.exp) == 0 }

        // Plain variables (and their powers) read best first: 3x·cos(x).
        func rank(_ f: (base: Node, exp: Node)) -> Int {
            if case .variable = f.base { return 0 }
            if case .constant = f.base { return 1 }
            return 2
        }
        let ordered = factors.enumerated().sorted {
            (rank($0.element), $0.offset) < (rank($1.element), $1.offset)
        }.map(\.element)

        let nodes: [Node] = ordered.map { num($0.exp) == 1 ? $0.base : .binary(.pow, $0.base, $0.exp) }
        guard var product = nodes.first else { return .number(coefficient) }
        for f in nodes.dropFirst() { product = .binary(.mul, product, f) }
        if coefficient == 1 { return product }
        if coefficient == -1 { return .negate(product) }
        return .binary(.mul, .number(coefficient), product)
    }

    // MARK: Printing

    public static func format(_ n: Node) -> String {
        render(n).text
    }

    /// Precedence: 1 sum, 2 product, 3 unary minus, 4 power, 5 postfix, 6 atom.
    static func render(_ n: Node) -> (text: String, prec: Int) {
        func wrap(_ child: Node, _ minPrec: Int) -> String {
            let r = render(child)
            return r.prec < minPrec ? "(\(r.text))" : r.text
        }
        switch n {
        case .number(let v):
            return (NumberFormatting.format(v), v < 0 ? 3 : 6)
        case .variable(let name):
            return (name, 6)
        case .constant(let name):
            return ([ "pi": "π", "inf": "∞" ][name] ?? name, 6)
        case .placeholder:
            return ("□", 6)
        case .negate(let a):
            return ("-" + wrap(a, 2), 3)
        case .binary(.add, let a, .negate(let b)):
            return ("\(wrap(a, 1)) - \(wrap(b, 2))", 1)
        case .binary(.add, let a, .number(let v)) where v < 0:
            return ("\(wrap(a, 1)) - \(NumberFormatting.format(-v))", 1)
        case .binary(.add, let a, let b):
            return ("\(wrap(a, 1)) + \(wrap(b, 1))", 1)
        case .binary(.sub, let a, let b):
            return ("\(wrap(a, 1)) - \(wrap(b, 2))", 1)
        case .binary(.mul, let a, let b):
            let l = wrap(a, 2), r = wrap(b, 3)
            if case .number(let v) = a, v >= 0, juxtaposes(b) { return (l + r, 2) }
            return ("\(l)·\(r)", 2)
        case .binary(.div, let a, let b):
            return ("\(wrap(a, 2))/\(wrap(b, 4))", 2)
        case .binary(.pow, let a, let b):
            return ("\(wrap(a, 5))^\(wrap(b, 6))", 4)
        case .postfix(let op, let a):
            return (wrap(a, 6) + op.rawValue, 5)
        case .call("±", let args) where args.count == 2:
            return ("\(wrap(args[0], 2)) ± \(wrap(args[1], 2))", 1)
        case .call(let name, let args):
            return ("\(name)(\(args.map { format($0) }.joined(separator: ", ")))", 6)
        }
    }

    /// Whether "2·x" can be written "2x".
    static func juxtaposes(_ n: Node) -> Bool {
        switch n {
        case .variable, .call: return true
        case .constant(let c): return c == "pi"
        case .binary(.pow, let base, _): return juxtaposes(base)
        case .binary(.mul, let a, _): return juxtaposes(a)
        default: return false
        }
    }
}
