# Spec: Calculating with uncertain values (±)

Status: draft for review, 15 Dec 2026. Phase 4 feature. Task cards: `tasks/todo-uncertainty.md`. No code yet.

## Goal

Help with lab work, estimates and budgets by showing how measurement error carries into a result. Calculation only: no graph bands, no breakdown of which input contributes what.

## What the user does

Type `12.0 ± 0.2` and press Enter. Quadra answers `12.00 ± 0.20`. Then `(12.0 ± 0.2) * (3.0 ± 0.1)` gives `36.0 ± 1.3`.

- **Ways to type ±:**
  - `±`, which the Mac types with ⌥⇧=
  - `+/-`
  - `+-` (see decision D1)
  - the Insert ± command, Calculator ▸ Insert ± (⌥⌘=). It inserts the template `□ ± □`, or ` ± □` right after a number
- **Percent uncertainty:** `12 ± 5%` means 5% of 12, so it gives `12.00 ± 0.60` (D2).
- **What ± binds to:** ± binds tighter than × and ÷, and looser than powers and unary minus. So `2*12±0.2` is `2*(12±0.2)`, `-12 ± 0.2` is `(−12) ± 0.2`, and `12 ± 0.2^2` is `12 ± 0.04`.
- **What can follow ±:** a number, a constant expression, or a plain variable. It can't be another uncertain value.
- **Where it works:**
  - `+ − × ÷`, powers and roots
  - `ln`, `log`, `exp`
  - trig, inverse trig and hyperbolic functions
  - `abs`
  - variables (`x = 12 ± 0.2`) and `ans`
  - Algebra, Trigonometry and Calculus modes, and Notes

## Method

Standard first-order (linear) propagation, treating separate inputs as independent.

- **Each ± becomes a source:** every ± typed into an expression is its own source k, with a mean μₖ and an uncertainty σₖ.
- **Results carry their sources:** a result keeps its value and its sensitivity to each source, ∂f/∂k. Its uncertainty is σ = √Σ(∂f/∂k · σₖ)².
- **Variables and `ans` keep their sources,** so the same measurement used twice stays correlated:
  - with `x = 12 ± 0.2`, `x − x` gives `0 ± 0`
  - `x*x` gives `144.0 ± 4.8` (2·12·0.2)
  - `(12 ± 0.2)*(12 ± 0.2)` gives `144.0 ± 3.4`, because those are two separate measurements
- **How the slopes are found:** sensitivities are worked out numerically, by nudging each source slightly around its mean. This reuses the existing evaluator, so degrees versus radians and every supported function behave as they already do.

**Help note** (Help ▸ Calculating with ±): "± uses standard linear error propagation. Each ± you type counts as an independent measurement; a variable or ans keeps track of which measurements it came from, so x − x is 0 ± 0. The estimate assumes the uncertainty is small compared with how fast the result changes; Quadra warns you when it isn't."

## How answers look

- **Rounding:** the uncertainty is rounded to 2 significant figures, and the value is rounded to the same decimal place.
  - `0.2` becomes `12.00 ± 0.20`
  - `0.0123` becomes `… ± 0.012`
  - `1234` becomes `123500 ± 1200`
- **Very large or very small numbers** (|value| ≥ 10⁶ or < 10⁻³, not zero) share one exponent: `(1.200 ± 0.030)×10^-7`.
- **Zero uncertainty:** `12 ± 0` gives `12 ± 0`, with the value shown as Quadra shows it today.
- **Detail line:** shows the relative uncertainty, e.g. `±1.7%`, plus any warning.
- **Exact and Approximate:** a ± answer is always a decimal. The Exact setting and the ≈ button leave it alone (D3).
- **Decimal separator:** input uses a dot, like everywhere else in Quadra, because the comma separates function arguments. `12,0 ± 0,2` fails with "Use a dot for decimals: 12.0 ± 0.2". Answers use a dot too.
- **VoiceOver:** reads the answer as "12.00 plus or minus 0.20".
- **Copying:**
  - Copy Result gives `12.00 ± 0.20`
  - Copy with expression gives `(12.0 ± 0.2) * 3 = 36.0 ± 1.3`
  - Copy as LaTeX gives `36.0 \pm 1.3`
- **History and Notes:** both keep the ± answer. In Notes, a `total` line adds ± lines up, keeping track of shared sources.

## Edge cases

| Case | Result |
|------|--------|
| Negative uncertainty, `12 ± -0.2` | Error: "The ± part can't be negative. Use 12 ± 0.2" |
| Zero uncertainty | Allowed: `12 ± 0` |
| Dividing by a range that includes 0, `1/(0.1 ± 0.5)` | `10 ± 50` with the warning "Dividing by a range that includes 0, so the ± is unreliable" |
| Divide by exactly 0, `1/(0 ± 0.1)` | Error: "Division by zero." (unchanged) |
| Near a domain edge, `√(0.01 ± 0.02)` or `ln(0.1 ± 0.2)` | The answer, plus the warning "The range goes past where √ is defined, so the ± is only a rough guide" |
| Strongly curved over the range | The warning "The result curves a lot over this range, so the ± is only a rough guide". It shows when the second-order term is over 10% of the linear one |
| Subtracting close numbers, `(1000000.3 ± 0.1) − (1000000.1 ± 0.1)` | `0.20 ± 0.14`. The rounding to the uncertainty hides floating-point noise |
| Large or small values, scientific notation | Shared exponent as above; inputs like `6.02×10^23 ± 0.05×10^23` work |
| Degrees and radians | σ is in the current angle unit: `sin(30 ± 1)` in DEG gives `0.500 ± 0.015`; `sin(0.5 ± 0.01)` in RAD gives `0.4794 ± 0.0088` |
| A complex result | Error: "± works with real numbers only" |
| Operations not supported yet | A clear error rather than a silently dropped range: "± doesn't work with floor yet" |

The operations not supported yet:
- `floor`, `ceil`, `round`, `sign`, `min`, `max`, `!`
- `re`, `im`, `conj`, `arg`
- `d/dx`, `∫`, `lim`, `Σ`, `Π`
- equations and inequalities (solving, true/false)
- graphing
- unit and currency conversions

## Existing behaviour

Results without ± don't change, and all existing tests stay as they are. The one exception, if you agree, is `+-` (D1).

## Decisions taken while you were away (change any of these)

- **D1 `+-`:** accepted as ±, as you asked. This changes `5+-3` from `2` to `5 ± 3`. The alternative is to accept only `±` and `+/-`, which leaves every old result unchanged.
- **D2 `12 ± 5%`:** means 5% of 12 (relative), which is what budgets and spec sheets mean. The alternative is plain ÷100 (± 0.05).
- **D3 Exact and ≈:** both leave ± answers alone, since the ± rounding already decides the digits.
- **D4 Shortcut and template:** ⌥⌘= for Insert ±, which inserts the `□ ± □` template. ⌥⇧= already types ± on most Mac keyboards. The template isn't in the Library, because `Toolbar.swift` can't grow until T7 splits it.
- **D5 Comma decimals:** a clear error rather than reading commas as decimals, because the comma already separates function arguments in Quadra.
- **D6 Slopes found numerically,** reusing the evaluator, rather than a second evaluator for uncertain numbers. That's less code and covers every function at once.

## Acceptance

- **Unit tests against hand-worked examples** for:
  - each operation: + − × ÷, a power, √, ln, log, exp, sin in DEG and RAD
  - the correlation cases: x − x, x·x, ans
  - formatting
  - every edge case above
- **Every existing test passes unchanged.**
- **The bar is met:**
  - `Scripts/check.sh` passes
  - no file over 400 lines, and the exception files don't grow
  - no new `try!` or `fatalError`
