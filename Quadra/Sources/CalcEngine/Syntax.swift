import Foundation

// MARK: - Errors

public struct CalcError: Error, Equatable, CustomStringConvertible, LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
    public var errorDescription: String? { message }
}

// MARK: - AST

public enum BinaryOp: String, Sendable {
    case add = "+", sub = "-", mul = "*", div = "/", pow = "^"
}

public enum PostfixOp: String, Sendable {
    case factorial = "!", percent = "%", degree = "°"
}

public enum Relation: String, Sendable, CaseIterable {
    case eq = "=", ne = "≠", lt = "<", le = "≤", gt = ">", ge = "≥"
}

public indirect enum Node: Equatable, Sendable {
    case number(Double)
    case variable(String)
    case constant(String)          // pi, e, i, inf
    case negate(Node)
    case binary(BinaryOp, Node, Node)
    case postfix(PostfixOp, Node)
    case call(String, [Node])
    case placeholder

    /// All variable names that appear in the tree. `boundBy` functions
    /// (integrals, sums, limits, derivatives) bind `x` inside their first argument.
    public func freeVariables() -> Set<String> {
        switch self {
        case .number, .constant, .placeholder: return []
        case .variable(let v): return [v]
        case .negate(let a), .postfix(_, let a): return a.freeVariables()
        case .binary(_, let a, let b): return a.freeVariables().union(b.freeVariables())
        case .call(let name, let args):
            if Functions.bindsX.contains(name), let first = args.first {
                // In deriv/d/dx the variable stays free (the result is a function of x).
                var vars = first.freeVariables()
                if name != "d/dx" { vars.remove(Functions.boundVariable) }
                for a in args.dropFirst() { vars.formUnion(a.freeVariables()) }
                return vars
            }
            return args.reduce(into: Set<String>()) { $0.formUnion($1.freeVariables()) }
        }
    }

    public var containsPlaceholder: Bool {
        switch self {
        case .placeholder: return true
        case .number, .variable, .constant: return false
        case .negate(let a), .postfix(_, let a): return a.containsPlaceholder
        case .binary(_, let a, let b): return a.containsPlaceholder || b.containsPlaceholder
        case .call(_, let args): return args.contains { $0.containsPlaceholder }
        }
    }

    public func contains(call name: String) -> Bool {
        switch self {
        case .number, .variable, .constant, .placeholder: return false
        case .negate(let a), .postfix(_, let a): return a.contains(call: name)
        case .binary(_, let a, let b): return a.contains(call: name) || b.contains(call: name)
        case .call(let n, let args): return n == name || args.contains { $0.contains(call: name) }
        }
    }

    /// Replace every occurrence of a variable with another node.
    public func substituting(_ name: String, with replacement: Node) -> Node {
        switch self {
        case .variable(let v) where v == name: return replacement
        case .number, .variable, .constant, .placeholder: return self
        case .negate(let a): return .negate(a.substituting(name, with: replacement))
        case .postfix(let op, let a): return .postfix(op, a.substituting(name, with: replacement))
        case .binary(let op, let a, let b):
            return .binary(op, a.substituting(name, with: replacement), b.substituting(name, with: replacement))
        case .call(let n, let args):
            return .call(n, args.map { $0.substituting(name, with: replacement) })
        }
    }
}

/// A parsed line of input: a bare expression or a relation between two expressions.
public enum Statement: Equatable, Sendable {
    case expression(Node)
    case relation(Node, Relation, Node)
}

// MARK: - Function table

public enum Functions {
    public static let boundVariable = "x"

    /// Functions that evaluate their first argument as a function of x.
    public static let bindsX: Set<String> = ["d/dx", "deriv", "∫", "lim", "Σ", "Π"]

    /// Accepted argument counts.
    public static let arity: [String: ClosedRange<Int>] = [
        "sin": 1...1, "cos": 1...1, "tan": 1...1, "sec": 1...1, "csc": 1...1, "cot": 1...1,
        "asin": 1...1, "acos": 1...1, "atan": 1...2, "asec": 1...1, "acsc": 1...1, "acot": 1...1,
        "sinh": 1...1, "cosh": 1...1, "tanh": 1...1,
        "ln": 1...1, "log": 1...2, "exp": 1...1, "sqrt": 1...1, "root": 2...2, "cbrt": 1...1,
        "abs": 1...1, "floor": 1...1, "ceil": 1...1, "round": 1...1, "sign": 1...1,
        "re": 1...1, "im": 1...1, "conj": 1...1, "arg": 1...1,
        "min": 1...32, "max": 1...32, "gcd": 2...2, "lcm": 2...2, "mod": 2...2,
        "nCr": 2...2, "nPr": 2...2,
        "d/dx": 1...1, "deriv": 2...2, "∫": 3...3, "lim": 2...2, "Σ": 3...3, "Π": 3...3,
    ]

    /// Alternate spellings accepted from the keyboard.
    public static let aliases: [String: String] = [
        "arcsin": "asin", "arccos": "acos", "arctan": "atan",
        "integral": "∫", "int": "∫", "sum": "Σ", "prod": "Π", "limit": "lim",
        "abs": "abs", "pi": "pi",
    ]

    public static let constants: Set<String> = ["pi", "e", "i", "inf", "ans"]

    /// Every multi-letter word the lexer recognises, longest first.
    static let words: [String] = {
        var all = Set(arity.keys).union(aliases.keys).union(constants)
        all = all.filter { $0.allSatisfy { $0.isLetter } }
        return all.sorted { $0.count > $1.count }
    }()
}

// MARK: - Lexer

enum Token: Equatable {
    case number(Double)
    case ident(String)
    case op(Character)        // + - * / ^ ! % ° ( ) , |
    case sqrt                 // √
    case relation(Relation)
    case placeholder
    case end
}

struct Lexer {
    static let placeholderChar: Character = "□"

    static func tokenize(_ input: String) throws -> [Token] {
        var tokens: [Token] = []
        let chars = Array(input)
        var i = 0

        func peek(_ offset: Int = 0) -> Character? {
            i + offset < chars.count ? chars[i + offset] : nil
        }

        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace { i += 1; continue }

            // Numbers: 12, 1.5, .5
            if c.isASCII && c.isNumber || (c == "." && (peek(1)?.isNumber ?? false)) {
                var s = ""
                var sawDot = false
                while let d = peek(), (d.isASCII && d.isNumber) || (d == "." && !sawDot) {
                    if d == "." { sawDot = true }
                    s.append(d); i += 1
                }
                guard let v = Double(s) else { throw CalcError("Couldn't read the number “\(s)”.") }
                tokens.append(.number(v))
                continue
            }

            // d/dx
            if c == "d", String(chars[i..<min(i + 4, chars.count)]) == "d/dx" {
                tokens.append(.ident("d/dx")); i += 4; continue
            }

            // Words and single-letter names
            if c.isLetter && c != "π" && c != "θ" {
                var word = ""
                while let d = peek(), d.isLetter, d != "π", d != "θ" { word.append(d); i += 1 }
                tokens.append(contentsOf: splitWord(word))
                // sin⁻¹ style inverse
                if peek() == "⁻", peek(1) == "¹", case .ident(let f)? = tokens.last,
                   ["sin", "cos", "tan", "sec", "csc", "cot"].contains(f) {
                    tokens[tokens.count - 1] = .ident("a" + f)
                    i += 2
                }
                continue
            }

            i += 1
            switch c {
            case "π": tokens.append(.ident("pi"))
            case "θ": tokens.append(.ident("θ"))
            case "∞": tokens.append(.ident("inf"))
            case "∫": tokens.append(.ident("∫"))
            case "Σ", "∑": tokens.append(.ident("Σ"))
            case "Π", "∏": tokens.append(.ident("Π"))
            case "√": tokens.append(.sqrt)
            case "□": tokens.append(.placeholder)
            case "+": tokens.append(.op("+"))
            case "-", "−", "–": tokens.append(.op("-"))
            case "*", "×", "·", "⋅": tokens.append(.op("*"))
            case "/", "÷": tokens.append(.op("/"))
            case "^": tokens.append(.op("^"))
            case "²": tokens.append(.op("^")); tokens.append(.number(2))
            case "³": tokens.append(.op("^")); tokens.append(.number(3))
            case "%": tokens.append(.op("%"))
            case "°": tokens.append(.op("°"))
            case "(", "[", "{": tokens.append(.op("("))
            case ")", "]", "}": tokens.append(.op(")"))
            case ",", ";": tokens.append(.op(","))
            case "|": tokens.append(.op("|"))
            case "≤": tokens.append(.relation(.le))
            case "≥": tokens.append(.relation(.ge))
            case "≠": tokens.append(.relation(.ne))
            case "<":
                if peek() == "=" { i += 1; tokens.append(.relation(.le)) } else { tokens.append(.relation(.lt)) }
            case ">":
                if peek() == "=" { i += 1; tokens.append(.relation(.ge)) } else { tokens.append(.relation(.gt)) }
            case "=":
                if peek() == "=" { i += 1 }
                tokens.append(.relation(.eq))
            case "!":
                if peek() == "=" { i += 1; tokens.append(.relation(.ne)) } else { tokens.append(.op("!")) }
            default:
                throw CalcError("Unexpected character “\(c)”.")
            }
        }
        tokens.append(.end)
        return tokens
    }

    /// Splits a run of letters into known words and single-letter variables,
    /// so "2xsin" → x, sin and "pix" → pi, x.
    static func splitWord(_ word: String) -> [Token] {
        if let alias = Functions.aliases[word] { return [.ident(alias)] }
        if Functions.arity[word] != nil || Functions.constants.contains(word) { return [.ident(word)] }
        var result: [Token] = []
        var rest = Substring(word)
        outer: while !rest.isEmpty {
            for w in Functions.words where rest.hasPrefix(w) {
                // Don't let a single-letter constant (e, i) swallow part of a word.
                result.append(.ident(Functions.aliases[w] ?? w))
                rest = rest.dropFirst(w.count)
                continue outer
            }
            result.append(.ident(String(rest.first!)))
            rest = rest.dropFirst()
        }
        return result
    }
}

// MARK: - Parser

public struct Parser {
    private var tokens: [Token]
    private var pos = 0

    public static func parse(_ input: String) throws -> Statement {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CalcError("Enter an expression.") }
        var p = Parser(tokens: try Lexer.tokenize(trimmed))
        let lhs = try p.parseExpression()
        var statement = Statement.expression(lhs)
        if case .relation(let rel) = p.current {
            p.advance()
            let rhs = try p.parseExpression()
            statement = .relation(lhs, rel, rhs)
        }
        guard p.current == .end else { throw CalcError(p.unexpectedMessage()) }
        return statement
    }

    public static func parseExpression(_ input: String) throws -> Node {
        switch try parse(input) {
        case .expression(let n): return n
        case .relation: throw CalcError("Expected an expression, not an equation.")
        }
    }

    private init(tokens: [Token]) { self.tokens = tokens }

    private var current: Token { tokens[pos] }
    private mutating func advance() { if pos < tokens.count - 1 { pos += 1 } }

    private func unexpectedMessage() -> String {
        switch current {
        case .end: return "The expression ends too early."
        case .op(")"): return "There's an extra “)”."
        case .op(let c): return "Unexpected “\(c)”."
        case .relation(let r): return "Only one “\(r.rawValue)” is allowed."
        case .number(let n): return "Unexpected number \(NumberFormatting.format(n))."
        case .ident(let s): return "Unexpected “\(s)”."
        case .sqrt: return "Unexpected “√”."
        case .placeholder: return "Unexpected “□”."
        }
    }

    private mutating func expect(_ c: Character) throws {
        guard current == .op(c) else {
            if c == ")" { throw CalcError("Missing “)”.") }
            throw CalcError("Expected “\(c)”.")
        }
        advance()
    }

    // expr := term (('+'|'-') term)*
    mutating func parseExpression() throws -> Node {
        var node = try parseTerm()
        while true {
            if current == .op("+") { advance(); node = .binary(.add, node, try parseTerm()) }
            else if current == .op("-") { advance(); node = .binary(.sub, node, try parseTerm()) }
            else { return node }
        }
    }

    // term := unary (('*'|'/'|implicit) unary)*
    mutating func parseTerm() throws -> Node {
        var node = try parseUnary()
        while true {
            if current == .op("*") { advance(); node = .binary(.mul, node, try parseUnary()) }
            else if current == .op("/") { advance(); node = .binary(.div, node, try parseUnary()) }
            else if startsImplicitFactor { node = .binary(.mul, node, try parsePower()) }
            else { return node }
        }
    }

    private var startsImplicitFactor: Bool {
        switch current {
        case .number, .ident, .sqrt, .placeholder: return true
        case .op("("): return true
        default: return false
        }
    }

    // unary := ('-'|'+') unary | power
    mutating func parseUnary() throws -> Node {
        if current == .op("-") { advance(); return .negate(try parseUnary()) }
        if current == .op("+") { advance(); return try parseUnary() }
        return try parsePower()
    }

    // power := postfix ('^' unary)?    (right-associative)
    mutating func parsePower() throws -> Node {
        let base = try parsePostfix()
        if current == .op("^") {
            advance()
            return .binary(.pow, base, try parseUnary())
        }
        return base
    }

    mutating func parsePostfix() throws -> Node {
        var node = try parsePrimary()
        while true {
            switch current {
            case .op("!"): advance(); node = .postfix(.factorial, node)
            case .op("%"): advance(); node = .postfix(.percent, node)
            case .op("°"): advance(); node = .postfix(.degree, node)
            default: return node
            }
        }
    }

    mutating func parsePrimary() throws -> Node {
        switch current {
        case .number(let v):
            advance(); return .number(v)
        case .placeholder:
            advance(); return .placeholder
        case .op("("):
            advance()
            let inner = try parseExpression()
            try expect(")")
            return inner
        case .op("|"):
            advance()
            let inner = try parseExpression()
            try expect("|")
            return .call("abs", [inner])
        case .sqrt:
            advance()
            return .call("sqrt", [try parsePostfix()])
        case .ident(let name):
            advance()
            if Functions.constants.contains(name) {
                return name == "ans" ? .variable("ans") : .constant(name)
            }
            if let range = Functions.arity[name] {
                var args: [Node] = []
                if current == .op("(") {
                    advance()
                    if current != .op(")") {
                        args.append(try parseExpression())
                        while current == .op(",") { advance(); args.append(try parseExpression()) }
                    }
                    try expect(")")
                } else if range.lowerBound == 1 && name != "d/dx" {
                    // "sin x", "ln 2" — applies to the next power-level factor.
                    args = [try parsePower()]
                } else {
                    throw CalcError("“\(name)” needs parentheses.")
                }
                guard range.contains(args.count) else {
                    let want = range.lowerBound == range.upperBound ? "\(range.lowerBound)" : "\(range.lowerBound)–\(range.upperBound)"
                    throw CalcError("“\(name)” takes \(want) argument\(range.upperBound == 1 ? "" : "s").")
                }
                return .call(name, args)
            }
            return .variable(name)
        case .end:
            throw CalcError("The expression ends too early.")
        default:
            throw CalcError(unexpectedMessage())
        }
    }
}
