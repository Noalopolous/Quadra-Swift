import Testing
@testable import CalcEngine

@Suite("Quick calc (Services)")
struct QuickCalcTests {
    let us = QuickCalc.Options(decimal: ".", rates: ["EUR": 1, "USD": 1.08, "GBP": 0.85, "JPY": 160])
    var de: QuickCalc.Options { var o = us; o.decimal = ","; return o }

    func answer(_ s: String, _ o: QuickCalc.Options? = nil) -> String {
        switch QuickCalc.answer(for: s, options: o ?? us) {
        case .success(let a): return a.text
        case .failure(let e): return "error: " + e.message
        }
    }

    func output(_ s: String, _ action: QuickCalc.Action, _ o: QuickCalc.Options? = nil) -> String {
        switch QuickCalc.output(for: s, action: action, options: o ?? us) {
        case .success(let t): return t
        case .failure(let e): return "error: " + e.message
        }
    }

    // MARK: Actions

    @Test func replaceAppendCopy() {
        #expect(output("18*24.5", .replace) == "441")
        #expect(output("18*24.5", .copy) == "441")
        #expect(output("18*24.5", .append) == "18*24.5 = 441")
        #expect(output("  18*24.5  \n", .append) == "18*24.5 = 441")
    }

    @Test func trailingEquals() {
        #expect(answer("18*24.5 =") == "441")
        #expect(output("18*24.5 =", .append) == "18*24.5 = 441")
        #expect(output("18*24.5=", .append) == "18*24.5 = 441")
        #expect(answer("=") == "error: Select a calculation first")
    }

    @Test func openKeepsExpressionWithoutCalculating() throws {
        #expect(try QuickCalc.prepare(" sin(x) = ", options: us).get() == "sin(x)")
        #expect(try QuickCalc.prepare("1,234.5+1", options: us).get() == "1234.5+1")
        #expect(throws: QuickCalc.Failure.self) { try QuickCalc.prepare("", options: us).get() }
    }

    // MARK: Reading the selection

    @Test func emptyLongAndMultiLine() {
        #expect(answer("") == "error: Select a calculation first")
        #expect(answer("   \n ") == "error: Select a calculation first")
        #expect(answer(String(repeating: "1+", count: 300) + "1") == "error: That's too long to calculate")
        #expect(answer("1+1\n2+2") == "error: Select one calculation at a time")
        #expect(answer("\n1+1\n\n") == "2")
    }

    @Test func notMaths() {
        #expect(answer("hello") == "error: Not a calculation")
        #expect(answer("Meeting at noon") == "error: Not a calculation")
        #expect(answer("2 < 3") == "error: Not a calculation")
    }

    @Test func variablesDontExistOutsideATab() {
        #expect(answer("ans+1") == "error: ans only exists inside a Quadra tab")
        #expect(answer("x+1") == "error: x only exists inside a Quadra tab")
        #expect(answer("2pi") == "6.28318530718")   // constants are fine
    }

    @Test func dotDecimalRegion() {
        #expect(answer("1,234.5+1") == "1235.5")
        #expect(answer("1,234,567*2") == "2469134")
        #expect(answer("1,5+1") == "error: Unclear number: 1,5")
        #expect(answer("max(1, 5)") == "5")   // a comma with a space separates arguments
    }

    @Test func commaDecimalRegion() {
        #expect(answer("1.234,5+1", de) == "1235,5")
        #expect(answer("1,5+1", de) == "2,5")
        #expect(answer("0,1+0,2", de) == "0,3")
        #expect(answer("1.5*2", de) == "3")   // a dot that isn't a thousands group still reads as a decimal
        #expect(output("1,5+1", .append, de) == "1,5+1 = 2,5")
    }

    @Test func scientificNotation() {
        #expect(answer("1e-7*3") == "3×10^-7")
        #expect(answer("2.5E3+1") == "2501")
        #expect(answer("2e") == "5.43656365692")   // 2·e, not a number
    }

    // MARK: Answers

    @Test func floatingPointNoise() {
        #expect(answer("0.1+0.2") == "0.3")
        #expect(answer("1-0.9") == "0.1")
    }

    @Test func exactSetting() {
        var exact = us
        exact.exact = true
        #expect(answer("1/3") == "0.333333333333")
        #expect(answer("1/3", exact) == "1/3")
        #expect(answer("sqrt(2)", exact) == "√2")
        #expect(answer("18*24.5", exact) == "441")   // no neater form: the decimal
    }

    @Test func largeAndSmall() {
        #expect(answer("2^40") == "1099511627776")
        #expect(answer("10^20*1.5") == "1.5×10^20")
        #expect(answer("2^2000") == "error: The answer is too large")
        #expect(answer("1/3*10^-9") == "3.33333333333×10^-10")
    }

    @Test func undefinedAndDivideByZero() {
        #expect(answer("1/0") == "error: Can't divide by zero")
        #expect(answer("0/0") == "error: Can't divide by zero")
        #expect(answer("sqrt(-1)") == "error: The answer is undefined")
        #expect(answer("ln(0)") == "error: ln(0) is undefined")
    }

    @Test func anglesFollowTheSetting() {
        var deg = us
        deg.angleMode = .degrees
        #expect(answer("sin(90)", deg) == "1")
        #expect(answer("sin(90)") == "0.893996663601")
    }

    @Test func currencySymbols() {
        #expect(answer("$5*3") == "$15")
        #expect(answer("$12.50 + $3") == "$15.5")
        #expect(answer("4€ * 2") == "€8")
        #expect(answer("-$5*3") == "-$15")
        #expect(answer("€20 to $") == "21.6 USD")
        #expect(answer("20 USD to EUR") == "18.5185185185 EUR")
        #expect(answer("$5 + €3") == "error: Mixed currencies: add a conversion, e.g. 20 EUR to USD")
    }

    @Test func currencyOffline() {
        var offline = us
        offline.rates = [:]
        #expect(answer("€20 to $", offline) == "error: Exchange rates aren't available offline yet")
        #expect(answer("20 USD to EUR", offline) == "error: Exchange rates aren't available offline yet")
        #expect(answer("$5*3", offline) == "$15")   // no conversion, no rates needed
    }

    @Test func units() {
        #expect(answer("5 km to mi") == "3.10685596119 mi")
        #expect(answer("3 kg + 2 kg") == "error: Quadra can convert units (3 kg to lb) but not calculate with them")
    }
}
