import SwiftUI
import AppKit

/// Every animation curve in Quadra. Springs settle without visible overshoot (bounce ≤ 0.05).
/// With Reduce Motion on, movement becomes a short fade and pen strokes are skipped.
/// `Scripts/check.sh fast` fails if a curve is built anywhere else.
enum Motion {
    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Seconds, for AppKit and Core Animation, which can't take a SwiftUI curve.
    static let fadeSeconds = 0.18, exitSeconds = 0.25, dockSeconds = 0.35, pulseSeconds = 0.9

    /// Key presses and other instant feedback.
    static let tap = Animation.easeOut(duration: 0.1)
    /// A key highlight spreading out from where it was pressed.
    static let spread = Animation.easeOut(duration: 0.15)
    /// Small things appearing or changing: hover tints, switches, labels.
    static let fade = Animation.easeOut(duration: fadeSeconds)
    /// One sideways nudge on an error (ErrorFeedback.swift).
    static let nudge = Animation.easeOut(duration: 0.35)
    /// A tint that lingers briefly, then fades.
    static let linger = Animation.easeOut(duration: 0.6)
    /// Things leaving.
    static let exit = Animation.easeIn(duration: 0.2)
    /// Panels, tabs, mode switches and zoom.
    static var move: Animation { reduceMotion ? fade : .spring(duration: 0.32, bounce: 0.04) }
    /// Results and labels arriving.
    static var settle: Animation { reduceMotion ? fade : .spring(duration: 0.4, bounce: 0.05) }
    /// Docking the graph. Matches WindowResizer's ease-in-out so the window and its content move as one.
    static let dock = Animation.easeInOut(duration: dockSeconds)
    /// Pen strokes (graph curves, asymptotes). Nil under Reduce Motion, so they appear at once.
    static var draw: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.8) }
}
