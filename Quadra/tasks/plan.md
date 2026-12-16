# Implementation Plan: Quadra rebuild and refresh

Source spec: none yet. Task 3 writes `SPEC.md` describing today's behaviour, and every later task is checked against it.

## Overview

Quadra works, but it grew one request at a time.
- There is no version control.
- Only the maths engine is tested.
- A few files have become catch-alls.

This plan is a staged rebuild: keep the app working at every step, and add the safety nets first. Then reshape the code, run focused audits (accessibility, security, performance), and only then add the new features you choose.

Each phase names the agent-skills it uses, so the work follows the same process each time.

## Where things stand (survey, 14 Dec 2026)

| Area | Today | Concern |
|------|-------|---------|
| Version control | None | A rebuild with no undo |
| Maths engine (`CalcEngine`, ~2,700 lines) | 54 tests, all passing | Good base. Keep it, extend its tests |
| App logic (`Models.swift`: tabs, submit, history, carrying on from the answer) | In the executable target, so it can't be tested | Rules that break silently |
| Typing rules (`ExpressionField.swift`: □ placeholders, wrapping a selection, `ans` continuation) | Mixed into AppKit code | Hard to test, easy to break |
| `GraphView.swift` | 1,129 lines in one view | Hard to change safely |
| `Toolbar.swift` | Toolbar, currency download, Library, Units, theme switch and crossfade together | Six features in one file |
| Network | Currency rates from frankfurter.dev; force-unwrapped URL; status code and values not checked | Small hardening gaps |
| Animations | Shimmer redraws at 30 fps, plus a timer | Check the power cost |
| Accessibility | About 25 labels or help tags; some keypad keys may read oddly in VoiceOver | Needs a real audit |
| Build | Command Line Tools only (no Xcode), so no UI-test target | UI checks stay manual or screenshot-based |
| Settings | 16 saved settings under the old bundle id `local.claudecalc` | Renaming the id loses settings unless migrated |

## Architecture decisions

- **Keep native SwiftUI and AppKit, and keep `CalcEngine` as it is.** The engine is the most tested and most reliable part. Rewriting it adds risk and gains nothing.
- **Add a third target, `QuadraCore`.** It holds app logic with no UI, such as tab state and typing rules. The app target becomes thin views over it, and `QuadraCore` gets unit tests.
- **Slice vertically and change behaviour last.** Phases 1 and 2 move code without changing what the user sees. Phases 3 and 4 change behaviour, each change with its own test.
- **Git from the first task.** Every task ends in one commit, so any step can be undone.

## Dependency graph

```
Git baseline (T1)
  └── CONSTRAINTS.md quality bar (T2) + SPEC.md current behaviour (T3)
        └── QuadraCore target + tests (T4, T5)
              ├── Split GraphView (T6)  ┐
              ├── Split Toolbar (T7)    ├── can run in parallel, separate files
              └── Split ContentView (T8)┘
                    └── Audits: accessibility (T9), network hardening (T10), performance (T11)
                          └── New features (T12+), chosen with you
                                └── Review, docs, release (T13–T15)
```

## Task list

Full task cards, with acceptance criteria, checks and files, are in `tasks/todo.md`.

### Phase 0: Safety net
- [x] T1: Put the project under git with a clean baseline commit. *(git-workflow-and-versioning)*
- [x] T2: Agree a written quality bar in `CONSTRAINTS.md`. *(constraint-driven-development, needs your input)*
- [ ] T3: Record current behaviour in `SPEC.md`. *(spec-driven-development, documentation-and-adrs)*

### Checkpoint A
Git is set up, the bar is agreed, the spec has been reviewed with you, and the 54 tests pass.

### Phase 1: Make the app logic testable
- [ ] T4: Move tab, history and submit logic into a `QuadraCore` target, with tests. *(test-driven-development, incremental-implementation)*
- [ ] T5: Pull the typing and placeholder rules out of AppKit into `QuadraCore`, with tests. *(test-driven-development)*

### Checkpoint B
All tests pass, including the new ones. The app looks and behaves exactly as before; compare screenshots with Checkpoint A.

### Phase 2: Reshape the code, with no visible change
- [ ] T6: Split `GraphView.swift` into chart, info card, calculus controls and gestures. *(code-simplification)*
- [ ] T7: Split `Toolbar.swift` into one file per feature. *(code-simplification)*
- [ ] T8: Move window and dock helpers out of `ContentView.swift`. *(code-simplification)*

### Checkpoint C
No file over about 400 lines, tests pass, and the screenshots match.

### Phase 3: Audits and fixes
- [ ] T9: Accessibility audit and fixes. *(accessibility-auditor agent + accessibility-engineering)*
- [ ] T10: Harden the currency download. *(security-auditor agent + security-and-hardening)*
- [x] T11: Measure and trim animation power use. *(performance-optimization)*

### Checkpoint D
Audit findings are fixed or written down as accepted, and you have reviewed them.

### Phase 4: New features
- [ ] T12: Calculate in any app (macOS Services): built and committed (T12a–d); the in-app checklist (T12e) needs a person, spec in `SPEC-services.md`, sub-tasks T12a–e. Started before Checkpoint D at your request. *(spec-driven-development → incremental-implementation, test-driven-development)*

### Phase 5: Finish
- [ ] T13: Full code review of the rebuild. *(code-reviewer agent + code-review-and-quality)*
- [ ] T14: README, plus decision records for the key choices. *(documentation-and-adrs)*
- [ ] T15: Release build, version number and changelog. Also decide on renaming the bundle id. *(shipping-and-launch, deprecation-and-migration)*

### Checkpoint E: Complete
Everything in SPEC.md still works, the CONSTRAINTS.md bar is met, and you have approved the release.

## Parallel work

T6, T7 and T8 touch separate files once T4 and T5 are done, so they can run in separate sessions. T9, T10 and T11 are also independent of each other. Everything else runs in order.

## Risks and mitigations

| Risk | Impact | Mitigation |
|------|--------|------------|
| Moving code changes behaviour without anyone noticing | High | Phases 1–2 change no behaviour; SPEC.md checklist and screenshot comparison at each checkpoint |
| No Xcode means no automated UI tests | Medium | Push logic into `QuadraCore`, where it can be tested; keep views thin; check the UI with screenshots |
| Renaming the bundle id loses saved settings | Medium | Keep `local.claudecalc`, or copy old settings across on first launch (T15) |
| The test setup depends on the Command Line Tools path in `Package.swift` | Low | Record it in the README; if Xcode is installed later, switch to its toolchain |
| The currency service changes or goes down | Low | Cached rates fall back cleanly (T10) |
| Scope creep in Phase 4 | Medium | Each feature gets its own short spec and task cards before any code |

## Open questions (your input needed)

1. **What should change for users?** New features, removals, or a redesign? This decides Phase 4, and whether Phases 1–3 are enough on their own.
2. **How strict should the quality bar be?** For example: must every engine and core function be tested, any file-size limit, any idle CPU limit? (T2 offers sensible defaults if you'd rather not choose.)
3. **Bundle id:** keep `local.claudecalc`, or rename it to something like `com.yourname.quadra`, with settings carried over?
4. **Xcode:** is installing it an option? It would allow real UI tests and signed release builds.
