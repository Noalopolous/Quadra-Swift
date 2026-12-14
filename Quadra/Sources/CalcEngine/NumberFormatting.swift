import Foundation

public enum NumberFormatting {
    /// Formats a real number with up to 12 significant digits, no trailing zeros,
    /// and scientific notation written as ×10^n for very large or small values.
    public static func format(_ v: Double) -> String {
        if v.isNaN { return "undefined" }
        if v.isInfinite { return v > 0 ? "∞" : "-∞" }
        if v == 0 { return "0" }
        if v == v.rounded(), abs(v) < 1e15 {
            return String(format: "%.0f", v)
        }
        let s = String(format: "%.12g", v)
        if let eIndex = s.firstIndex(of: "e") {
            let mantissa = String(s[s.startIndex..<eIndex])
            var exponent = String(s[s.index(after: eIndex)...])
            if exponent.hasPrefix("+") { exponent.removeFirst() }
            let expValue = Int(exponent) ?? 0
            return "\(mantissa)×10^\(expValue)"
        }
        return s
    }

    public static func format(_ z: Complex) -> String {
        let im = abs(z.im) < 1e-12 * max(1, abs(z.re)) ? 0 : z.im
        let re = im != 0 && abs(z.re) < 1e-13 * abs(im) ? 0 : z.re
        if im == 0 { return format(re) }
        let imText: String
        switch im {
        case 1: imText = "i"
        case -1: imText = "-i"
        default: imText = format(im) + "i"
        }
        if re == 0 { return imText }
        if im < 0 {
            let positive = imText.dropFirst()
            return "\(format(re)) - \(positive)"
        }
        return "\(format(re)) + \(imText)"
    }

    /// A small fraction equal to v (e.g. 0.75 → "3/4"), or nil.
    public static func fraction(_ v: Double, maxDenominator: Int = 1000, tolerance: Double = 1e-12) -> String? {
        guard v.isFinite, v != v.rounded(), abs(v) < 1e9 else { return nil }
        // Continued fraction expansion.
        var x = abs(v)
        var (h0, h1) = (0.0, 1.0)
        var (k0, k1) = (1.0, 0.0)
        for _ in 0..<32 {
            let a = x.rounded(.down)
            (h0, h1) = (h1, a * h1 + h0)
            (k0, k1) = (k1, a * k1 + k0)
            if k1 > Double(maxDenominator) { return nil }
            if abs(h1 / k1 - abs(v)) <= tolerance * max(1, abs(v)) {
                return "\(v < 0 ? "-" : "")\(Int(h1))/\(Int(k1))"
            }
            let frac = x - a
            if frac < 1e-15 { break }
            x = 1 / frac
        }
        return nil
    }
}
