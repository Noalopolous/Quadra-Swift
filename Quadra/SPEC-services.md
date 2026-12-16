# Spec: Calculate in any app (macOS Services)

Status: built, 15 Dec 2026 (T12a–d). Phase 4 feature, task T12 in `tasks/todo.md`. The checks in other apps (T12e) are still open.

## Goal

Do quick maths where you're already typing, without switching apps. Select `18*24.5` in any app, open the Services menu (or right-click › Services), and pick a Quadra command.

## Commands

| Menu name | What happens | Quadra comes to the front? | Shown when |
|-----------|--------------|----------------------------|------------|
| Quadra: Replace with Answer | The selection becomes `441` | No | The selection is editable text |
| Quadra: Append Answer | The selection becomes `18*24.5 = 441` | No | The selection is editable text |
| Quadra: Copy Answer | `441` goes on the clipboard and a message says "Copied 441" | No | Any text selection, read-only included |
| Quadra: Open in Quadra | A new tab opens with `18*24.5` in the field, ready to edit or graph | Yes | Any text selection |

- **Read-only text:** macOS hides Replace and Append when the selection can't be changed, because those two declare a return type. Copy and Open still work there.
- **Quadra closed:** macOS launches Quadra in the background to run the command. Quadra's Info.plist marks it a background app (`LSUIElement`), and it becomes a normal app with a Dock icon only when opened normally or by Open in Quadra. For Replace, Append and Copy no window appears and there is no Dock icon. Quadra quits by itself after 60 seconds with nothing to do, unless you've opened a window in the meantime.
- **Quadra open:** the commands run in the running app. The selected tab is left alone.

## Answers

- **Default:** a plain decimal with up to 12 significant digits and noise rounded away, e.g. `0.1+0.2` gives `0.3` and `1/3` gives `0.333333333333`.
- **Exact setting:** a new setting, "Use exact answers in Services", off by default and separate from the in-app Exact Answers toggle. When it's on, the exact form is used where one exists: `1/3`, `√2`, `π/3`. Otherwise the decimal is used.
- **Decimal separator:** follows the Mac's region. With a comma-decimal region, the answer is `0,3`. Answers never get thousands separators.
- **Very large or small numbers:** whole numbers below 10¹⁵ are written out in full. Anything else is written as `1.5×10^20`, as Quadra shows it today.
- **Units and currency:** these stay on the answer. `5 km to mi` gives `3.10685596119 mi`, and `$5*3` gives `$15`.
- **Angles:** Quadra uses the angle unit you last chose in the app. Quadra now remembers this between launches, and new tabs start with it.

## Reading the selection

1. **Whitespace and length:** spaces and line breaks around the selection are trimmed. A selection over 500 characters fails with "That's too long to calculate".
2. **Multi-line:** more than one non-empty line fails with "Select one calculation at a time".
3. **Trailing equals:** a trailing `=` is ignored. `18*24.5 =` calculates, and Append writes `18*24.5 = 441`, without doubling the `=`.
4. **Number separators**, read by the Mac's region:
   - In a dot-decimal region (such as the US or UK), `1,234.5` reads as 1234.5. A comma that isn't between groups of three digits fails with "Unclear number: 1,5".
   - In a comma-decimal region (such as Germany or France), `1.234,5` reads as 1234.5 and `1,5` reads as 1.5.
5. **Scientific notation:** `1e-7` and `2.5E3` mean ×10ⁿ. Inside the app, `1e-7` still means 1·e − 7.
6. **Currency symbols:**
   - `$ € £ ¥` before or after a number are read as USD, EUR, GBP and JPY in conversions: `€20 to $`.
   - Without a conversion, one symbol used throughout is kept on the answer: `$5*3` gives `$15`.
   - Mixing symbols fails with "Mixed currencies: add a conversion, e.g. 20 EUR to USD".
7. **Units without a conversion,** e.g. `3 kg + 2 kg`, fail with "Quadra can convert units (3 kg to lb) but not calculate with them".
8. **Variables:** `ans`, `x` and any other names don't exist outside a Quadra tab. They fail with "ans only exists inside a Quadra tab", or "Not a calculation" when the text is mostly words.

## Errors

- **The selection is never changed on an error,** and nothing is written to the clipboard.
- **How errors show:** a small floating message near the top of the screen fades after about 2 seconds. It never takes focus or brings Quadra forward. Copy Answer shows "Copied 441" the same way.
- **Messages** are short and plain:

| Case | Message |
|------|---------|
| Empty selection, only spaces | Select a calculation first |
| Words, not maths | Not a calculation |
| Divide by zero | Can't divide by zero |
| Overflow (`2^2000`) | The answer is too large |
| Undefined (`√-1`, no real answer) | The answer is undefined |
| A function outside its domain (`ln(0)`) | The engine's message, e.g. "ln(0) is undefined" |
| Currency, no rates cached and offline | Exchange rates aren't available offline yet |
| Anything else | The engine's own message, if short; otherwise "Couldn't calculate that" |

## Settings and help

- **New Settings window (Quadra › Settings…, ⌘,):** it holds one toggle, "Use exact answers in Services".
- **Shortcut help line:** "Give these commands keyboard shortcuts in System Settings › Keyboard › Keyboard Shortcuts › Services › Text." A button opens that page.

## Out of scope

- Calculating with units (`3 kg + 2 kg`).
- Multi-line totals (Notes mode already does this).
- Using a tab's `ans` or variables.
- Services for images or files.
- Signing or notarising.

## Known limits

- **Underflow:** a result too small for a Double (`10^-400`) shows `0`.
- **Applications folder:** macOS only lists Services for apps it has registered. During development, `Scripts/install-app.sh` copies the app to `~/Applications` and refreshes the Services menu (`pbs -update`).
- **Bundle id:** Services are tied to it (`local.claudecalc`). Renaming it in T15 means re-registering, and any shortcuts you've assigned need setting again.

## Acceptance

- **Unit tests** cover reading the selection, formatting the answer, and every case under "Reading the selection" and "Errors".
- **Manual checklist** (in `tasks/todo.md`):
  - every command in TextEdit, Notes, Mail and Safari
  - each with Quadra open and closed
  - plus read-only text: a Safari page, Mail while reading
- **The bar is met:**
  - `Scripts/check.sh` passes
  - no file over 400 lines
  - no new `try!` or `fatalError`
  - idle CPU is still ≤ 3%
