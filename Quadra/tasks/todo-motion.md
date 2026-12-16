# Motion remodel: task cards

Spec: `SPEC-motion.md`. Approved by Noalopolous on 15 Dec 2026: run without further approval and take the recommended option for any open question.

## M1: Shared motion styles (idea 1)
- [x] `Motion.swift` holds every curve, with Reduce Motion versions
- [x] Every call site in `Sources/Quadra` uses a `Motion` style. The check script greps for strays.
- [x] Pop-in starts at 90% size with no bounce
- [x] `Scripts/check.sh` passes

## M2: Softer key presses (idea 4)
- [x] Highlight spreads from the pointer on press and fades on release
- [x] Physical keys flash the matching keypad key, but only while the expression field's window is key
- [x] Reduce Motion: tint only
- [x] `Scripts/check.sh` passes, and idle CPU is back to 0% after typing

## M3: Shared panel transition (idea 7)
- [x] `.panel(edge)` transition (slide, fade, blur) in a new file
- [x] Used by history, graph info and the in-window message
- [x] The Services message uses the `Motion` seconds constants
- [x] `Scripts/check.sh` passes

## M4: Gentle error feedback (idea 8)
- [x] Nudge and red tint on a Return that gives an error, restarting rather than stacking
- [x] VoiceOver announces the error
- [x] The line under the result fades in
- [x] Reduce Motion: tint only
- [x] `Scripts/check.sh` passes

## M5: Responsive lighting (idea 9)
- [x] A successful Return sends a pulse around the input card's border, starting on the right
- [x] Return again restarts it; errors don't pulse
- [x] Core Animation only; idle CPU ≤ 3% (`Scripts/check.sh cpu`)
- [x] Reduce Motion: no pulse

## Checkpoint
- [x] Full `Scripts/check.sh` and `Scripts/check.sh cpu` pass
- [x] Exception limits lowered to the new file sizes
- [x] Manual checks left for the owner are listed below

## Manual checks for the owner
- [ ] Click and hold a key: the highlight spreads from the pointer. Type digits: the matching keys flash
- [ ] Open and close history (⌘Y), graph info (⌘I) and a message: each slides, fades and sharpens
- [ ] Press Return on `1/0`: one nudge and a red tint. Press Return on `2+2`: a pulse runs round the border
- [ ] Each animation looks right in light and dark
- [ ] With Reduce Motion on, nothing slides, spreads, nudges or pulses
