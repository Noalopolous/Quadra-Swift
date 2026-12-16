import Foundation

// MARK: - Exact forms and rounding

extension NumberFormatting {
    /// An exact form for v when it is a simple rational, rational multiple of π, or rational
    /// square root (0.5235987… → "π/6", 0.7071067… → "√2/2"). Nil for integers and anything else.
    public static func exact(_ z: Complex) -> String? {
        guard z.isReal else { return nil }
        let v = z.re
        guard v.isFinite, v != v.rounded() else { return nil }
        if let f = fraction(v, tolerance: 1e-10) { return f }
        if let (p, q) = ratio(v / .pi, maxDenominator: 100) {
            let k = p == 1 ? "" : p == -1 ? "-" : "\(p)"
            return q == 1 ? "\(k)π" : "\(k)π/\(q)"
        }
        // v = ±√(p/q) = ±√(pq)/q, then pull square factors out of √(pq).
        if let (p, q) = ratio(v * v, maxDenominator: 1000), p > 0, p * q < 1_000_000 {
            var inside = p * q, outside = 1, f = 2
            while f * f <= inside {
                while inside % (f * f) == 0 { inside /= f * f; outside *= f }
                f += 1
            }
            guard inside > 1 else { return nil }   // a perfect square would be rational, caught above
            let g = Evaluator.gcd(outside, q)
            let (a, c) = (outside / g, q / g)
            let sign = v < 0 ? "-" : ""
            let num = a == 1 ? "√\(inside)" : "\(a)√\(inside)"
            return c == 1 ? sign + num : "\(sign)\(num)/\(c)"
        }
        return nil
    }

    /// v as p/q (q ≤ maxDenominator, integers allowed), or nil.
    static func ratio(_ v: Double, maxDenominator: Int) -> (Int, Int)? {
        guard v.isFinite, abs(v) < 1e9 else { return nil }
        if abs(v - v.rounded()) <= 1e-10 * max(1, abs(v)) { return v.rounded() == 0 ? nil : (Int(v.rounded()), 1) }
        guard let f = fraction(v, maxDenominator: maxDenominator, tolerance: 1e-10) else { return nil }
        let parts = f.split(separator: "/").compactMap { Int($0) }
        return parts.count == 2 ? (parts[0], parts[1]) : nil
    }

    /// Rounds to `places` decimals, keeping trailing zeros (3 to the nearest tenth is "3.0").
    /// Negative places round to tens, hundreds, thousands.
    public static func approximate(_ z: Complex, places: Int) -> String {
        func round(_ x: Double) -> Double {
            let m = pow(10, Double(places))
            return (x * m).rounded() / m
        }
        func text(_ x: Double) -> String {
            guard x.isFinite else { return format(x) }
            if abs(x) >= 1e15 { return format(x) }
            let s = String(format: "%.\(max(places, 0))f", round(x))
            return s.hasPrefix("-") && Double(s) == 0 ? String(s.dropFirst()) : s
        }
        if z.isReal { return text(z.re) }
        let re = round(z.re), im = round(z.im)
        if im == 0 { return text(re) }
        let imText = text(abs(im)) + "i"
        if re == 0 { return (im < 0 ? "-" : "") + imText }
        return "\(text(re)) \(im < 0 ? "-" : "+") \(imText)"
    }

    /// "tenth", "hundredth", "whole number", "ten"…
    public static func placeName(_ places: Int) -> String {
        let names = [-3: "thousand", -2: "hundred", -1: "ten", 0: "whole number", 1: "tenth", 2: "hundredth",
                     3: "thousandth", 4: "ten-thousandth", 5: "hundred-thousandth", 6: "millionth"]
        return names[places] ?? "\(places) decimal places"
    }
}

// MARK: - Constants

public struct PhysicalConstant: Identifiable, Sendable {
    public let symbol: String, name: String, insert: String, unit: String
    public var id: String { name }
}

public enum ConstantsLibrary {
    /// `insert` is what goes into the field; it must parse on its own.
    public static let groups: [(title: String, items: [PhysicalConstant])] = [
        ("Maths", [
            .init(symbol: "π", name: "Pi", insert: "π", unit: ""),
            .init(symbol: "e", name: "Euler's number", insert: "e", unit: ""),
            .init(symbol: "φ", name: "Golden ratio", insert: "((1+√5)/2)", unit: ""),
            .init(symbol: "√2", name: "Pythagoras' constant", insert: "√2", unit: ""),
            .init(symbol: "γ", name: "Euler–Mascheroni constant", insert: "0.5772156649015329", unit: ""),
        ]),
        ("Physics", [
            .init(symbol: "c", name: "Speed of light", insert: "299792458", unit: "m/s"),
            .init(symbol: "g", name: "Standard gravity", insert: "9.80665", unit: "m/s²"),
            .init(symbol: "G", name: "Gravitational constant", insert: "(6.6743×10^-11)", unit: "m³/(kg·s²)"),
            .init(symbol: "h", name: "Planck constant", insert: "(6.62607015×10^-34)", unit: "J·s"),
            .init(symbol: "ħ", name: "Reduced Planck constant", insert: "(1.054571817×10^-34)", unit: "J·s"),
            .init(symbol: "e⁻", name: "Elementary charge", insert: "(1.602176634×10^-19)", unit: "C"),
            .init(symbol: "mₑ", name: "Electron mass", insert: "(9.1093837015×10^-31)", unit: "kg"),
            .init(symbol: "mₚ", name: "Proton mass", insert: "(1.67262192369×10^-27)", unit: "kg"),
            .init(symbol: "ε₀", name: "Vacuum permittivity", insert: "(8.8541878128×10^-12)", unit: "F/m"),
            .init(symbol: "μ₀", name: "Vacuum permeability", insert: "(1.25663706212×10^-6)", unit: "N/A²"),
            .init(symbol: "σ", name: "Stefan–Boltzmann constant", insert: "(5.670374419×10^-8)", unit: "W/(m²·K⁴)"),
        ]),
        ("Chemistry", [
            .init(symbol: "Nₐ", name: "Avogadro constant", insert: "(6.02214076×10^23)", unit: "1/mol"),
            .init(symbol: "k_B", name: "Boltzmann constant", insert: "(1.380649×10^-23)", unit: "J/K"),
            .init(symbol: "R", name: "Gas constant", insert: "8.314462618", unit: "J/(mol·K)"),
            .init(symbol: "F", name: "Faraday constant", insert: "96485.33212", unit: "C/mol"),
            .init(symbol: "atm", name: "Standard atmosphere", insert: "101325", unit: "Pa"),
        ]),
    ]
}

// MARK: - Units

public struct UnitDef: Identifiable, Hashable, Sendable {
    public let symbol: String
    public let name: String
    public let category: String
    /// Value of one of this unit in the category's base unit.
    public let factor: Double
    let aliases: [String]
    public var id: String { category + ":" + symbol }
}

public enum Units {
    public static let currencyCategory = "Currency"

    private static func u(_ cat: String, _ symbol: String, _ name: String, _ factor: Double, _ aliases: [String] = []) -> UnitDef {
        UnitDef(symbol: symbol, name: name, category: cat, factor: factor, aliases: aliases)
    }

    public static let all: [UnitDef] = [
        u("Length", "mm", "millimetre", 0.001, ["millimeter"]),
        u("Length", "cm", "centimetre", 0.01, ["centimeter"]),
        u("Length", "m", "metre", 1, ["meter"]),
        u("Length", "km", "kilometre", 1000, ["kilometer"]),
        u("Length", "in", "inch", 0.0254, ["inches", "\""]),
        u("Length", "ft", "foot", 0.3048, ["feet", "'"]),
        u("Length", "yd", "yard", 0.9144),
        u("Length", "mi", "mile", 1609.344),
        u("Length", "nmi", "nautical mile", 1852),
        u("Mass", "mg", "milligram", 1e-6),
        u("Mass", "g", "gram", 0.001),
        u("Mass", "kg", "kilogram", 1, ["kilo"]),
        u("Mass", "t", "tonne", 1000, ["metric ton"]),
        u("Mass", "oz", "ounce", 0.028349523125),
        u("Mass", "lb", "pound", 0.45359237, ["lbs"]),
        u("Mass", "st", "stone", 6.35029318, ["stones"]),
        u("Volume", "mL", "millilitre", 0.001, ["ml", "milliliter"]),
        u("Volume", "L", "litre", 1, ["l", "liter"]),
        u("Volume", "tsp", "teaspoon", 0.00492892159375),
        u("Volume", "tbsp", "tablespoon", 0.01478676478125),
        u("Volume", "fl oz", "fluid ounce", 0.0295735295625, ["floz"]),
        u("Volume", "cup", "cup", 0.2365882365),
        u("Volume", "pt", "pint", 0.473176473),
        u("Volume", "qt", "quart", 0.946352946),
        u("Volume", "gal", "gallon", 3.785411784),
        u("Volume", "m³", "cubic metre", 1000, ["m3", "cubic meter"]),
        u("Area", "cm²", "square centimetre", 1e-4, ["cm2"]),
        u("Area", "m²", "square metre", 1, ["m2", "square meter"]),
        u("Area", "km²", "square kilometre", 1e6, ["km2"]),
        u("Area", "ft²", "square foot", 0.09290304, ["ft2", "square feet"]),
        u("Area", "ha", "hectare", 1e4),
        u("Area", "acre", "acre", 4046.8564224, ["ac"]),
        u("Area", "mi²", "square mile", 2589988.110336, ["mi2"]),
        u("Temperature", "°C", "Celsius", 1, ["c", "celsius", "degc"]),
        u("Temperature", "°F", "Fahrenheit", 1, ["f", "fahrenheit", "degf"]),
        u("Temperature", "K", "kelvin", 1, ["k", "kelvins"]),
        u("Time", "ms", "millisecond", 0.001),
        u("Time", "s", "second", 1, ["sec", "secs"]),
        u("Time", "min", "minute", 60, ["mins"]),
        u("Time", "h", "hour", 3600, ["hr", "hrs"]),
        u("Time", "day", "day", 86400, ["d"]),
        u("Time", "week", "week", 604800, ["wk"]),
        u("Time", "year", "year", 31557600, ["yr", "yrs"]),
        u("Speed", "m/s", "metre per second", 1, ["mps"]),
        u("Speed", "km/h", "kilometre per hour", 1 / 3.6, ["kph", "kmh"]),
        u("Speed", "mph", "mile per hour", 0.44704, ["miles per hour"]),
        u("Speed", "kn", "knot", 1852.0 / 3600, ["knot", "knots"]),
        u("Speed", "ft/s", "foot per second", 0.3048, ["fps"]),
        u("Data", "bit", "bit", 0.125, ["bits"]),
        u("Data", "B", "byte", 1, ["bytes"]),
        u("Data", "KB", "kilobyte", 1e3, ["kilobytes"]),
        u("Data", "MB", "megabyte", 1e6, ["megabytes"]),
        u("Data", "GB", "gigabyte", 1e9, ["gigabytes"]),
        u("Data", "TB", "terabyte", 1e12, ["terabytes"]),
        u("Data", "KiB", "kibibyte", 1024),
        u("Data", "MiB", "mebibyte", 1_048_576),
        u("Data", "GiB", "gibibyte", 1_073_741_824),
        u("Energy", "J", "joule", 1),
        u("Energy", "kJ", "kilojoule", 1000),
        u("Energy", "cal", "calorie", 4.184),
        u("Energy", "kcal", "kilocalorie", 4184, ["calories (food)"]),
        u("Energy", "Wh", "watt-hour", 3600),
        u("Energy", "kWh", "kilowatt-hour", 3.6e6),
        u("Energy", "eV", "electronvolt", 1.602176634e-19),
        u("Pressure", "Pa", "pascal", 1),
        u("Pressure", "kPa", "kilopascal", 1000),
        u("Pressure", "bar", "bar", 1e5),
        u("Pressure", "atm", "atmosphere", 101325),
        u("Pressure", "psi", "pound per square inch", 6894.757293168),
        u("Pressure", "mmHg", "millimetre of mercury", 133.322387415),
    ]

    public static var categories: [String] {
        var seen: [String] = []
        for unit in all where !seen.contains(unit.category) { seen.append(unit.category) }
        return seen + [currencyCategory]
    }

    /// Currency units from a table of rates (units of each currency per one of the base currency).
    public static func currencies(_ rates: [String: Double]) -> [UnitDef] {
        rates.keys.sorted().map { UnitDef(symbol: $0, name: Locale.current.localizedString(forCurrencyCode: $0) ?? $0,
                                          category: currencyCategory, factor: 1 / rates[$0]!, aliases: []) }
    }

    public static func units(in category: String, rates: [String: Double] = [:]) -> [UnitDef] {
        category == currencyCategory ? currencies(rates) : all.filter { $0.category == category }
    }

    /// Finds a unit by symbol, name, plural or alias. Exact case wins so "mB"/"MB" and "K"/"k" can differ.
    public static func find(_ text: String, rates: [String: Double] = [:]) -> UnitDef? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        let pool = all + currencies(rates)
        func keys(_ u: UnitDef) -> [String] {
            [u.symbol, u.name, u.name + "s", u.name.replacingOccurrences(of: "foot", with: "feet")] + u.aliases
        }
        if let hit = pool.first(where: { keys($0).contains(t) }) { return hit }
        let lower = t.lowercased()
        return pool.first { keys($0).map { $0.lowercased() }.contains(lower) }
    }

    public static func convert(_ value: Double, from: UnitDef, to: UnitDef) -> Double? {
        guard from.category == to.category else { return nil }
        if from.category == "Temperature" {
            let kelvin: Double
            switch from.symbol {
            case "°C": kelvin = value + 273.15
            case "°F": kelvin = (value - 32) * 5 / 9 + 273.15
            default: kelvin = value
            }
            switch to.symbol {
            case "°C": return kelvin - 273.15
            case "°F": return (kelvin - 273.15) * 9 / 5 + 32
            default: return kelvin
            }
        }
        return value * from.factor / to.factor
    }

    /// "5 km to mi", "(2+3) ft in m", "100 USD to EUR". Nil when the input isn't a conversion.
    public static func evaluate(_ input: String, session: inout CalcSession, rates: [String: Double] = [:]) -> CalcResult? {
        let text = input.trimmingCharacters(in: .whitespaces)
        for separator in [" to ", " in ", " as ", " → ", "->"] {
            guard let split = text.range(of: separator, options: .backwards) else { continue }
            let lhs = text[..<split.lowerBound].trimmingCharacters(in: .whitespaces)
            let rhs = text[split.upperBound...].trimmingCharacters(in: .whitespaces)
            guard let target = find(rhs, rates: rates) else { continue }
            // The source unit is the longest trailing run of words/symbols on the left that names a unit.
            let words = lhs.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            var found: (UnitDef, String)?
            for take in stride(from: min(3, words.count), through: 1, by: -1) {
                let unitText = words.suffix(take).joined(separator: " ")
                if let unit = find(unitText, rates: rates) {
                    found = (unit, words.dropLast(take).joined(separator: " ")); break
                }
                // "5km": number glued to the unit.
                if take == 1, let last = words.last, let idx = last.firstIndex(where: { !($0.isNumber || $0 == ".") }),
                   idx != last.startIndex, let unit = find(String(last[idx...]), rates: rates) {
                    found = (unit, (words.dropLast() + [String(last[..<idx])]).joined(separator: " ")); break
                }
            }
            guard let (source, amountText) = found else { continue }
            guard source.category == target.category else {
                return .error("Can't convert \(source.category.lowercased()) (\(source.symbol)) to \(target.category.lowercased()) (\(target.symbol)).")
            }
            let amount = Calculator.evaluate(amountText.isEmpty ? "1" : amountText, session: &session)
            if amount.uncertainty != nil { return .error("± doesn't work with unit conversions yet.") }
            guard amount.kind == .value, let v = amount.value?.realValue else {
                return amount.isError ? amount : .error("The amount to convert needs to be a real number.")
            }
            guard let out = convert(v, from: source, to: target) else { return nil }
            session.variables["ans"] = Complex(out)
            session.ranged["ans"] = nil
            return CalcResult(kind: .value, text: "\(NumberFormatting.format(out)) \(target.symbol)",
                              detail: "\(NumberFormatting.format(v)) \(source.symbol) = \(NumberFormatting.format(out)) \(target.symbol)",
                              value: Complex(out), unit: target.symbol)
        }
        return nil
    }
}

// MARK: - LaTeX

public enum Latex {
    /// LaTeX for an input line: an expression or an equation/inequality. Nil if it doesn't parse.
    public static func format(_ input: String) -> String? {
        guard let statement = try? Parser.parse(input) else { return nil }
        switch statement {
        case .expression(let n): return format(n)
        case .relation(let l, let rel, let r):
            let op = [Relation.eq: "=", .ne: "\\neq", .lt: "<", .le: "\\leq", .gt: ">", .ge: "\\geq"][rel]!
            return "\(format(l)) \(op) \(format(r))"
        }
    }

    public static func format(_ n: Node) -> String { render(n).text }

    /// Precedence as in Symbolic.render: 1 sum, 2 product, 3 unary minus, 4 power, 5 postfix, 6 atom.
    static func render(_ n: Node) -> (text: String, prec: Int) {
        func wrap(_ child: Node, _ minPrec: Int) -> String {
            let r = render(child)
            return r.prec < minPrec ? "\\left(\(r.text)\\right)" : r.text
        }
        func paren(_ s: String) -> String { "\\left(\(s)\\right)" }
        switch n {
        case .number(let v):
            let s = NumberFormatting.format(v)
            if let r = s.range(of: "×10^") {
                return ("\(s[..<r.lowerBound]) \\times 10^{\(s[r.upperBound...])}", 2)
            }
            return (s, v < 0 ? 3 : 6)
        case .variable(let name): return (name == "θ" ? "\\theta" : name, 6)
        case .constant(let c): return (["pi": "\\pi", "inf": "\\infty"][c] ?? c, 6)
        case .placeholder: return ("\\square", 6)
        case .negate(let a): return ("-" + wrap(a, 2), 3)
        case .binary(.add, let a, .negate(let b)): return ("\(wrap(a, 1)) - \(wrap(b, 2))", 1)
        case .binary(.add, let a, let b): return ("\(wrap(a, 1)) + \(wrap(b, 1))", 1)
        case .binary(.sub, let a, let b): return ("\(wrap(a, 1)) - \(wrap(b, 2))", 1)
        case .binary(.mul, let a, let b):
            if case .number = a, Symbolic.juxtaposes(b) { return (wrap(a, 2) + wrap(b, 3), 2) }
            return ("\(wrap(a, 2)) \\cdot \(wrap(b, 3))", 2)
        case .binary(.div, let a, let b): return ("\\frac{\(format(a))}{\(format(b))}", 6)
        case .binary(.pow, let a, let b): return ("{\(wrap(a, 5))}^{\(format(b))}", 4)
        case .postfix(.percent, let a): return (wrap(a, 6) + "\\%", 5)
        case .postfix(.degree, let a): return (wrap(a, 6) + "^\\circ", 5)
        case .postfix(let op, let a): return (wrap(a, 6) + op.rawValue, 5)
        case .call(let name, let args):
            let f = args.map(format)
            switch name {
            case "±": return ("\(wrap(args[0], 2)) \\pm \(wrap(args[1], 2))", 1)
            case "sqrt": return ("\\sqrt{\(f[0])}", 6)
            case "cbrt": return ("\\sqrt[3]{\(f[0])}", 6)
            case "root": return ("\\sqrt[\(f[0])]{\(f[1])}", 6)
            case "abs": return ("\\left|\(f[0])\\right|", 6)
            case "log" where args.count == 2: return ("\\log_{\(f[0])}\(paren(f[1]))", 6)
            case "∫": return ("\\int_{\(f[1])}^{\(f[2])} \(f[0]) \\, dx", 1)
            case "Σ", "Π":
                return ("\\\(name == "Σ" ? "sum" : "prod")_{x=\(f[1])}^{\(f[2])} \(wrap(args[0], 2))", 1)
            case "d/dx": return ("\\frac{d}{dx}\(paren(f[0]))", 6)
            case "deriv": return ("\\left.\\frac{d}{dx}\(paren(f[0]))\\right|_{x=\(f[1])}", 6)
            case "lim": return ("\\lim_{x \\to \(f[1])} \(wrap(args[0], 2))", 1)
            case "sin", "cos", "tan", "sec", "csc", "cot", "sinh", "cosh", "tanh", "ln", "log", "exp", "min", "max", "gcd", "arg":
                return ("\\\(name)\(paren(f.joined(separator: ", ")))", 6)
            case "asin", "acos", "atan":
                return ("\\\(name.dropFirst())^{-1}\(paren(f.joined(separator: ", ")))", 6)
            default:
                return ("\\operatorname{\(name)}\(paren(f.joined(separator: ", ")))", 6)
            }
        }
    }
}

// MARK: - Notes

public enum Notes {
    /// Evaluates a notebook top to bottom: each line sees the variables and `ans` from the lines
    /// above. Text after the last ":" is the calculation ("Rent: 1200*12"); lines starting with
    /// // or # are comments; "total" sums the numbers since the last blank line or total.
    /// Lines that aren't maths come back nil and are left as plain text.
    public static func evaluate(_ lines: [String], session base: CalcSession, rates: [String: Double] = [:]) -> [CalcResult?] {
        var session = base
        var running: [Double] = []
        return lines.map { raw in
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { running = []; return nil }
            if line.hasPrefix("//") || line.hasPrefix("#") { return nil }
            if let colon = line.lastIndex(of: ":") { line = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces) }
            if ["total", "sum", "subtotal"].contains(line.lowercased()) {
                let t = running.reduce(0, +)
                running = [t]
                session.variables["ans"] = Complex(t)
                session.ranged["ans"] = nil
                return CalcResult(kind: .value, text: NumberFormatting.format(t), value: Complex(t))
            }
            guard !line.isEmpty else { return nil }
            let r = Units.evaluate(line, session: &session, rates: rates) ?? Calculator.evaluate(line, session: &session)
            guard !r.isError else { return nil }
            if r.kind == .value || r.kind == .assignment, let v = r.value?.realValue { running.append(v) }
            return r
        }
    }
}
