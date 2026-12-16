# Quadra rebuild: tasks

Plan and reasoning: `tasks/plan.md`.

Commands used in the checks:
- Tests: `Scripts/test.sh`
- Build: `Scripts/build-app.sh`
- Relaunch: `pkill -x Quadra; open build/Quadra.app`

Definition of done for every task:
- Tests pass and the build is clean.
- There is one commit with a clear message.
- Anything that changes behaviour is noted in SPEC.md.

---

## Phase 0: Safety net

### Task 1: Git baseline
**Description:** Run `git init` and add a `.gitignore` covering `.build/`, `build/` and `.DS_Store`. Commit the project as it stands today, so every later step can be undone.

**Acceptance criteria:**
- [x] `git status` is clean after the first commit
- [x] Build outputs and `.DS_Store` are not tracked

**Verification:**
- [x] Tests pass: `Scripts/test.sh`
- [x] Build succeeds: `Scripts/build-app.sh`

**Dependencies:** None
**Files:** `.gitignore` (new)
**Scope:** XS

### Task 2: Quality bar (`CONSTRAINTS.md`)
**Description:** Agree the bar with you and write it down. Possible items: test rules for `CalcEngine` and `QuadraCore`, a file-size limit, warnings allowed, idle CPU, accessibility level, and Reduce Motion respected. Later tasks are checked against it.

**Acceptance criteria:**
- [x] Each item has a number or a yes/no rule
- [x] You have approved it

**Verification:**
- [x] Manual: read through it with you

**Dependencies:** T1
**Files:** `CONSTRAINTS.md` (new)
**Scope:** XS

### Task 3: Current-behaviour spec (`SPEC.md`)
**Description:** List every feature Quadra has today, each as something that can be checked. Cover:
- the modes, tabs and Notes
- typing rules: □ placeholders, carrying on with `ans`, history recall with ↑ and ↓
- Exact and Approximate
- the Library, Units and currency
- the Copy menu and Window menu (Keep on Top, Compact Mode)
- the graph: docked or popped out, info card, overlays, asymptotes, calculus tools
- the light/dark switch, the shimmer and the pop-in
- the keyboard shortcuts

**Acceptance criteria:**
- [ ] Every toolbar item, mode and menu command appears
- [ ] Each entry can be checked by hand in under a minute

**Verification:**
- [ ] Manual: go through the app with the spec and tick off each entry

**Dependencies:** T1
**Files:** `SPEC.md` (new)
**Scope:** S

## Checkpoint A
- [ ] The 54 tests pass and the build is clean
- [ ] Review CONSTRAINTS.md and SPEC.md with you before Phase 1
- [ ] Save baseline screenshots of the calculator, the graph docked, the graph popped out, and light mode

---

## Phase 1: Make the app logic testable

### Task 4: `QuadraCore` target for tab logic
**Description:** Add a `QuadraCore` library target. Move into it the logic of `CalcTab` and `HistoryEntry` that has no UI, such as submit, clear, history recall, `continuesFromAnswer` and approximate-next. The app target keeps only views and wiring.

**Acceptance criteria:**
- [ ] `Quadra` depends on `QuadraCore`; `QuadraCore` imports no SwiftUI or AppKit
- [ ] New tests cover: submit saves to history, an operator after a result carries on from `ans`, ↑ and ↓ walk the history, clear resets
- [ ] The app behaves the same

**Verification:**
- [ ] Tests pass: `Scripts/test.sh`, now including the `QuadraCoreTests` suite
- [ ] Build succeeds
- [ ] Manual: the SPEC.md typing and history entries still pass

**Dependencies:** Checkpoint A
**Files:** `Package.swift`, `Sources/QuadraCore/*.swift` (new), `Sources/Quadra/Models.swift`, `Tests/QuadraCoreTests/*.swift` (new), `Scripts/test.sh`
**Scope:** M

### Task 5: Typing rules as plain, tested logic
**Description:** Pull the insertion rules out of `ExpressionFieldController` into one plain function in `QuadraCore`. It takes the text, the selection, the template and its flags, and returns the new text and selection. The AppKit field just calls it.

**Acceptance criteria:**
- [ ] Tests cover:
  - inserting `x^□` with nothing before the caret
  - wrapping a selection, e.g. `x+1` → `(x+1)^(□)`
  - Tab and Shift-Tab moving between placeholders
  - an operator on an empty field after a result giving `ans`
- [ ] `ExpressionField.swift` contains no editing rules, only calls

**Verification:**
- [ ] Tests pass
- [ ] Manual: type with the keypad and the keyboard; placeholders and wrapping work as before

**Dependencies:** T4
**Files:** `Sources/QuadraCore/Editing.swift` (new), `Sources/Quadra/ExpressionField.swift`, `Tests/QuadraCoreTests/EditingTests.swift` (new)
**Scope:** S

## Checkpoint B
- [ ] All tests pass and the build is clean
- [ ] Screenshots match Checkpoint A
- [ ] Every SPEC.md entry still passes

---

## Phase 2: Reshape the code, with no visible change

### Task 6: Split `GraphView.swift`
**Description:** Split the 1,129-line view into focused files: the plot (chart, curves, asymptote layer), the info card (tabs and contents), the calculus controls, and gestures with snapping. Leave the drawing exactly as it is.

**Acceptance criteria:**
- [ ] No graph file over about 400 lines
- [ ] The graph looks and behaves the same, docked and popped out

**Verification:**
- [ ] Build succeeds and tests pass
- [ ] Manual: graph sin(x), 1/(x−2) and a calculus function. Check pan, zoom, hover snapping, every info-card tab, and the shading and tangent tools

**Dependencies:** Checkpoint B
**Files:** `Sources/Quadra/Graph/*.swift` (new), `Sources/Quadra/GraphView.swift`
**Scope:** M

### Task 7: Split `Toolbar.swift`
**Description:** Give each feature its own file: exchange rates, the Library, the unit converter, the light/dark switch and crossfade, and the toolbar buttons and menus.

**Acceptance criteria:**
- [ ] One feature per file
- [ ] The toolbar looks and behaves the same

**Verification:**
- [ ] Build succeeds and tests pass
- [ ] Manual: try every toolbar item, including the light/dark switch animation

**Dependencies:** Checkpoint B (can run alongside T6 and T8)
**Files:** `Sources/Quadra/Toolbar.swift`, plus new files for each feature
**Scope:** S

### Task 8: Tidy `ContentView.swift`
**Description:** Move the window sizing and dock animation helpers, and the tab bar, into their own files.

**Acceptance criteria:**
- [ ] `ContentView.swift` holds only the main layout
- [ ] Docking and undocking the graph animates as before

**Verification:**
- [ ] Build succeeds and tests pass
- [ ] Manual: dock and undock the graph, Compact Mode, add and close tabs

**Dependencies:** Checkpoint B (can run alongside T6 and T7)
**Files:** `Sources/Quadra/ContentView.swift`, `Sources/Quadra/TabBar.swift` (new), `Sources/Quadra/WindowAnimation.swift` (new)
**Scope:** S

## Checkpoint C
- [ ] No source file over about 400 lines, or each exception written down in CONSTRAINTS.md
- [ ] Screenshots match, all tests pass, and every SPEC.md entry passes

---

## Phase 3: Audits and fixes

### Task 9: Accessibility audit and fixes
**Description:** Run the accessibility-auditor agent across the app. Cover:
- VoiceOver names for every keypad key, e.g. "x to the power of", not "x□"
- full keyboard use
- contrast of the darker greys
- the graph's information for VoiceOver users
- Reduce Motion for the crossfade, shimmer and pop-in

Then fix what it finds.

**Acceptance criteria:**
- [ ] Every interactive control has a clear spoken name
- [ ] Text contrast meets WCAG AA (4.5:1) in both themes
- [ ] No animation runs with Reduce Motion on

**Verification:**
- [ ] Manual: VoiceOver walkthrough of the calculator and graph
- [ ] Contrast ratios worked out from `Theme.swift`

**Dependencies:** Checkpoint C
**Files:** `Keypad.swift`, `Theme.swift`, `Toolbar*`, `Graph/*`, `Effects.swift`
**Scope:** M

### Task 10: Harden the currency download
**Description:** Make the frankfurter.dev rate download safer:
- No force-unwrapped URL.
- Check the HTTP status.
- Reject rates that are missing, zero or negative.
- Set a timeout.
- Keep the cached rates when a download fails.

Use the security-auditor agent for a quick review of the whole app too, including saved data and the Library.

**Acceptance criteria:**
- [ ] A bad response (500 error, malformed JSON, a zero rate) leaves the cached rates in place
- [ ] Tests cover rate parsing and validation, done in `QuadraCore`

**Verification:**
- [ ] Tests pass
- [ ] Manual: currency conversion works online, and offline with a cache

**Dependencies:** Checkpoint C (can run alongside T9 and T11)
**Files:** `Sources/QuadraCore/ExchangeRates.swift`, `Sources/Quadra/…Rates view`, `Tests/QuadraCoreTests/RatesTests.swift`
**Scope:** S

### Task 11: Animation power use
**Description:** Measure Quadra's CPU use when idle, with the shimmer running, and during typing and graphing. Trim where needed:
- one shared clock instead of a timer per field
- pause the shimmer when the window isn't key
- a lower frame rate when idle

**Acceptance criteria:**
- [x] Idle CPU at or below the CONSTRAINTS.md limit (default: under 3% on Apple silicon)
- [x] The shimmer looks the same (close: the border now drifts along the edges instead of round the perimeter)

**Verification:**
- [x] Measure with `top -pid $(pgrep -x Quadra)` before and after; record both in the commit message

**Dependencies:** Checkpoint C (can run alongside T9 and T10)
**Files:** `Effects.swift`, `ExpressionField.swift`
**Scope:** S

## Checkpoint D
- [ ] Every audit finding fixed, or accepted with a reason
- [ ] All tests pass, and SPEC.md updated where behaviour changed
- [ ] Review with you before new features

---

## Phase 4: New features (decided together)

### Task 12: Calculate in any app (macOS Services)
Spec: `SPEC-services.md`. Started before Checkpoint D, at your request (15 Dec 2026). The engine logic goes in `CalcEngine`, where the tests and the coverage check already run; only a thin handler goes in the app.

Decisions you made:
- angle unit: the last one used, saved
- exact answers: a separate setting, off by default
- errors: a small floating message

#### T12a: Spike: a Service that runs with Quadra closed, with no window
**Description:** Prove the risky part first.
- Add an `NSServices` entry for Copy Answer to the Info.plist that `build-app.sh` writes.
- Register a services provider in `applicationWillFinishLaunching`.
- When Quadra is launched for a Service, detect it from `launchIsDefaultUserInfoKey` and stay hidden: no window, no Dock icon, no activation. Quit after 60 seconds idle.
- Add `Scripts/install-app.sh`, which copies the app to `~/Applications`, registers it, and runs `pbs -update`.
- At this stage Copy Answer uses the engine as it is.

**Acceptance criteria:**
- [x] Quadra: Copy Answer is registered after `Scripts/install-app.sh` (`pbs -dump` lists it). Seeing it in TextEdit's menu is left for you: computer use may not press or list Services items
- [x] With Quadra closed, the answer lands on the clipboard and no Quadra window or Dock icon appears (window list sampled every 50 ms), and the app you were in stays in front
- [x] Opening Quadra normally still shows the window and activates it, both from scratch and while it's running in the background

**Verification:**
- [x] Headless: `NSPerformService` from a small test tool, Quadra closed and open; quits by itself after 60 s idle
- [x] `Scripts/check.sh` passes; idle CPU 0.0%

**Findings:**
- macOS reports a Service launch as an ordinary one (`launchIsDefault` is true), and the launch Apple event is nil. The usable signal is that the Service request arrives before `applicationDidFinishLaunching`.
- So Quadra now starts as a background app (`LSUIElement`) and becomes a normal app only for an ordinary launch.
- Launching for a Service briefly makes Quadra the active app, so it hides itself straight away, which hands focus back.
- No helper app was needed.

**Fallback:** if the SwiftUI window can't be kept hidden, stop and bring you the option of a small background helper app inside the bundle.
**Dependencies:** None
**Files:** `Scripts/build-app.sh`, `Scripts/install-app.sh` (new), `Sources/Quadra/QuadraApp.swift`, `Sources/Quadra/Services.swift` (new)
**Scope:** S

#### T12b: QuickCalc: read the selection, calculate, format the answer (test-first)
**Description:** Add one pure function to `CalcEngine`. It takes the text, the options (exact, angle unit, decimal and grouping separators, rates) and the action, and returns either the new text, or a short error. It covers every rule in the spec's "Reading the selection", "Answers" and "Errors" sections.

**Acceptance criteria:**
- [x] A test for every case in the spec: empty, words, long, multi-line, trailing `=`, `0.1+0.2`, `1/3` exact and decimal, `1/0`, `2^2000`, `0/0`, `1e-7`, `$5*3`, `€20 to $`, mixed currencies, no rates, `3 kg`, `ans`, `x+1`, `1,234.5`, `1.234,5` and `1,5` in both regions, degrees and radians, Append formatting (17 tests)
- [x] Engine coverage stays ≥ 92.0% (93.2%)

**Verification:**
- [x] `Scripts/test.sh`, then `Scripts/check.sh`, run on a clean copy of the last commit plus these two files, because the uncertainty work was mid-edit in the shared folder

**Notes:**
- `ln(0)` keeps the engine's own message, "ln(0) is undefined", which is clearer than the spec's table.
- `sqrt(-1)` gives "The answer is undefined", as the spec says.

**Dependencies:** None (can be done alongside T12a)
**Files:** `Sources/CalcEngine/QuickCalc.swift` (new), `Tests/CalcEngineTests/QuickCalcTests.swift` (new)
**Scope:** M

#### T12c: All four commands, the floating message, and the saved angle unit
**Description:**
- Wire Replace, Append, Copy and Open to QuickCalc.
- Add a non-activating floating message for errors and "Copied …".
- Open in Quadra makes a new tab with the cleaned expression and brings Quadra forward.
- Save the angle unit when it changes, and start new tabs with it.

**Acceptance criteria:**
- [x] The four commands behave as in the spec's table, checked with `NSPerformService` with Quadra closed and open:
  - Replace returns `441`; Append returns `18*24.5 = 441`
  - Copy fills the clipboard and shows "Copied 441"
  - Open uses an untouched tab or makes a new one, and shows the window
- [x] On an error the clipboard is untouched, the Service reports failure, and the message shows (layer 25, about 2 s) with Quadra inactive
- [ ] Replace and Append don't appear for read-only text: macOS does this from `NSReturnTypes`; needs your eye (see T12e)
- [x] The angle unit is saved on toggle, new tabs start with it, and Services use it (`sin(90)` gives 1 in degrees, open and closed)

**Verification:**
- [ ] The manual checklist below (yours: computer use can't press Services items)
- [x] `Scripts/check.sh` (on a clean copy) and `Scripts/check.sh cpu` 0.0%

**Notes:**
- After a Service launch, SwiftUI doesn't create the calculator window, so Open in Quadra opens it through the Window menu's Calculator item.
- If you're busy in another app, macOS may leave Quadra's window just behind it. That's macOS's cooperative activation.

**Dependencies:** T12a, T12b
**Files:** `Scripts/build-app.sh`, `Sources/Quadra/Services.swift`, `Sources/Quadra/FloatingMessage.swift` (new), `Sources/Quadra/Models.swift`
**Scope:** M

#### T12d: Settings window and shortcut help
**Description:** Add a SwiftUI `Settings` scene (⌘,) with three things:
- the "Use exact answers in Services" toggle
- the line on assigning keyboard shortcuts
- a button that opens System Settings › Keyboard

**Acceptance criteria:**
- [x] Quadra › Settings… (⌘,) opens Settings, and the toggle changes what the Services return
- [x] System text colours in a grouped form; the switch and the button have VoiceOver names (the switch's label is set explicitly)

**Verification:**
- [x] Toggle the setting on, and Replace `1/3` gives `1/3`; off again, it gives `0.333333333333`. Left off, the default
- [ ] The "Open Keyboard Settings…" button wasn't clicked; it opens `x-apple.systempreferences:com.apple.Keyboard-Settings.extension`

**Dependencies:** T12c
**Files:** `Sources/Quadra/SettingsView.swift` (new), `Sources/Quadra/QuadraApp.swift`
**Scope:** XS

#### T12e: Manual checklist and wrap-up
Run each command in each app, with Quadra **closed** and then **open**:

| App | Replace | Append | Copy | Open | Error case leaves text alone |
|-----|---------|--------|------|------|-------------------------------|
| TextEdit | [ ] [ ] | [ ] [ ] | [ ] [ ] | [ ] [ ] | [ ] [ ] |
| Notes | [ ] [ ] | [ ] [ ] | [ ] [ ] | [ ] [ ] | [ ] [ ] |
| Mail (writing a message) | [ ] [ ] | [ ] [ ] | [ ] [ ] | [ ] [ ] | [ ] [ ] |
| Safari (text field) | [ ] [ ] | [ ] [ ] | [ ] [ ] | [ ] [ ] | [ ] [ ] |

Read-only text: Safari page text and a Mail message you're reading.
- [ ] Only Copy and Open are offered
- [ ] Copy works

This grid is yours to tick. Computer use may not press or list Services menu items, so I couldn't run the commands from these apps' menus.

Checked instead with `NSPerformService`, the same route the Services menu takes, with Quadra closed and open:
- Replace `18*24.5` → `441`
- Append `18*24.5 =` → `18*24.5 = 441`
- Copy `0.1+0.2` → clipboard `0.3`, with "Copied …" shown
- Open `sin(x) =` → a tab holding `sin(x)`
- `1/0` and `hello` → the Service reports failure, the clipboard is untouched, and the message shows
- The app you were in stays in front for Replace, Append and Copy
- Quadra quits 60 s after a background launch

Not checked:
- Safari and read-only text (Safari can only be granted read-only).
- Whether an app that gets a failed Replace leaves rich text untouched. The Service reports failure; with plain text the selection is the same either way.

Wrap-up:
- [x] `Scripts/check.sh` passes (on clean copies, because the uncertainty work shares the folder), and idle CPU is 0.0%
- [x] The behaviour is recorded in `SPEC-services.md` until T3 exists
- [x] One commit per sub-task

**Dependencies:** T12d

---

## Phase 5: Finish

### Task 13: Full code review
**Description:** Run the code-reviewer agent over everything that changed since the T1 baseline, then fix the important findings.

**Acceptance criteria:**
- [ ] No open findings rated important

**Verification:**
- [ ] Tests pass and the build is clean

**Dependencies:** Phase 4
**Scope:** S–M

### Task 14: Documentation
**Description:** Write a README covering build, test and run, the project layout, and the Command Line Tools note. Add short decision records for: keeping the engine, the `QuadraCore` split, and the shimmer technique.

**Acceptance criteria:**
- [ ] A newcomer can build and run the app from the README alone

**Dependencies:** T13
**Files:** `README.md`, `docs/adr/*.md`
**Scope:** S

### Task 15: Release
**Description:**
- Set a version number in `build-app.sh`.
- Write a changelog.
- Decide the bundle id. If it changes, copy the old `local.claudecalc` settings across on first launch.
- Make a final release build.

**Acceptance criteria:**
- [ ] The app shows the version in About
- [ ] Settings survive the update

**Verification:**
- [ ] Manual: install over the old copy and check theme, history and other settings are kept

**Dependencies:** T14
**Scope:** S

## Checkpoint E: Complete
- [ ] Every SPEC.md entry passes, the CONSTRAINTS.md bar is met, and you approve the release
