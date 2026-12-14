import Foundation
import Testing
@testable import CalcEngine

@Suite("Toolbar features")
struct ExtrasTests {
    @Test(arguments: [
        ("π/3", "π/3"), ("2π/3", "2π/3"), ("-π/6", "-π/6"), ("π", "π"), ("3/4", "3/4"),
        ("√2/2", "√2/2"), ("1/√3", "√3/3"), ("2/√3", "2√3/3"), ("√12", "2√3"), ("-√8", "-2√2"),
        ("asin(1/2)", "π/6"), ("cos(π/4)", "√2/2"),
    ])
    func exactForms(input: String, expected: String) {
        #expect(run(input).exactText == expected, "\(input)")
    }

    @Test func noExactFormForIntegersOrJunk() {
        #expect(run("4").exactText == nil)
        #expect(run("e").exactText == nil)
        #expect(run("ln(2)").exactText == nil)
    }

    @Test func approximation() {
        #expect(run("π").approximated(places: 1).text == "3.1")
        #expect(run("3").approximated(places: 1).text == "3.0")
        #expect(run("2/3").approximated(places: 2).text == "0.67")
        #expect(run("-0.04").approximated(places: 1).text == "0.0")
        #expect(run("1234").approximated(places: -2).text == "1200")
        #expect(run("2.5").approximated(places: 0).text == "3")
        #expect(run("π").approximated(places: 1).isApproximation)
        #expect(run("1+2i").approximated(places: 1).text == "1.0 + 2.0i")
    }

    @Test func constantsAllEvaluate() {
        for group in ConstantsLibrary.groups {
            for c in group.items { #expect(value(c.insert) != nil, "\(c.name)") }
        }
        #expect(approx(value("2×" + ConstantsLibrary.groups[1].items[0].insert), 599584916))
    }

    func convert(_ s: String, rates: [String: Double] = [:]) -> CalcResult? {
        var session = CalcSession()
        return Units.evaluate(s, session: &session, rates: rates)
    }

    @Test func unitConversions() {
        #expect(convert("5 km to mi")?.value?.re.rounded(toPlaces: 4) == 3.1069)
        #expect(convert("12 in in cm")?.text == "30.48 cm")
        #expect(convert("100 °C to °F")?.text == "212 °F")
        #expect(convert("32 fahrenheit to celsius")?.text == "0 °C")
        #expect(convert("0 K to °C")?.text == "-273.15 °C")
        #expect(convert("2+3 feet to m")?.text == "1.524 m")
        #expect(convert("1 GiB to MB")?.text == "1073.741824 MB")
        #expect(convert("60 mph to km/h")?.value?.re.rounded(toPlaces: 3) == 96.561)
        #expect(convert("5km to m")?.text == "5000 m")
        #expect(convert("5 kg to m")?.isError == true)
        #expect(convert("x = 5") == nil)
        #expect(convert("2 to 3") == nil)
        #expect(convert("100 USD to EUR", rates: ["USD": 1.25, "EUR": 1])?.text == "80 EUR")
    }

    @Test func latex() {
        #expect(Latex.format("x^2 + 1/2") == "{x}^{2} + \\frac{1}{2}")
        #expect(Latex.format("√(x)") == "\\sqrt{x}")
        #expect(Latex.format("sin(π/3)") == "\\sin\\left(\\frac{\\pi}{3}\\right)")
        #expect(Latex.format("∫(x^2, 0, 1)") == "\\int_{0}^{1} {x}^{2} \\, dx")
        #expect(Latex.format("2x ≤ 3") == "2x \\leq 3")
        #expect(Latex.format("1+") == nil)
    }

    @Test func notes() {
        let lines = ["Groceries", "Milk: 3.5", "Bread: 2*2", "total", "", "x = 4", "x^2", "// note", "5 km to m", "hello world"]
        let r = Notes.evaluate(lines, session: CalcSession())
        #expect(r[0] == nil)
        #expect(r[1]?.text == "3.5")
        #expect(r[2]?.text == "4")
        #expect(r[3]?.text == "7.5")
        #expect(r[4] == nil)
        #expect(r[6]?.text == "16")
        #expect(r[7] == nil)
        #expect(r[8]?.text == "5000 m")
        #expect(r[9] == nil)
    }
}

extension Double {
    func rounded(toPlaces p: Int) -> Double { (self * pow(10, Double(p))).rounded() / pow(10, Double(p)) }
}
