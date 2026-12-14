import Foundation

/// A minimal complex number type. Every value in the engine is a `Complex`;
/// purely real results simply have `im == 0`.
public struct Complex: Equatable, Hashable, Sendable, CustomStringConvertible {
    public var re: Double
    public var im: Double

    public init(_ re: Double, _ im: Double = 0) {
        self.re = re
        self.im = im
    }

    public static let zero = Complex(0)
    public static let one = Complex(1)
    public static let i = Complex(0, 1)

    /// True when the imaginary part is negligible relative to the real part.
    public var isReal: Bool {
        im == 0 || abs(im) <= 1e-12 * max(1, abs(re))
    }

    public var isFinite: Bool { re.isFinite && im.isFinite }
    public var isNaN: Bool { re.isNaN || im.isNaN }

    public var magnitude: Double { hypot(re, im) }
    public var argument: Double { atan2(im, re) }

    /// The real part if the value is (numerically) real, otherwise nil.
    public var realValue: Double? { isReal ? re : nil }

    public var description: String { NumberFormatting.format(self) }

    // MARK: Arithmetic

    public static func + (a: Complex, b: Complex) -> Complex { Complex(a.re + b.re, a.im + b.im) }
    public static func - (a: Complex, b: Complex) -> Complex { Complex(a.re - b.re, a.im - b.im) }
    public static prefix func - (a: Complex) -> Complex { Complex(-a.re, -a.im) }

    public static func * (a: Complex, b: Complex) -> Complex {
        if a.im == 0 && b.im == 0 { return Complex(a.re * b.re) }
        return Complex(a.re * b.re - a.im * b.im, a.re * b.im + a.im * b.re)
    }

    public static func / (a: Complex, b: Complex) -> Complex {
        if a.im == 0 && b.im == 0 { return Complex(a.re / b.re) }
        let d = b.re * b.re + b.im * b.im
        return Complex((a.re * b.re + a.im * b.im) / d, (a.im * b.re - a.re * b.im) / d)
    }

    // MARK: Elementary functions

    public static func exp(_ z: Complex) -> Complex {
        if z.im == 0 { return Complex(Foundation.exp(z.re)) }
        let m = Foundation.exp(z.re)
        return Complex(m * Foundation.cos(z.im), m * Foundation.sin(z.im))
    }

    /// Principal natural logarithm.
    public static func log(_ z: Complex) -> Complex {
        if z.im == 0 && z.re > 0 { return Complex(Foundation.log(z.re)) }
        return Complex(Foundation.log(z.magnitude), z.argument)
    }

    public static func sqrt(_ z: Complex) -> Complex {
        if z.im == 0 {
            return z.re >= 0 ? Complex(Foundation.sqrt(z.re)) : Complex(0, Foundation.sqrt(-z.re))
        }
        let m = z.magnitude
        let re = Foundation.sqrt((m + z.re) / 2)
        let im = Foundation.sqrt((m - z.re) / 2)
        return Complex(re, z.im < 0 ? -im : im)
    }

    public static func pow(_ base: Complex, _ exponent: Complex) -> Complex {
        if base.im == 0 && exponent.im == 0 {
            let b = base.re, e = exponent.re
            if b >= 0 || e == e.rounded() { return Complex(Foundation.pow(b, e)) }
        }
        if base == .zero {
            return exponent.re > 0 ? .zero : Complex(.nan)
        }
        // Small integer powers: repeated multiplication is more accurate.
        if exponent.im == 0, exponent.re == exponent.re.rounded(), abs(exponent.re) <= 64 {
            var result = Complex.one
            let n = Int(abs(exponent.re))
            for _ in 0..<n { result = result * base }
            return exponent.re < 0 ? Complex.one / result : result
        }
        return exp(exponent * log(base))
    }

    public static func sin(_ z: Complex) -> Complex {
        if z.im == 0 { return Complex(Foundation.sin(z.re)) }
        return Complex(Foundation.sin(z.re) * Foundation.cosh(z.im), Foundation.cos(z.re) * Foundation.sinh(z.im))
    }

    public static func cos(_ z: Complex) -> Complex {
        if z.im == 0 { return Complex(Foundation.cos(z.re)) }
        return Complex(Foundation.cos(z.re) * Foundation.cosh(z.im), -Foundation.sin(z.re) * Foundation.sinh(z.im))
    }

    public static func tan(_ z: Complex) -> Complex {
        if z.im == 0 { return Complex(Foundation.tan(z.re)) }
        return sin(z) / cos(z)
    }

    public static func asin(_ z: Complex) -> Complex {
        if z.im == 0 && abs(z.re) <= 1 { return Complex(Foundation.asin(z.re)) }
        // asin z = -i ln(iz + sqrt(1 - z^2))
        let iz = Complex.i * z
        return -Complex.i * log(iz + sqrt(Complex.one - z * z))
    }

    public static func acos(_ z: Complex) -> Complex {
        if z.im == 0 && abs(z.re) <= 1 { return Complex(Foundation.acos(z.re)) }
        return Complex(Double.pi / 2) - asin(z)
    }

    public static func atan(_ z: Complex) -> Complex {
        if z.im == 0 { return Complex(Foundation.atan(z.re)) }
        // atan z = (i/2) ln((i + z)/(i - z))
        return Complex(0, 0.5) * log((Complex.i + z) / (Complex.i - z))
    }

    public static func sinh(_ z: Complex) -> Complex {
        if z.im == 0 { return Complex(Foundation.sinh(z.re)) }
        return (exp(z) - exp(-z)) / Complex(2)
    }

    public static func cosh(_ z: Complex) -> Complex {
        if z.im == 0 { return Complex(Foundation.cosh(z.re)) }
        return (exp(z) + exp(-z)) / Complex(2)
    }

    public static func tanh(_ z: Complex) -> Complex {
        if z.im == 0 { return Complex(Foundation.tanh(z.re)) }
        return sinh(z) / cosh(z)
    }
}
