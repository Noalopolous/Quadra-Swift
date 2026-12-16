import Foundation
import Testing
@testable import CalcEngine

// Helpers

func run(_ input: String, mode: CalcMode = .algebra, angle: AngleMode = .radians) -> CalcResult {
    var session = CalcSession(mode: mode, angleMode: angle)
    return Calculator.evaluate(input, session: &session)
}

func value(_ input: String, mode: CalcMode = .algebra, angle: AngleMode = .radians) -> Double? {
    let r = run(input, mode: mode, angle: angle)
    guard r.kind == .value, let v = r.value, v.isReal else { return nil }
    return v.re
}

func approx(_ a: Double?, _ b: Double, tol: Double = 1e-9) -> Bool {
    guard let a else { return false }
    return abs(a - b) <= tol * max(1, abs(b))
}

@Suite("Parsing and arithmetic")
struct ArithmeticTests {
    @Test(arguments: [
        ("1+2*3", 7.0), ("(1+2)*3", 9), ("2^3^2", 512), ("-2^2", -4), ("2^-1", 0.5),
        ("10÷4", 2.5), ("7−10", -3), ("3×4", 12), ("2(3+4)", 14), ("(1+1)(2+2)", 8),
        ("5!", 120), ("0!", 1), ("50%", 0.5), ("|−7|", 7), ("abs(-3)", 3), ("1.5+.5", 2),
        ("√16", 4), ("√(9)+1", 4), ("root(3, 27)", 3), ("root(3, -8)", -2), ("log(100)", 2),
        ("log(2, 8)", 3), ("ln(e)", 1), ("e^0", 1), ("2π", 2 * Double.pi), ("((3)/(4))", 0.75),
        ("mod(-7, 3)", 2), ("gcd(12, 18)", 6), ("lcm(4, 6)", 12), ("nCr(5, 2)", 10), ("nPr(5, 2)", 20),
        ("3²", 9), ("0.1+0.2", 0.3), ("2 3", 6),
    ])
    func evaluates(input: String, expected: Double) {
        #expect(approx(value(input), expected), "\(input)")
    }

    @Test func formatsResults() {
        #expect(run("0.1+0.2").text == "0.3")
        #expect(run("1/3").text == "0.333333333333")
        #expect(run("1/3").detail == "1/3")
        #expect(run("10^20").text == "1×10^20")
        #expect(run("2^0.5").text == "1.41421356237")
        #expect(run("6.62607015*10^-34").text == "6.62607015×10^-34")
    }

    @Test func complexNumbers() {
        #expect(run("√(-4)").text == "2i")
        #expect(run("i^2").text == "-1")
        #expect(run("(1+2i)(3-i)").text == "5 + 5i")
        #expect(run("(1+i)/(1-i)").text == "i")
        #expect(run("3 - 4i").text == "3 - 4i")
        #expect(approx(value("abs(3+4i)"), 5))
        #expect(approx(value("e^(iπ)"), -1))
    }

    @Test(arguments: [
        "1+", "(1+2", "1+2)", "2**3", "sin()", "log(1,2,3)", "#", "1/0", "□+1", "ln(0)", "(-1)!",
    ])
    func reportsErrors(input: String) {
        #expect(run(input).isError, "\(input) should be an error")
    }

    @Test func placeholdersAreRejectedClearly() {
        #expect(run("(□)/(4)").text.contains("□"))
    }

    @Test func ansAndVariables() {
        var s = CalcSession()
        _ = Calculator.evaluate("6*7", session: &s)
        #expect(Calculator.evaluate("ans+1", session: &s).text == "43")
        #expect(Calculator.evaluate("x = 3", session: &s).kind == .assignment)
        #expect(Calculator.evaluate("2x^2", session: &s).text == "18")
        #expect(Calculator.evaluate("x = x + 1", session: &s).text != "x = 4") // x appears on both sides → solved, not assigned
        #expect(Calculator.evaluate("y = 2", session: &s).text == "y = 2")
        #expect(Calculator.evaluate("xy", session: &s).text == "6")
    }

    @Test func implicitMultiplicationWithWords() {
        var s = CalcSession()
        _ = Calculator.evaluate("x = 2", session: &s)
        #expect(Calculator.evaluate("xsin(0)+3x", session: &s).text == "6")
        #expect(Calculator.evaluate("2pix/x", session: &s).text == NumberFormatting.format(2 * Double.pi))
    }
}

@Suite("Relations and solving")
struct SolverTests {
    @Test func truthValues() {
        #expect(run("2+2 = 4").text == "true")
        #expect(run("3 < 2").text == "false")
        #expect(run("3 ≥ 3").text == "true")
        #expect(run("0.1+0.2 = 0.3").text == "true")
    }

    @Test func linearAndQuadratic() {
        #expect(run("2x + 3 = 7").text == "x = 2")
        #expect(run("x^2 = 4").text == "x = -2,  x = 2")
        #expect(run("x^2 - 2x + 1 = 0").text == "x = 1")        // double root
        #expect(run("x^2 = -1").text.hasPrefix("No real solution"))
        #expect(run("3x = 2").detail == "2/3")
    }

    @Test func otherUnknownNames() {
        #expect(run("2y = 10").text == "y = 5")
    }

    @Test func inequalities() {
        #expect(run("x^2 < 4").text == "-2 < x < 2")
        #expect(run("x^2 ≥ 4").text == "x ≤ -2  or  x ≥ 2")
        #expect(run("2x + 1 > 5").text == "x > 2")
        #expect(run("x^2 + 1 > 0").text == "all real x")
        #expect(run("x^2 ≤ 0").text == "x = 0")
        #expect(run("√x ≥ 1").text == "x ≥ 1")
    }

    @Test func trigEquationsInDegrees() {
        let r = run("sin(x) = 0.5", mode: .trigonometry, angle: .degrees)
        #expect(r.text.contains("x = 30"))
        #expect(r.text.contains("x = 150"))
    }

    @Test func tanPolesAreNotRoots() {
        let r = run("tan(x) = 0", mode: .trigonometry, angle: .radians)
        #expect(!r.text.contains("1.5707"))
        #expect(r.text.contains("x = 0"))
    }

    @Test func tooManyUnknowns() {
        #expect(run("x + z = 1").isError)
    }

    @Test func curveDefinition() {
        #expect(run("y = x^2").kind == .info)
    }
}

@Suite("Trigonometry")
struct TrigTests {
    @Test func degreesAreExactAtSpecialAngles() {
        #expect(run("sin(30)", mode: .trigonometry, angle: .degrees).text == "0.5")
        #expect(run("cos(60)", mode: .trigonometry, angle: .degrees).text == "0.5")
        #expect(run("tan(45)", mode: .trigonometry, angle: .degrees).text == "1")
        #expect(run("sin(180)", mode: .trigonometry, angle: .degrees).text == "0")
        #expect(run("tan(90)", mode: .trigonometry, angle: .degrees).isError)
    }

    @Test func radians() {
        #expect(run("sin(π)", mode: .trigonometry).text == "0")
        #expect(approx(value("cos(π/3)", mode: .trigonometry), 0.5))
        #expect(run("tan(π/2)", mode: .trigonometry).isError)
        #expect(approx(value("sec(0)", mode: .trigonometry), 1))
    }

    @Test func inverseFunctionsFollowAngleMode() {
        #expect(approx(value("asin(1)", mode: .trigonometry, angle: .degrees), 90))
        #expect(approx(value("acos(0.5)", mode: .trigonometry, angle: .degrees), 60))
        #expect(approx(value("atan(1)", mode: .trigonometry), Double.pi / 4))
        #expect(approx(value("sin⁻¹(0.5)", mode: .trigonometry, angle: .degrees), 30))
    }

    @Test func degreeSymbolWorksInBothModes() {
        #expect(run("sin(30°)", mode: .trigonometry, angle: .radians).text == "0.5")
        #expect(run("sin(30°)", mode: .trigonometry, angle: .degrees).text == "0.5")
    }

    @Test func otherModesUseRadians() {
        // The degree setting only applies in Trigonometry mode.
        #expect(run("sin(π/2)", mode: .calculus, angle: .degrees).text == "1")
    }

    @Test func identity() {
        #expect(approx(value("sin(1.2)^2 + cos(1.2)^2", mode: .trigonometry), 1))
    }
}

@Suite("Calculus")
struct CalculusTests {
    @Test func symbolicDerivatives() {
        #expect(run("d/dx(x^3)", mode: .calculus).text == "3x^2")
        #expect(run("d/dx(x^2 + 3x + 1)", mode: .calculus).text == "2x + 3")
        #expect(run("d/dx(sin(x))", mode: .calculus).text == "cos(x)")
        #expect(run("d/dx(x·sin(x))", mode: .calculus).text == "sin(x) + x·cos(x)")
        #expect(run("d/dx(e^x)", mode: .calculus).text == "e^x")
        #expect(run("d/dx(ln(x))", mode: .calculus).text == "1/x")
        #expect(run("d/dx(cos(x))", mode: .calculus).text == "-sin(x)")
        #expect(run("d/dx(d/dx(x^4))", mode: .calculus).text == "12x^2")
        #expect(run("d/dx(5)", mode: .calculus).kind == .symbolic)
    }

    @Test func derivativeAtPoint() {
        #expect(approx(value("deriv(x^3, 2)", mode: .calculus), 12))
        #expect(approx(value("deriv(sin(x), 0)", mode: .calculus), 1))
        #expect(approx(value("deriv(floor(x) + x^2, 1.5)", mode: .calculus), 3, tol: 1e-6)) // numeric fallback
        #expect(approx(value("deriv(|x|, 2)", mode: .calculus), 1))
    }

    @Test func derivativeWithAssignedX() {
        var s = CalcSession(mode: .calculus)
        _ = Calculator.evaluate("x = 3", session: &s)
        #expect(Calculator.evaluate("d/dx(x^2)", session: &s).text == "6")
    }

    @Test func definiteIntegrals() {
        #expect(approx(value("∫(x^2, 0, 1)", mode: .calculus), 1.0 / 3))
        #expect(approx(value("∫(sin(x), 0, π)", mode: .calculus), 2))
        #expect(approx(value("∫(x, 1, 0)", mode: .calculus), -0.5))
        #expect(approx(value("∫(e^(-x^2), -∞, ∞)", mode: .calculus), Double.pi.squareRoot(), tol: 1e-8))
        #expect(approx(value("∫(1/x^2, 1, ∞)", mode: .calculus), 1, tol: 1e-8))
        #expect(approx(value("∫(1/√x, 0, 1)", mode: .calculus), 2, tol: 1e-5))
        #expect(run("∫(1/x, 1, ∞)", mode: .calculus).isError)
    }

    @Test func limits() {
        #expect(run("lim(sin(x)/x, 0)", mode: .calculus).text == "1")
        #expect(run("lim((x^2-1)/(x-1), 1)", mode: .calculus).text == "2")
        #expect(run("lim(1/x, ∞)", mode: .calculus).text == "0")
        #expect(approx(value("lim((1+1/x)^x, ∞)", mode: .calculus), 2.718281828, tol: 1e-6))
        #expect(run("lim(1/x^2, 0)", mode: .calculus).text == "∞")
        #expect(run("lim(|x|/x, 0)", mode: .calculus).isError)
    }

    @Test func sumsAndProducts() {
        #expect(run("Σ(x, 1, 100)", mode: .calculus).text == "5050")
        #expect(run("Π(x, 1, 5)", mode: .calculus).text == "120")
        #expect(approx(value("Σ(1/x^2, 1, ∞)", mode: .calculus), Double.pi * Double.pi / 6, tol: 1e-9))
        #expect(approx(value("Σ(0.5^x, 0, ∞)", mode: .calculus), 2))
        #expect(approx(value("Σ((-1)^(x+1)/x, 1, ∞)", mode: .calculus), 0.693147180, tol: 1e-6))
        #expect(run("Σ(1/x, 1, ∞)", mode: .calculus).isError)
    }

    @Test func symbolicSimplification() {
        let n = try! Parser.parseExpression("x*x*3 + 2*x^2 - x^2 + 0*y")
        #expect(Symbolic.format(Symbolic.simplify(n)) == "4x^2")
        let m = try! Parser.parseExpression("(x+1)^1 * 1 + 0")
        #expect(Symbolic.format(Symbolic.simplify(m)) == "x + 1")
    }
}

@Suite("Graph plans")
struct GraphPlanTests {
    @Test func stripsYEquals() throws {
        let plan = try Calculator.graphPlan(for: "y = sin(x)", session: CalcSession(mode: .trigonometry))
        #expect(plan.curves.count == 1)
        #expect(approx(plan.function()(Double.pi / 2), 1))
    }

    @Test func integralShading() throws {
        let plan = try Calculator.graphPlan(for: "∫(x^2, 0, 2)", session: CalcSession(mode: .calculus))
        #expect(plan.shade == 0...2)
        #expect(approx(plan.function()(3), 9))
    }

    @Test func tangentPoint() throws {
        let plan = try Calculator.graphPlan(for: "deriv(x^2, 1)", session: CalcSession(mode: .calculus))
        #expect(plan.tangentAt == 1)
    }

    @Test func derivativeCurve() throws {
        let plan = try Calculator.graphPlan(for: "d/dx(x^3)", session: CalcSession(mode: .calculus))
        #expect(plan.curves.count == 2)
        #expect(approx(plan.function(1)(2), 12))
    }

    @Test func graphIgnoresAssignedX() throws {
        var s = CalcSession(mode: .calculus)
        _ = Calculator.evaluate("x = 5", session: &s)
        let plan = try Calculator.graphPlan(for: "x^2", session: s)
        #expect(approx(plan.function()(3), 9))
    }

    @Test func otherVariableName() throws {
        let plan = try Calculator.graphPlan(for: "cos(θ)", session: CalcSession(mode: .trigonometry))
        #expect(plan.variable == "θ")
        #expect(approx(plan.function()(0), 1))
    }

    @Test func degreesGraph() throws {
        let plan = try Calculator.graphPlan(for: "sin(x)", session: CalcSession(mode: .trigonometry, angleMode: .degrees))
        #expect(approx(plan.function()(90), 1))
    }
}

@Suite("Graph analysis")
struct GraphAnalysisTests {
    func wave(_ input: String, angle: AngleMode = .radians) throws -> GraphAnalysis.Wave? {
        let plan = try Calculator.graphPlan(for: input, session: CalcSession(mode: .trigonometry, angleMode: angle))
        return GraphAnalysis.wave(of: plan.curves[0].node, plan.context)
    }

    @Test func shiftedSine() throws {
        let w = try #require(try wave("y = 2sin(3x − π/2) + 1"))
        #expect(GraphAnalysis.piText(w.period) == "2π/3")
        #expect(GraphAnalysis.piText(try #require(w.phaseShift)) == "π/6")
        #expect(approx(w.amplitude, 2, tol: 1e-7))
        #expect(approx(w.midline, 1, tol: 1e-7))
    }

    @Test func cosineLeftShift() throws {
        let w = try #require(try wave("cos(x + π/4)"))
        #expect(GraphAnalysis.piText(w.period) == "2π")
        #expect(GraphAnalysis.piText(try #require(w.phaseShift)) == "−π/4")
    }

    @Test func tangentHasNoAmplitude() throws {
        let w = try #require(try wave("tan(x − π/4)"))
        #expect(GraphAnalysis.piText(w.period) == "π")
        #expect(w.amplitude == nil)
        #expect(GraphAnalysis.piText(try #require(w.phaseShift)) == "π/4")
    }

    @Test func sumOfWaves() throws {
        let w = try #require(try wave("sin(2x) + cos(3x)"))
        #expect(GraphAnalysis.piText(w.period) == "2π")
        #expect(w.phaseShift == nil)
    }

    @Test func degrees() throws {
        let w = try #require(try wave("sin(2x + 30)", angle: .degrees))
        #expect(approx(w.period, 180))
        #expect(GraphAnalysis.piText(try #require(w.phaseShift), degrees: true) == "−15°")
    }

    @Test func meetingPoints() throws {
        let f = { (x: Double) in x * x }, g = { (x: Double) in x + 2 }
        let xs = try #require(GraphAnalysis.intersections(f, g, in: -10...10))
        #expect(xs.count == 2 && approx(xs[0], -1) && approx(xs[1], 2))
        // Touching without crossing, a pole that must not count, and identical curves.
        #expect(GraphAnalysis.intersections(f, { _ in 0 }, in: -3...3) == [0])
        #expect(GraphAnalysis.intersections(tan, { _ in 100 }, in: 1.5...1.6)?.count == 1)
        #expect(GraphAnalysis.intersections(tan, { _ in 0 }, in: 1...2) == [])
        #expect(GraphAnalysis.intersections(sin, sin, in: -5...5) == nil)
    }

    @Test func notPeriodic() throws {
        #expect(try wave("x^2") == nil)
        #expect(try wave("5") == nil)
        #expect(try wave("x sin(x)") == nil)
    }

    @Test func turningPoints() {
        let parabola = GraphAnalysis.turningPoints({ ($0 - 2) * ($0 - 2) - 1 }, in: -10...10)
        #expect(parabola.count == 1)
        #expect(abs(parabola[0].x - 2) < 1e-6 && !parabola[0].isMax)
        let s = GraphAnalysis.turningPoints(sin, in: 0...(2 * .pi))
        #expect(s.count == 2)
        #expect(abs(s[0].x - .pi / 2) < 1e-6 && s[0].isMax)
        #expect(GraphAnalysis.turningPoints(tan, in: -5...5).isEmpty)
    }

    func asymptotes(_ input: String, _ range: ClosedRange<Double> = -10...10,
                    angle: AngleMode = .radians) throws -> [GraphAnalysis.Asymptote] {
        let plan = try Calculator.graphPlan(for: input, session: CalcSession(mode: angle == .degrees ? .trigonometry : .calculus, angleMode: angle))
        return GraphAnalysis.asymptotes(of: plan.curves[0].node, plan.context, in: range)
    }

    @Test func rationalAsymptotes() throws {
        let a = try asymptotes("(x+1)/(x-2)")
        #expect(a.map(\.equation) == ["x = 2", "y = 1"])
        #expect(a[1].side == "as x → ±∞")
        #expect(a[0].steps.first == "Set the denominator to 0:  x - 2 = 0" || a[0].steps.first?.hasPrefix("Set the denominator") == true)
        // A cancelled factor is a hole, not an asymptote.
        let h = try asymptotes("(x^2-1)/(x-1)")
        #expect(h.allSatisfy { $0.kind != .vertical })
        let s = try asymptotes("(x^2+1)/x")
        #expect(s.map(\.equation) == ["x = 0", "y = x"])
        #expect(try asymptotes("1/(x^2-4)").map(\.equation) == ["x = −2, 2", "y = 0"])
    }

    @Test func otherAsymptotes() throws {
        #expect(try asymptotes("tan(x)", -5...5).first?.equation == "x = −π/2 + kπ" || asymptotes("tan(x)", -5...5).first?.equation == "x = π/2 + kπ")
        #expect(try asymptotes("ln(x)").map(\.equation) == ["x = 0"])
        let e = try asymptotes("e^x")
        #expect(e.map(\.equation) == ["y = 0"] && e[0].side == "as x → −∞")
        #expect(try asymptotes("x^2").isEmpty)
        #expect(try asymptotes("sin(x)").isEmpty)
    }

    // 10⁴°, 10⁶° and 10⁸° are all 280° round the circle, which once looked like y = ±0.984808.
    @Test func periodicInDegreesHasNoAsymptote() throws {
        #expect(try asymptotes("sin(x)", -360...360, angle: .degrees).isEmpty)
        #expect(try asymptotes("cos(x)", -360...360, angle: .degrees).isEmpty)
        #expect(try asymptotes("x + sin(x)", -360...360, angle: .degrees).isEmpty)
    }
}

@Suite("Number formatting")
struct FormattingTests {
    @Test func fractions() {
        #expect(NumberFormatting.fraction(0.75) == "3/4")
        #expect(NumberFormatting.fraction(-1.5) == "-3/2")
        #expect(NumberFormatting.fraction(Double.pi) == nil)
        #expect(NumberFormatting.fraction(2) == nil)
    }

    @Test func specialValues() {
        #expect(NumberFormatting.format(.infinity) == "∞")
        #expect(NumberFormatting.format(-0.0) == "0")
        #expect(NumberFormatting.format(Complex(0, -1)) == "-i")
        #expect(NumberFormatting.format(Complex(2, -3)) == "2 - 3i")
    }
}
