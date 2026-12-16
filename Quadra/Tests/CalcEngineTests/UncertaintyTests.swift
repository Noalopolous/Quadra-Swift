import Testing
@testable import CalcEngine

@Suite("Uncertainty: reading ±")
struct UncertaintyParsingTests {
    func tree(_ s: String) throws -> Node { try Parser.parseExpression(s) }
    func pm(_ a: Node, _ b: Node) -> Node { .call("±", [a, b]) }
    func error(_ s: String) -> String? {
        do { _ = try Parser.parse(s); return nil } catch let e as CalcError { return e.message } catch { return "\(error)" }
    }

    @Test func threeSpellings() throws {
        let expected = pm(.number(12), .number(0.2))
        #expect(try tree("12.0 ± 0.2") == expected)
        #expect(try tree("12.0 +/- 0.2") == expected)
        #expect(try tree("12.0 +- 0.2") == expected)
        #expect(try tree("12±0.2") == expected)
    }

    // Decision D1: "+-" reads as ±, so 5+-3 is 5 ± 3 (it used to be 5 + (−3)).
    @Test func plusMinusIsPlusOrMinus() throws {
        #expect(try tree("5+-3") == pm(.number(5), .number(3)))
        #expect(try tree("5 + -3") == .binary(.add, .number(5), .negate(.number(3))))
    }

    // ± binds tighter than × and ÷, looser than powers and unary minus.
    @Test func precedence() throws {
        #expect(try tree("2*12±0.2") == .binary(.mul, .number(2), pm(.number(12), .number(0.2))))
        #expect(try tree("-12 ± 0.2") == pm(.negate(.number(12)), .number(0.2)))
        #expect(try tree("12 ± 0.2^2") == pm(.number(12), .binary(.pow, .number(0.2), .number(2))))
        #expect(try tree("12±0.2 + 3±0.1") == .binary(.add, pm(.number(12), .number(0.2)), pm(.number(3), .number(0.1))))
        #expect(try tree("(12 ± 0.2)/3") == .binary(.div, pm(.number(12), .number(0.2)), .number(3)))
        #expect(try Parser.parse("x = 12 ± 0.2") == .relation(.variable("x"), .eq, pm(.number(12), .number(0.2))))
    }

    // Decision D2: the percent stays in the tree; propagation reads it as relative (5% of 12).
    @Test func percentUncertainty() throws {
        #expect(try tree("12 ± 5%") == pm(.number(12), .postfix(.percent, .number(5))))
    }

    @Test func clearErrors() {
        #expect(error("12 ± -0.2") == "The ± part can't be negative. Use 12 ± 0.2")
        #expect(error("12,0 ± 0,2") == "Use a dot for decimals: 12.0 ± 0.2")
        #expect(error("1 ± 2 ± 3") == "Use one ± per value, e.g. (1 ± 2) + (0 ± 3).")
        #expect(error("± 3") == "Put a value before ±, e.g. 12 ± 3.")
    }

    // Graphs, solving and calculus use plain evaluation, which refuses ± rather than dropping it.
    @Test func plainEvaluationRefuses() throws {
        let node = try tree("12 ± 0.2")
        #expect(throws: CalcError.self) { try Evaluator.evaluate(node, EvalContext()) }
        #expect(Evaluator.realFunction(try tree("x ± 0.2"), EvalContext())(1).isNaN)
    }

    @Test func latex() {
        #expect(Latex.format("12 ± 0.2") == "12 \\pm 0.2")
        #expect(Latex.format("(12 ± 0.2)*3") == "\\left(12 \\pm 0.2\\right) \\cdot 3")
        #expect(Latex.format("12 ± 5%") == "12 \\pm 5\\%")
    }

    @Test func plainText() throws {
        #expect(Symbolic.format(try tree("(12 ± 0.2)*3")) == "(12 ± 0.2)·3")
        #expect(Symbolic.format(try tree("12 +/- 0.2")) == "12 ± 0.2")
    }

    // Symbolic d/dx can't carry a range either, so it refuses rather than dropping it.
    @Test func derivativeRefuses() {
        var session = CalcSession(mode: .calculus)
        #expect(Calculator.evaluate("d/dx(x ± 0.1)", session: &session).isError)
    }

    // Nothing without ± changes.
    @Test func otherInputsUnchanged() throws {
        #expect(try tree("5+3") == .binary(.add, .number(5), .number(3)))
        #expect(try tree("5/-3") == .binary(.div, .number(5), .negate(.number(3))))
        #expect(try tree("max(1, 2)") == .call("max", [.number(1), .number(2)]))
    }
}

@Suite("Uncertainty: propagation")
struct UncertaintyPropagationTests {
    /// Runs lines in one session (so variables and ans carry over) and returns the last answer's text.
    func calc(_ lines: String..., mode: CalcMode = .algebra, angle: AngleMode = .radians) -> String {
        var session = CalcSession(mode: mode, angleMode: angle)
        var last = CalcResult.error("nothing ran")
        for line in lines { last = Calculator.evaluate(line, session: &session) }
        return last.isError ? "error: \(last.text)" : last.text
    }

    // Hand-worked: σ = √Σ(∂f/∂k · σₖ)², rounded to 2 significant figures, value to the same place.
    @Test func eachOperation() {
        #expect(calc("12.0 ± 0.2") == "12.00 ± 0.20")
        #expect(calc("(12.0±0.2)+(3.0±0.1)") == "15.00 ± 0.22")       // √(0.2² + 0.1²) = 0.2236
        #expect(calc("(12.0±0.2)-(3.0±0.1)") == "9.00 ± 0.22")
        #expect(calc("(12±0.2)*(3±0.1)") == "36.0 ± 1.3")             // 36·√((0.2/12)² + (0.1/3)²) = 1.342
        #expect(calc("(12±0.2)/(3±0.1)") == "4.00 ± 0.15")            // 4·0.03727 = 0.1491
        #expect(calc("(2±0.1)^3") == "8.0 ± 1.2")                     // 3·2²·0.1
        #expect(calc("√(16±0.4)") == "4.000 ± 0.050")                 // 0.4 / (2·4)
        #expect(calc("ln(10±0.5)") == "2.303 ± 0.050")                // 0.5 / 10
        #expect(calc("log(100±5)") == "2.000 ± 0.022")                // 5 / (100·ln 10) = 0.02171
        #expect(calc("exp(1±0.1)") == "2.72 ± 0.27")                  // e·0.1
        #expect(calc("sin(30±1)", mode: .trigonometry, angle: .degrees) == "0.500 ± 0.015")   // cos 30°·π/180
        #expect(calc("sin(0.5±0.01)", mode: .trigonometry) == "0.4794 ± 0.0088")             // cos 0.5·0.01
        #expect(calc("2*12±0.2") == "24.00 ± 0.40")
        #expect(calc("12 ± 5%") == "12.00 ± 0.60")                    // decision D2: 5% of 12
        #expect(calc("123456 ± 1234") == "123500 ± 1200")
    }

    // The same measurement used twice stays correlated; separate measurements are independent.
    @Test func correlation() {
        #expect(calc("x = 12 ± 0.2", "x - x") == "0 ± 0")
        #expect(calc("x = 12 ± 0.2", "x*x") == "144.0 ± 4.8")         // 2·12·0.2
        #expect(calc("(12±0.2)*(12±0.2)") == "144.0 ± 3.4")           // √2·12·0.2 = 3.394
        #expect(calc("x = 12 ± 0.2", "x*2", "ans - 2x") == "0 ± 0")
        #expect(calc("x = 12 ± 0.2", "y = 3 ± 0.1", "x + y - x") == "3.00 ± 0.10")
    }

    @Test func assignmentShowsTheRange() {
        #expect(calc("x = 12 ± 0.2") == "x = 12.00 ± 0.20")
    }

    // A later plain value replaces the range; it isn't carried along silently.
    @Test func plainValuesReplaceRanges() {
        #expect(calc("x = 12 ± 0.2", "x = 5", "x*2") == "10")
        #expect(calc("12 ± 0.2", "3+4", "ans*2") == "14")
    }

    @Test func zeroUncertainty() {
        #expect(calc("12 ± 0") == "12 ± 0")
    }

    @Test func resultsKeepTheirParts() {
        var session = CalcSession()
        let r = Calculator.evaluate("(12±0.2)*(3±0.1)", session: &session)
        #expect(r.kind == .value && r.value == Complex(36))
        #expect(abs((r.uncertainty ?? 0) - 1.3416) < 1e-3)
        #expect(r.exactText == nil)                                    // decision D3
        #expect(r.approximated(places: 0).text == r.text)
    }

    // Paths that can't carry a range refuse instead of dropping it.
    @Test func refusesWhereTheRangeWouldBeLost() {
        #expect(calc("x = 12 ± 0.2", "x > 11").hasPrefix("error:"))
        #expect(calc("x = 2 ± 0.1", "2x = 3").hasPrefix("error:"))
        #expect(calc("(12 ± 0.2)i").hasPrefix("error: ± works with real numbers only"))
        #expect(calc("floor(12 ± 0.2)") == "error: ± doesn't work with floor yet.")
        #expect(calc("max(1, 2 ± 0.1)") == "error: ± doesn't work with max yet.")
        #expect(calc("(5 ± 0.1)!") == "error: ± doesn't work with ! yet.")
        #expect(calc("∫(x ± 0.1, 0, 1)", mode: .calculus) == "error: ± doesn't work with ∫ yet.")
        #expect(calc("floor(12.7) ± 0.2") == "12.00 ± 0.20")      // a plain value inside is fine
        var units = CalcSession()
        #expect(Units.evaluate("12 ± 0.2 km to mi", session: &units)?.text == "± doesn't work with unit conversions yet.")
        var session = CalcSession(mode: .calculus)
        _ = Calculator.evaluate("k = 2 ± 0.1", session: &session)
        #expect(throws: CalcError.self) { try Calculator.graphPlan(for: "k*x", session: session) }
        #expect(throws: CalcError.self) { try Calculator.graphPlan(for: "x ± 0.1", session: session) }
    }

    // Nothing without ± changes.
    @Test func plainResultsUnchanged() {
        #expect(calc("18*24.5") == "441")
        #expect(calc("x = 3", "x^2") == "9")
        #expect(calc("1/3") == "0.333333333333")
    }
}
