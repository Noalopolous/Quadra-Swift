# Uncertain values (±): tasks

Spec: `SPEC-uncertainty.md`. Phase 4 feature, planned 15 Dec 2026. Approved by Noalopolous on 15 Dec 2026, including D1 (`+-` reads as ±).

These cards are kept in their own file while the Services session owns `tasks/todo.md`. They move into `todo.md` as T13 once that session has finished. The current T13–T15 then become T14–T16.

**Order:** U0, then U1, U2, U3, U4. U0–U3 change only the engine, so they could start while the Services work is still running. U4 touches `Models.swift` and `QuadraApp.swift`, which the Services session is editing, so U4 waits until that session has landed.

**Definition of done for each card:**
- `Scripts/check.sh` passes
- one commit, staged by path
- the existing tests are unchanged and still pass

---

### U0: Move the lexer out of `Syntax.swift` (no behaviour change)
**Description:** `Syntax.swift` is at its exception limit (E4, 422 lines), so adding ± parsing would break the bar. Move the tokenizer into `Lexer.swift`, as E4 itself suggests.

**Acceptance criteria:**
- [x] Both files are under 400 lines (Syntax.swift 298, Lexer.swift 125), and the E4 row is removed from CONSTRAINTS.md (a tightening)
- [x] All tests pass unchanged (55)

**Verification:** `Scripts/check.sh`
**Dependencies:** None
**Files:** `Sources/CalcEngine/Syntax.swift`, `Sources/CalcEngine/Lexer.swift` (new), `CONSTRAINTS.md`
**Scope:** XS

### U1: Read ±, +/- and +- (test-first)
**Description:**
- The lexer reads `±`, `+/-` and `+-` as one ± token.
- The parser builds `.call("±", [value, uncertainty])`, binding tighter than × and ÷ and looser than ^.
- `a ± b%` becomes a relative uncertainty.
- Plain evaluation (graphs, solving, calculus) refuses ± with a clear message, rather than dropping it.
- LaTeX writes `\pm`.

**Acceptance criteria:**
- [x] Tests:
  - the precedence cases from the spec
  - `+/-` and `+-` give the same tree as `±`
  - `12,0 ± 0,2` gives the dot-decimal error
  - `12 ± -0.2` gives the negative-uncertainty error
  - LaTeX output
- [x] `5+-3` follows decision D1
- [x] Every existing test passes unchanged

**Verification:** `Scripts/test.sh`, `Scripts/check.sh`
**Dependencies:** U0
**Files:** `Sources/CalcEngine/Lexer.swift`, `Sources/CalcEngine/Syntax.swift`, `Sources/CalcEngine/Extras.swift` (LaTeX, 389 lines, so watch the 400 limit), `Tests/CalcEngineTests/UncertaintyTests.swift` (new)
**Scope:** S

### U2: Propagation with tracked sources (test-first)
**Description:**
- Each ± in an input becomes a source with a mean and σ.
- Uncertain variables and `ans` store their value plus their sensitivity to each source, kept beside `CalcSession.variables`.
- Evaluation replaces sources and uncertain variables with their linear form, finds each sensitivity numerically with the existing evaluator, and combines them as √Σ(∂f/∂k·σₖ)².

**Acceptance criteria:**
- [x] Hand-worked tests, rounded to 2 significant figures:

| Input | Expected |
|-------|----------|
| `(12.0±0.2)+(3.0±0.1)` | `15.00 ± 0.22` |
| `(12.0±0.2)−(3.0±0.1)` | `9.00 ± 0.22` |
| `(12±0.2)*(3±0.1)` | `36.0 ± 1.3` |
| `(12±0.2)/(3±0.1)` | `4.00 ± 0.15` |
| `(2±0.1)^3` | `8.0 ± 1.2` |
| `√(16±0.4)` | `4.000 ± 0.050` |
| `ln(10±0.5)` | `2.303 ± 0.050` |
| `log(100±5)` | `2.000 ± 0.022` |
| `exp(1±0.1)` | `2.72 ± 0.27` |
| `sin(30±1)`, DEG | `0.500 ± 0.015` |
| `sin(0.5±0.01)`, RAD | `0.4794 ± 0.0088` |

- [x] Correlation tests:
  - with `x = 12 ± 0.2`, `x − x` gives `0 ± 0`, and `x*x` gives `144.0 ± 4.8`
  - `(12±0.2)*(12±0.2)` gives `144.0 ± 3.4`
  - `ans` carries on: `x*2`, then `ans − 2x`, gives `0 ± 0`
- [x] Engine coverage stays ≥ 92.0%

**Done early, from U3:** the operations without a slope (`floor`, `ceil`, `round`, `sign`, `min`, `max`, `!`, `re`, `im`, `conj`, `arg`, `gcd`, `lcm`, `mod`, `nCr`, `nPr`, calculus) now refuse ±. Unit conversions, equations, comparisons and graphs refuse it too. Before this, `floor(12 ± 0.2)` gave `0 ± 5000`.

**Verification:** `Scripts/test.sh`, `Scripts/check.sh`
**Dependencies:** U1
**Files:** `Sources/CalcEngine/Uncertainty.swift` (new), `Sources/CalcEngine/Calculator.swift`, `Tests/CalcEngineTests/UncertaintyTests.swift`
**Scope:** M

### U3: Formatting, warnings and unsupported operations (test-first)
**Description:**
- Formatting: the uncertainty to 2 significant figures, the value to the same decimal place, a shared exponent for very large or small values, and the relative % in the detail line.
- Warnings:
  - dividing by a range that includes 0
  - the range crossing a domain edge (√, ln, log, asin, acos)
  - strong curvature: the second-order term over 10% of the linear one
- Clear errors for complex results and for every operation the spec lists as not supported yet, including unit conversions.

**Acceptance criteria:**
- [ ] Tests for every row of the spec's edge-case table, and for the formatting examples: `0.0123`, `1234`, `12 ± 0`, `(1.200 ± 0.030)×10^-7`, and the close-numbers subtraction `0.20 ± 0.14`
- [ ] Results without ± are byte-for-byte unchanged (all existing tests pass)

**Verification:** `Scripts/test.sh`, `Scripts/check.sh`
**Found in U2 and added here:** with ± binding tighter than ×, `6.02×10^23 ± 0.05×10^23` currently reads as `6.02 × (10^23 ± 0.05) × 10^23`. Treat `a×10^n` next to ± as one number, as the spec promises.

**Dependencies:** U2
**Files:** `Sources/CalcEngine/Uncertainty.swift`, `Sources/CalcEngine/UncertaintyFormat.swift` (new, if `Uncertainty.swift` nears 400 lines), `Sources/CalcEngine/Extras.swift` (Units refuses ±), `Tests/CalcEngineTests/UncertaintyTests.swift`
**Scope:** M

### U4: The app: Insert ±, VoiceOver, copying, history, Notes, help
**Description:**
- Calculator ▸ Insert ± (⌥⌘=) inserts the `□ ± □` template, or ` ± □` after a number.
- VoiceOver reads ± answers as "plus or minus".
- Copy Result, Copy with expression and Copy as LaTeX include the range.
- History keeps ± answers.
- Exact and ≈ leave ± answers alone.
- In Notes, a `total` line adds ± lines up, keeping shared sources.
- A new Help ▸ Calculating with ± note.
- `ContentView.swift` and `Toolbar.swift` (exceptions E2 and E3) must not grow, so new UI goes in new files.

**Acceptance criteria:**
- [ ] ⌥⌘= inserts the template, and Tab moves between its □ placeholders
- [ ] VoiceOver says "plus or minus" on a ± answer
- [ ] Each copy style includes the range
- [ ] History and Notes show ± answers, and a Notes total of two ± lines is correct
- [ ] Notes total test, in the engine: `(Notes.evaluate)` with two ± lines

**Verification:**
- [ ] `Scripts/check.sh` and `Scripts/check.sh cpu`
- [ ] Manual: type `12.0 ± 0.2`, `+/-` and `+-`, try each copy style, run VoiceOver over the answer, use Notes with a total, recall history with ↑, and try DEG and RAD trig

**Dependencies:** U3, and the Services session landed
**Files:** `Sources/Quadra/QuadraApp.swift`, `Sources/Quadra/Models.swift`, `Sources/Quadra/UncertaintyHelp.swift` (new), the result view's accessibility label (line-neutral in `ContentView.swift`), `Sources/CalcEngine/Extras.swift` (Notes total)
**Scope:** M

## Checkpoint
- [ ] Every row of the spec's tables is checked, either by a test or by the manual list
- [ ] `Scripts/check.sh` passes, and no exception file has grown
- [ ] You review the result, including decision D1 (`+-`)
