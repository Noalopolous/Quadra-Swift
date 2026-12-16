import Foundation

// MARK: - Lexer

enum Token: Equatable {
    case number(Double)
    case ident(String)
    case op(Character)        // + - * / ^ ! % ° ( ) , | ±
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
            case "+":
                // "+/-" and "+-" are typed spellings of ± (decision D1: 5+-3 is 5 ± 3).
                if peek() == "/", peek(1) == "-" { i += 2; tokens.append(.op("±")) }
                else if peek() == "-" { i += 1; tokens.append(.op("±")) }
                else { tokens.append(.op("+")) }
            case "±": tokens.append(.op("±"))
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
