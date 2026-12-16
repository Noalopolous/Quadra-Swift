# Spec: motion remodel

Owner: Noalopolous. Asked for on 15 Dec 2026: ideas 1, 4, 7, 8 and 9 from the animation list, with "nearly no bounce". The owner said to go ahead without approval and pick the recommended option for any open question. Ideas 3 and 10 are left out for now.

## Goal

Every animation in Quadra comes from one small set of motion styles. Movement is sleek and settles without visible overshoot (spring bounce ≤ 0.05). With Reduce Motion on, movement turns into a short fade and decoration is skipped.

## 1. Shared motion styles (`Sources/Quadra/Motion.swift`)

| Style | Curve | Used for |
|-------|-------|----------|
| `tap` | ease-out 0.1 s | key presses |
| `fade` | ease-out 0.18 s | hover tints, switches, small things appearing |
| `exit` | ease-in 0.2 s | things leaving |
| `move` | spring 0.32 s, bounce 0.04 | panels, tabs, mode switches, zoom |
| `settle` | spring 0.4 s, bounce 0.05 | results and labels arriving |
| `dock` | ease-in-out 0.35 s | docking the graph; matches the window resize curve |
| `draw` | ease-in-out 0.8 s | graph pen strokes and asymptotes |

- Under Reduce Motion, `move` and `settle` become `fade`, and `draw` is skipped.
- Seconds constants are used by the AppKit animations: the floating message, the theme crossfade, and the window resize.
- No other file may build its own curve. `Scripts/check.sh fast` greps `Sources/Quadra` for `.spring(`, `.easeIn`, `.easeOut`, `.easeInOut(`, `.smooth(`, `.snappy(`, and for `withAnimation {` and `.animation()` without a style. Any hit outside `Motion.swift` fails the check.
- The result pop-in starts at 90% size instead of 60%, and settles without bounce.

## 4. Softer key presses

- Pressing a key starts a soft highlight at the pointer that spreads across the key in about 150 ms, then fades out on release.
- Typing on the physical keyboard while the expression field is focused flashes the matching keypad key from its centre:
  - digits, `.`, `(`, `)`, and `+ - * /` (shown as `+ − × ÷`)
  - Return (⏎), Delete (⌫), Esc (AC)
- A new press restarts the highlight, so fast typing never piles up.
- Reduce Motion: no spreading; the key tints as before.
- Nothing runs once the highlight has faded.

## 7. One way for panels to move

- One transition, `.panel(edge)`: it slides about 10 pt from its edge, fades, and blurs from 6 pt to sharp. It leaves the same way, faster.
- Used by:
  - the history panel (top)
  - the graph info card (bottom)
  - the in-window message (bottom)
- The docked graph keeps a plain fade, because the window growing already reveals it.
- The Services floating message is a separate AppKit panel. It uses the `fadeSeconds` and `exitSeconds` constants.
- Reduce Motion: fade only.

## 8. Gentle error feedback

- Pressing Return on an error gives the input card one small sideways nudge (±4 pt, one cycle, about 0.35 s) and a red tint that fades out.
- Live typing never nudges.
- Repeated errors restart the nudge instead of stacking.
- VoiceOver announces the error text.
- The line under the result (the fraction, ≈ value, and later the ± warnings) fades in instead of appearing at once.
- Reduce Motion: tint only, no nudge.

## 9. Lighting that responds to you

- A successful Return sends one pulse of light around the input card's border:
  - it starts on the right side, where the ⏎ key is
  - it runs both ways round, meets on the left, and fades
- It is a Core Animation layer, removed when it finishes, so idle CPU is unchanged.
- Pressing Return again restarts the pulse. Errors get the nudge (8) instead of a pulse.
- The slow ambient wave stays. You asked for it earlier, and it costs 0% CPU.
- Reduce Motion: no pulse.

## Rules

- `ContentView.swift`, `Toolbar.swift` and `GraphView.swift` may not grow. When this work shrinks them, their exception limits in `CONSTRAINTS.md` go down to the new size.
- No new `try!`, `fatalError` or `preconditionFailure`.
- `Scripts/check.sh` passes, with idle CPU ≤ 3%.
