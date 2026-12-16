import Foundation

/// Calculates a selection from another app, for the "Quadra: …" Services.
///
/// It reads the selection the way a person wrote it (thousands separators, a trailing =,
/// currency symbols, 1e-7), calculates it on its own, with no tab, `ans` or variables,
/// and returns text ready to paste, or a short message that's safe to show.
public enum QuickCalc {
    public enum Action: Sendable { case replace, append, copy }

    public struct Options: Sendable {
        /// Use exact forms (1/3, √2) when there is one.
        public var exact = false
        public var angleMode: AngleMode = .radians
        /// The region's decimal separator, "." or ",". The other one groups thousands.
        public var decimal: Character = "."
        public var rates: [String: Double] = [:]

        public init(exact: Bool = false, angleMode: AngleMode = .radians, decimal: Character = ".", rates: [String: Double] = [:]) {
            self.exact = exact
            self.angleMode = angleMode
            self.decimal = decimal
            self.rates = rates
        }
    }

    public struct Failure: Error, Equatable, Sendable {
        public let message: String
        init(_ message: String) { self.message = message }
    }

    public struct Answer: Equatable, Sendable {
        /// The selection as the engine reads it.
        public var expression: String
        /// The answer, ready to paste.
        public var text: String
    }

    static let maxLength = 500
    static let symbols: [Character: String] = ["$": "USD", "€": "EUR", "£": "GBP", "¥": "JPY"]
    static let conversionWords = [" to ", " in ", " as ", " → ", "->"]

    /// The text to put in place of (or beside) the selection, or onto the clipboard.
    public static func output(for selection: String, action: Action, options: Options) -> Result<String, Failure> {
        answer(for: selection, options: options).map { a in
            guard action == .append else { return a.text }
            return "\(withoutTrailingEquals(selection.trimmingCharacters(in: .whitespacesAndNewlines))) = \(a.text)"
        }
    }

    /// The selection, tidied into something Quadra's field reads, without calculating it.
    public static func prepare(_ selection: String, options: Options) -> Result<String, Failure> {
        Result { try normalise(try singleLine(selection), options) }.mapError { $0 as? Failure ?? Failure("Couldn't calculate that") }
    }

    public static func answer(for selection: String, options: Options) -> Result<Answer, Failure> {
        Result { try calculate(selection, options) }.mapError { $0 as? Failure ?? Failure("Couldn't calculate that") }
    }

    // MARK: Reading the selection

    static func singleLine(_ selection: String) throws -> String {
        let text = selection.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count <= maxLength else { throw Failure("That's too long to calculate") }
        let lines = text.split(whereSeparator: \.isNewline).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard lines.count <= 1 else { throw Failure("Select one calculation at a time") }
        let line = withoutTrailingEquals(text)
        guard !line.isEmpty else { throw Failure("Select a calculation first") }
        return line
    }

    static func withoutTrailingEquals(_ s: String) -> String {
        var t = s
        while t.last == "=" || t.last?.isWhitespace == true { t.removeLast() }
        return t
    }

    /// Thousands separators and decimal commas, then scientific notation.
    static func normalise(_ text: String, _ options: Options) throws -> String {
        let group: Character = options.decimal == "," ? "." : ","
        var out = ""
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            guard c.isNumber, i == 0 || !(chars[i - 1].isLetter || chars[i - 1] == "_") else { out.append(c); i += 1; continue }
            // A run of digits and separators, read as one number.
            var j = i
            while j < chars.count, chars[j].isNumber || ((chars[j] == "," || chars[j] == ".") && j + 1 < chars.count && chars[j + 1].isNumber) { j += 1 }
            out += try number(String(chars[i..<j]), group: group, decimal: options.decimal)
            i = j
        }
        return scientific(out)
    }

    /// One number as written ("1,234.5", "1.234,5", "1,5") in the engine's form ("1234.5").
    static func number(_ raw: String, group: Character, decimal: Character) throws -> String {
        var parts = raw.split(separator: decimal, omittingEmptySubsequences: false).map(String.init)
        guard parts.count <= 2 else { throw Failure("Unclear number: \(raw)") }
        let whole = parts[0].split(separator: group, omittingEmptySubsequences: false)
        if whole.count > 1 {
            let grouped = (1...3).contains(whole[0].count) && whole.dropFirst().allSatisfy { $0.count == 3 }
            if !grouped {
                // A lone dot in a comma-decimal region is still a decimal point ("1.5").
                guard group == ".", whole.count == 2, parts.count == 1 else { throw Failure("Unclear number: \(raw)") }
                return raw
            }
            parts[0] = whole.joined()
        }
        if parts.count == 2, parts[1].contains(group) { throw Failure("Unclear number: \(raw)") }
        return parts.joined(separator: ".")
    }

    /// 1e-7 and 2.5E3 as ×10ⁿ. Inside the app the engine reads 1e-7 as 1·e − 7.
    static func scientific(_ s: String) -> String {
        guard let re = try? NSRegularExpression(pattern: #"(?<![A-Za-z_\d.])(\d+(?:\.\d+)?)[eE]([+-]?\d+)(?![A-Za-z\d(.])"#) else { return s }
        return re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "($1*10^($2))")
    }

    // MARK: Calculating

    static func calculate(_ selection: String, _ options: Options) throws -> Answer {
        var text = try normalise(try singleLine(selection), options)
        let isConversion = conversionWords.contains { text.contains($0) }
        let used = Set(text.compactMap { symbols[$0] })
        var symbol: Character?
        if isConversion {
            // "€20" is read as "20 EUR", the order conversions expect; a lone "$" as "USD".
            for (sym, code) in symbols {
                if let re = try? NSRegularExpression(pattern: "\\\(sym)\\s*(\\d+(?:\\.\\d+)?)") {
                    text = re.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1 \(code)")
                }
                text = text.replacingOccurrences(of: String(sym), with: " \(code) ")
            }
            text = text.split(separator: " ").joined(separator: " ")
        } else if !used.isEmpty {
            guard used.count == 1 else { throw Failure("Mixed currencies: add a conversion, e.g. 20 EUR to USD") }
            symbol = text.first { symbols[$0] != nil }
            text.removeAll { symbols[$0] != nil }
        }

        var session = CalcSession(mode: .trigonometry, angleMode: options.angleMode)
        let result: CalcResult
        if isConversion, let converted = Units.evaluate(text, session: &session, rates: options.rates) {
            result = converted
        } else {
            if isConversion, options.rates.isEmpty, mentionsCurrency(text) {
                throw Failure("Exchange rates aren't available offline yet")
            }
            try checkNames(text, options)
            result = Calculator.evaluate(text, session: &session)
        }
        return Answer(expression: text, text: try format(result, symbol: symbol, options))
    }

    static func mentionsCurrency(_ text: String) -> Bool {
        text.split(separator: " ").contains { $0.count == 3 && $0.allSatisfy(\.isUppercase) }
    }

    /// Names with no value outside a tab: `ans`, `x`, words, or units without a conversion.
    static func checkNames(_ text: String, _ options: Options) throws {
        guard case .expression(let node)? = try? Parser.parse(text) else {
            if text.filter(\.isLetter).count * 2 > text.filter({ !$0.isWhitespace }).count { throw Failure("Not a calculation") }
            return   // the engine explains other syntax errors
        }
        let free = node.freeVariables()
        guard !free.isEmpty else { return }
        let words = text.split { !$0.isLetter }.map(String.init)
        if words.contains(where: { $0.count > 1 && Units.find($0, rates: options.rates) != nil && !$0.allSatisfy(\.isUppercase) }) {
            throw Failure("Quadra can convert units (3 kg to lb) but not calculate with them")
        }
        if free.contains("ans") { throw Failure("ans only exists inside a Quadra tab") }
        if free.count == 1, let name = free.first, words.contains(name) { throw Failure("\(name) only exists inside a Quadra tab") }
        throw Failure("Not a calculation")
    }

    static func format(_ r: CalcResult, symbol: Character?, _ options: Options) throws -> String {
        if r.isError { throw Failure(message(for: r.text)) }
        guard r.kind == .value, let v = r.value else { throw Failure("Not a calculation") }
        guard v.re.isFinite, v.im.isFinite else { throw Failure("The answer is too large") }
        guard v.isReal else { throw Failure("The answer is undefined") }
        var text = (options.exact ? r.exactText : nil) ?? r.text
        if options.decimal == "," { text = text.replacingOccurrences(of: ".", with: ",") }
        guard let symbol else { return text }
        return text.hasPrefix("-") ? "-\(symbol)\(text.dropFirst())" : "\(symbol)\(text)"
    }

    /// The engine's message, shortened for a floating message in another app.
    static func message(for engine: String) -> String {
        switch engine {
        case "Division by zero.": return "Can't divide by zero"
        case "The result is undefined.": return "The answer is undefined"
        default:
            let plain = engine.hasSuffix(".") ? String(engine.dropLast()) : engine
            return plain.count <= 60 && !plain.contains("Graph") ? plain : "Couldn't calculate that"
        }
    }
}
