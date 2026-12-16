import SwiftUI
import AppKit

// MARK: - Pop-in

/// Numbers settle in from slightly small and transparent whenever `trigger` changes.
struct PopIn<Trigger: Equatable>: ViewModifier {
    let trigger: Trigger
    var delay: Double = 0
    var anchor: UnitPoint = .center
    var scale: CGFloat = 0.9
    var onAppear = false
    @State private var shown = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(shown ? 1 : scale, anchor: anchor)
            .opacity(shown ? 1 : 0)
            .onChange(of: trigger) { pop() }
            .onAppear { if onAppear { pop() } }
    }

    private func pop() {
        guard !reduceMotion else { return }
        var hide = Transaction()
        hide.disablesAnimations = true
        withTransaction(hide) { shown = false }
        // Next frame, so the hidden state renders before the spring starts.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.016 + delay) {
            withAnimation(Motion.settle) { shown = true }
        }
    }
}

extension View {
    func popIn<T: Equatable>(_ trigger: T, delay: Double = 0, anchor: UnitPoint = .center, scale: CGFloat = 0.9,
                               onAppear: Bool = false) -> some View {
        modifier(PopIn(trigger: trigger, delay: delay, anchor: anchor, scale: scale, onAppear: onAppear))
    }
}

// MARK: - Organic shimmer
//
// Both shimmers are Core Animation layers: once set up, the system's render server moves them,
// so Quadra does no work per frame. (The first SwiftUI and timer versions cost about 22% and
// 12% of a CPU core while idle; see the commit history.) Each is made of two bands of
// highlights with unrelated widths and speeds sliding in opposite directions. Where they
// overlap the light swells and fades, which gives the organic look.

enum Shimmer {
    /// One band: repeat length in points, seconds to travel one repeat, direction, strength, offset.
    struct Band { let period: CGFloat; let seconds: Double; let direction: CGFloat; let strength: CGFloat; let phase: Double }

    /// One steady, slow wave: a single band rolling left to right at about 34 points a second.
    static let bands = [
        Band(period: 480, seconds: 14, direction: 1, strength: 0.75, phase: 0),
    ]

    /// Lays a band out as a horizontal gradient one repeat wider than `bounds` on each side, and
    /// slides it by exactly one repeat per loop so the loop is seamless. `color` maps the band's
    /// strength at a point (0…1) to a colour.
    static func lay(_ layer: CAGradientLayer, _ band: Band, in bounds: CGRect, color: (CGFloat) -> CGColor) {
        let width = bounds.width + 2 * band.period
        layer.frame = CGRect(x: -band.period, y: bounds.minY, width: width, height: bounds.height)
        layer.startPoint = CGPoint(x: 0, y: 0.5)
        layer.endPoint = CGPoint(x: 1, y: 0.5)
        let samples = max(2, Int(width / 8))
        var colors: [CGColor] = [], locations: [NSNumber] = []
        for i in 0...samples {
            let x = CGFloat(i) / CGFloat(samples) * width
            let wave = sin(Double(x / band.period) * 2 * .pi + band.phase)
            colors.append(color(band.strength * CGFloat(pow((1 + wave) / 2, 2))))   // smooth rolling wave, no flat gaps
            locations.append(NSNumber(value: Double(i) / Double(samples)))
        }
        layer.colors = colors
        layer.locations = locations
        layer.removeAnimation(forKey: "drift")
        guard !Motion.reduceMotion else { return }
        let drift = CABasicAnimation(keyPath: "transform.translation.x")
        drift.fromValue = 0
        drift.toValue = band.direction * band.period
        drift.duration = band.seconds
        drift.repeatCount = .infinity
        drift.timingFunction = CAMediaTimingFunction(name: .linear)
        layer.add(drift, forKey: "drift")
    }
}

/// A glowing border whose highlights drift along the edge of a rounded rectangle.
/// `pulse` changes when Return gives an answer: one pulse of light runs round the border (SPEC-motion.md §9).
struct ShimmerBorder: NSViewRepresentable {
    let palette: Palette
    var cornerRadius: CGFloat = 22
    var pulse = 0

    func makeNSView(context: Context) -> ShimmerBorderView {
        let view = ShimmerBorderView()
        view.lastPulse = pulse   // no pulse for answers given before this view existed
        return view
    }

    func updateNSView(_ view: ShimmerBorderView, context: Context) {
        view.cornerRadius = cornerRadius
        view.color = NSColor(palette.accent)
        if pulse != view.lastPulse {
            view.lastPulse = pulse
            view.pulse()
        }
    }
}

final class ShimmerBorderView: NSView {
    var cornerRadius: CGFloat = 22 { didSet { if cornerRadius != oldValue { needsLayout = true } } }
    var color: NSColor = .white { didSet { if color != oldValue { needsLayout = true } } }
    var lastPulse = 0

    private let line = CALayer()        // thin crisp edge
    private let glowBlur = CALayer()    // soft halo: blurred copy of a wider edge
    private let glow = CALayer()
    private let lineMask = CAShapeLayer(), glowMask = CAShapeLayer()
    /// The pulse: one stroke each way round, in the crisp edge and in the halo. Empty until pulse().
    private let pulses = (0..<4).map { _ in CAShapeLayer() }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerUsesCoreImageFilters = true
        layer?.addSublayer(glowBlur)
        glowBlur.addSublayer(glow)
        layer?.addSublayer(line)
        line.mask = lineMask
        glow.mask = glowMask
        glowBlur.opacity = 0.55
        if let blur = CIFilter(name: "CIGaussianBlur", parameters: [kCIInputRadiusKey: 4]) {
            glowBlur.filters = [blur]
        }
        for container in [line, glow] {
            for _ in Shimmer.bands { container.addSublayer(CAGradientLayer()) }
        }
        for (i, layer) in pulses.enumerated() {
            layer.fillColor = nil
            layer.lineWidth = 6
            layer.lineCap = .round
            layer.strokeEnd = 0
            (i < 2 ? line : glow).addSublayer(layer)
        }
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }   // only ever created in code

    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // never blocks clicks

    /// Sends one pulse from the right-hand side (where ⏎ is), both ways round to the left, fading as
    /// it meets. Core Animation runs it; the animations remove themselves, leaving nothing running.
    func pulse() {
        guard !Motion.reduceMotion, bounds.width > 0 else { return }
        let seconds = Motion.pulseSeconds
        func animate(_ key: String, from: Double, to: Double, start: Double, length: Double) -> CABasicAnimation {
            let a = CABasicAnimation(keyPath: key)
            a.fromValue = from
            a.toValue = to
            a.beginTime = start * seconds
            a.duration = length * seconds
            a.fillMode = .both
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            return a
        }
        let group = CAAnimationGroup()
        group.animations = [animate("strokeEnd", from: 0, to: 1, start: 0, length: 0.75),
                            animate("strokeStart", from: 0, to: 1, start: 0.2, length: 0.8),
                            animate("opacity", from: 1, to: 0, start: 0.55, length: 0.45)]
        group.duration = seconds
        for layer in pulses {
            layer.removeAnimation(forKey: "pulse")   // a new answer restarts it
            layer.add(group, forKey: "pulse")
        }
    }

    /// Half the rounded rectangle, from the middle of the right edge to the middle of the left,
    /// going down (clockwise) or up.
    private static func half(_ r: CGRect, radius: CGFloat, down: Bool) -> CGPath {
        let p = CGMutablePath()
        let y = down ? r.minY : r.maxY
        p.move(to: CGPoint(x: r.maxX, y: r.midY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: y), tangent2End: CGPoint(x: r.midX, y: y), radius: radius)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: y), tangent2End: CGPoint(x: r.minX, y: r.midY), radius: radius)
        p.addLine(to: CGPoint(x: r.minX, y: r.midY))
        return p
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let b = bounds
        for container in [line, glow, glowBlur] { container.frame = b }
        let r = min(cornerRadius, b.height / 2, b.width / 2)
        lineMask.path = CGPath(roundedRect: b.insetBy(dx: 0.75, dy: 0.75), cornerWidth: r, cornerHeight: r, transform: nil)
        lineMask.lineWidth = 1.5
        glowMask.path = CGPath(roundedRect: b.insetBy(dx: 2, dy: 2), cornerWidth: r, cornerHeight: r, transform: nil)
        glowMask.lineWidth = 4
        for mask in [lineMask, glowMask] {
            mask.fillColor = nil
            mask.strokeColor = NSColor.black.cgColor
        }
        let c = color
        for (i, layer) in pulses.enumerated() {
            layer.frame = b
            layer.path = Self.half(b.insetBy(dx: 1.5, dy: 1.5), radius: max(0, r - 1.5), down: i % 2 == 0)
            layer.strokeColor = c.cgColor
        }
        for container in [line, glow] {
            for (band, layer) in zip(Shimmer.bands, container.sublayers?.compactMap { $0 as? CAGradientLayer } ?? []) {
                Shimmer.lay(layer, band, in: b) { c.withAlphaComponent($0).cgColor }
            }
        }
        CATransaction.commit()
    }
}

/// Drifting light through the typed text, laid over the expression field.
///
/// The bands are blended onto what's underneath rather than painted on top: in dark mode they
/// multiply (text dims to grey between the bright crests), in light mode they screen (dark text
/// lifts toward grey). Blending leaves the empty card almost untouched, so mostly the text shows it.
struct TextShimmer: NSViewRepresentable {

    func makeNSView(context: Context) -> TextShimmerView { TextShimmerView() }

    func updateNSView(_ view: TextShimmerView, context: Context) {
        view.isDark = context.environment.colorScheme == .dark
    }
}

final class TextShimmerView: NSView {
    var isDark = true { didSet { if isDark != oldValue { needsLayout = true } } }
    private let bands = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerUsesCoreImageFilters = true
        layer?.addSublayer(bands)
        for _ in Shimmer.bands { bands.addSublayer(CAGradientLayer()) }
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }   // only ever created in code

    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // clicks and typing go to the field

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bands.frame = bounds
        let layers = bands.sublayers?.compactMap { $0 as? CAGradientLayer } ?? []
        // The first band is opaque and sets the base; any later band is laid over it, adding its
        // crests where its alpha rises.
        bands.compositingFilter = isDark ? "multiplyBlendMode" : "screenBlendMode"
        for (i, (band, layer)) in zip(Shimmer.bands, layers).enumerated() {
            let crest = { (s: CGFloat) in s / band.strength }   // 0 between crests … 1 at the top
            Shimmer.lay(layer, band, in: bounds) { s in
                if isDark {
                    // Multiply: white leaves things alone, grey dims. Text rests at 75%, crests go full white.
                    return i == 0 ? NSColor(white: 0.75 + 0.25 * crest(s), alpha: 1).cgColor
                                  : NSColor(white: 1, alpha: crest(s)).cgColor
                } else {
                    // Screen: black leaves things alone, grey lightens. Crests lift dark text toward grey.
                    return i == 0 ? NSColor(white: 0.55 * crest(s), alpha: 1).cgColor
                                  : NSColor(white: 0.55, alpha: crest(s)).cgColor
                }
            }
        }
        CATransaction.commit()
    }
}
