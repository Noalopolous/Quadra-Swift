import SwiftUI
import AppKit

/// Light or dark. (An old stored "system" value doesn't decode, so it falls back to dark.)
enum AppearancePreference: String {
    case light, dark

    /// Applied app-wide through NSApp.appearance so AppKit controls (the text field,
    /// menus, the title bar) follow the same choice as the SwiftUI views.
    func apply() {
        switch self {
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

struct Palette {
    let background: Color
    let surface: Color          // input field, history panel
    let border: Color
    var numberKey: Color
    var functionKey: Color
    var operatorKey: Color
    var controlKey: Color
    let keyHover: Color
    let text: Color
    let secondaryText: Color
    let tabBar: Color
    let selectedTab: Color
    let error: Color
    // Set by current(): the accent, its pressed shade, and the text colour that reads on it.
    var accent = Color.white
    var accentPressed = Color.white
    var onAccent = Color.black

    /// Matches the Quadra logo: white on the dark theme, near-black on the light one.
    static func defaultAccent(_ scheme: ColorScheme) -> UInt32 { scheme == .dark ? 0xFFFFFF : 0x1A1A1A }

    /// The scheme the app is drawn in right now, for AppKit code that has no SwiftUI environment.
    static var appScheme: ColorScheme {
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
    }

    static let dark = Palette(
        background: Color(hex: 0x121212),
        surface: Color(hex: 0x1C1C1C),
        border: Color(hex: 0x2A2A2A),
        numberKey: Color(hex: 0x262626),
        functionKey: Color(hex: 0x1B1B1B),
        operatorKey: Color(hex: 0x303030),
        controlKey: Color(hex: 0x3A3A3A),
        keyHover: Color.white.opacity(0.07),
        text: .white,
        secondaryText: Color(hex: 0x9A9A9A),
        tabBar: Color(hex: 0x0B0B0B),
        selectedTab: Color(hex: 0x121212),
        error: Color(hex: 0xF0907A)
    )

    static let light = Palette(
        background: Color(hex: 0xFAF9F5),
        surface: .white,
        border: Color(hex: 0xE2DFD6),
        numberKey: Color(hex: 0xEDEBE5),
        functionKey: Color(hex: 0xE4E1D9),
        operatorKey: Color(hex: 0xD9D5CB),
        controlKey: Color(hex: 0xCDC8BC),
        keyHover: Color.black.opacity(0.05),
        text: Color(hex: 0x1A1A19),
        secondaryText: Color(hex: 0x6F6D66),
        tabBar: Color(hex: 0xEFEDE6),
        selectedTab: Color(hex: 0xFAF9F5),
        error: Color(hex: 0xB5482F)
    )

    static func current(_ scheme: ColorScheme) -> Palette {
        var p: Palette = scheme == .dark ? .dark : .light
        let a = defaultAccent(scheme)
        p.accent = Color(hex: a)
        p.accentPressed = Color(hex: scaled(a, luminance(a) > 0.5 ? 0.85 : 1.25))
        p.onAccent = luminance(a) > 0.6 ? Color(hex: 0x111111) : .white
        return p
    }

    /// Relative brightness 0...1 (Rec. 709 weights), to pick text that reads on a colour.
    static func luminance(_ hex: UInt32) -> Double {
        (0.2126 * Double((hex >> 16) & 0xFF) + 0.7152 * Double((hex >> 8) & 0xFF) + 0.0722 * Double(hex & 0xFF)) / 255
    }

    /// Each RGB channel times `factor`, clamped.
    static func scaled(_ hex: UInt32, _ factor: Double) -> UInt32 {
        func ch(_ shift: UInt32) -> UInt32 { UInt32(min(255, (Double((hex >> shift) & 0xFF) * factor).rounded())) << shift }
        return ch(16) | ch(8) | ch(0)
    }
}
