# Performance log

Every attempt is recorded, kept or reverted, so a dead idea isn't tried twice.
Measure with `Scripts/check.sh cpu`: the average of 5 `top` samples over 10 s, Quadra left idle.

## Idle CPU (task T11, 14 Dec 2026)

Baseline: 32–33% of a core on a fresh launch; 70–90% on 13 Dec, measured in a different window state. The profile showed almost no time in Quadra's own code; it went into SwiftUI redrawing every frame (RenderBox).

| Idea | Baseline → Result | Verdict | Why |
|---|---|---|---|
| Turn off the border's blurred glow | 32% → 35–38% | reverted | Within noise. The blur wasn't the cost |
| Turn off the border shimmer (diagnostic) | 32% → 10–11% | diagnostic only | The border's SwiftUI TimelineView redraw cost about 22 points |
| Turn off the text shimmer (diagnostic) | 32% → 30% | diagnostic only | The text timer cost about 10 points on its own |
| Border as Core Animation layers (gradient bands slid by `CABasicAnimation`) | 32% → 12%; border alone 0.0% | **kept** | The system's render server moves it, so there's no per-frame app work. WindowServer +0.1–0.4% (2.1% → 2.2%, measured while the Mac was quiet) |
| Text shimmer as a Core Animation band blended over the field (multiply in dark, screen in light) instead of a 30 fps text-colour timer | 12% → 0.0% | **kept** | No per-frame app work. Its WindowServer cost could not be measured cleanly: the Claude app was redrawing at the same time and WindowServer swung 24–39% with Quadra closed. Re-measure when the Mac is quiet |
| Final, graph docked | 0.0% | — | Graph adds nothing while idle |

Guard: idle CPU ≤ 3% is now enforced in CONSTRAINTS.md (`Scripts/check.sh cpu`).
