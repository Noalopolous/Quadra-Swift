# Constraints

The quality bar for Quadra. Every change is checked against it.

Status: **approved by Noalopolous, 14 Dec 2026**. Owner: Noalopolous.

How to check:
- `Scripts/check.sh fast` after each edit (a few seconds).
- `Scripts/check.sh` before calling a task done (builds and tests, about a minute).

Tightening this file can happen quietly. Loosening it needs your explicit OK, in its own commit, never in the same commit as the change that was failing.

## Floor (always enforced, no setup needed)

These are checked on the lines a change adds, by `Scripts/check.sh fast`.

- No new `try!`, `fatalError(` or `preconditionFailure(` in `Sources/`. A crash loses the user's work, so errors are handled or shown.
- No empty `catch {}` anywhere. A silent failure is worse than a visible one.
- No disabled tests (`.disabled`, `withKnownIssue`), and no deleted test files without a reason in the commit message.
- No new suppressions: `// swiftlint:disable`, `#warning` or `@available(*, deprecated)` used to silence an error.
- This file is not weakened to make a change pass. The script flags any edit to it for review.

## Enforced with numbers

| Dimension | Rule | Why this number | Checked by | Runs at |
|-----------|------|-----------------|------------|---------|
| Build warnings | 0 in a release build | There are 0 today, so holding 0 costs nothing and catches new problems early | `Scripts/check.sh` (counts `warning:` in `swift build -c release`) | task end |
| Tests | All pass | The bar for anything that runs | `Scripts/test.sh` | task end |
| Engine test coverage | Line coverage of `Sources/CalcEngine` ≥ **92.0%**, and never more than 0.5% below the recorded value | Measured 92.6% today (it varies by about 0.1% between runs). A ratchet: hold the line, don't invent a target | `Scripts/check.sh` (llvm-cov) | task end |
| File length | No file in `Sources/` over **400 lines**, except the dated exceptions below, which may not grow | About one screenful of structure per file; today's three big files are where changes get risky | `Scripts/check.sh fast` | every edit |
| Text contrast | Main text and grey text on the window background and on cards meet **WCAG AA, 4.5:1**, in both themes | WCAG AA is the external standard for body text | `Scripts/check.sh fast` (WCAG formula on the colours in `Theme.swift`) | every edit |
| Idle CPU | Quadra uses **≤ 3%** of a core when its window is visible and nothing is happening, with the shimmer running and with the graph docked | A calculator left open shouldn't drain the battery. Measured 0.0% after the T11 fix | `Scripts/check.sh cpu` (Quadra running, left idle) | task end, for any change to views or animation |

## Written rules (checked by hand until tooling exists)

| Dimension | Rule | How it's checked |
|-----------|------|------------------|
| Reduce Motion | With Reduce Motion on, nothing animates for decoration: shimmer, pop-in, crossfade and graph sweep. Movement the user starts, like scrolling, is fine | Manual: turn on System Settings → Accessibility → Display → Reduce Motion, use the app. Planned in task T9 |
| Accessibility labels | Every control has a spoken VoiceOver name that says what it does | Manual VoiceOver pass, T9 |
| App logic tests | Logic without UI (tabs, history, typing rules, rate parsing) lives in `QuadraCore` and has tests, changed lines included | Code review. Becomes a coverage number once `QuadraCore` exists (T4) |
| Secrets | No API keys or tokens in source | Code review. Optional tool: `gitleaks dir . --redact` (not installed) |

## Measured, not yet enforced

| Metric | Today (14 Dec 2026) | Target | Plan |
|--------|---------------------|--------|------|
| Grey text on key colours | 4.04:1 (dark, on control keys), 3.10:1 (light, on control keys) | ≥ 4.5:1 wherever grey text sits on a key | Check where it's used, then fix in T9 |
| App-layer test coverage | 0% (the app target can't be tested yet) | Changed lines ≥ 80% once `QuadraCore` exists | T4 and T5 |

## Exceptions

| ID | Rule | Path | Limit | Reason | Owner | Expires |
|----|------|------|-------|--------|-------|---------|
| E1 | file length | `Sources/Quadra/GraphView.swift` | 1124 | Split planned in T6 | Noalopolous | 2027-03-14 |
| E2 | file length | `Sources/Quadra/ContentView.swift` | 506 | Split planned in T8 | Noalopolous | 2027-03-14 |
| E3 | file length | `Sources/Quadra/Toolbar.swift` | 518 | Split planned in T7 | Noalopolous | 2027-03-14 |

An exception's limit can only go down. Remove its row when the file is split.

## Not included, and why

- **Lighthouse, axe, bundle size:** these are for web apps. Quadra is a native Mac app.
- **Dependency scanning:** Quadra has no third-party packages.
- **Automated UI tests:** these need Xcode, which isn't installed. UI behaviour is checked by hand against `SPEC.md`.
