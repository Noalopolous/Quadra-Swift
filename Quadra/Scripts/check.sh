#!/bin/zsh
# Checks a change against CONSTRAINTS.md. That file is the source of truth; this script mirrors it.
#   Scripts/check.sh fast   floor guard, file length, contrast, motion curves (seconds; run after each edit)
#   Scripts/check.sh        fast + zero warnings + tests + engine coverage (run before calling a task done)
#   Scripts/check.sh cpu    idle CPU of a running Quadra (leave it idle while this runs)
# The floor guard looks at lines added since CHECK_BASE (default: the last commit).
# Exit: 0 pass, 1 a constraint failed, 2 the check itself could not run.
setopt pipefail
cd "$(dirname "$0")/.."
MODE=${1:-task}
BASE=${CHECK_BASE:-HEAD}
failures=0
fail() { print -u2 "✗ $1"; failures=$((failures + 1)); }
pass() { print "✓ $1"; }
broken() { print -u2 "! $1"; exit 2; }

floor_guard() {
  git rev-parse --verify -q "$BASE" >/dev/null || broken "CHECK_BASE '$BASE' is not a commit"
  # Lines added in tracked files, plus every line of new untracked files.
  local added
  added=$( { git diff -U0 "$BASE" -- Sources Tests | grep -E '^\+[^+]' | sed 's/^+//';
             git ls-files --others --exclude-standard -- Sources Tests | while read -r f; do cat "$f"; done; } )
  local added_src
  added_src=$( { git diff -U0 "$BASE" -- Sources | grep -E '^\+[^+]' | sed 's/^+//';
                 git ls-files --others --exclude-standard -- Sources | while read -r f; do cat "$f"; done; } )
  local hits
  hits=$(print -r -- "$added_src" | grep -nE 'try!|fatalError\(|preconditionFailure\(')
  [[ -n $hits ]] && fail "floor: new crash point (try!/fatalError/preconditionFailure) in Sources:\n$hits"
  hits=$(print -r -- "$added" | grep -nE 'catch[[:space:]]*\{[[:space:]]*\}')
  [[ -n $hits ]] && fail "floor: new empty catch {}:\n$hits"
  hits=$( { git diff -U0 "$BASE" -- Tests | grep -E '^\+[^+]' | sed 's/^+//';
            git ls-files --others --exclude-standard -- Tests | while read -r f; do cat "$f"; done; } \
          | grep -nE '\.disabled|withKnownIssue')
  [[ -n $hits ]] && fail "floor: test disabled:\n$hits"
  hits=$(print -r -- "$added" | grep -nE 'swiftlint:disable|#warning')
  [[ -n $hits ]] && fail "floor: new suppression:\n$hits"
  local deleted
  deleted=$(git diff --diff-filter=D --name-only "$BASE" -- Tests)
  [[ -n $deleted ]] && fail "floor: test file deleted (needs a reason and your OK): $deleted"
  if ! git diff --quiet "$BASE" -- CONSTRAINTS.md; then
    print -u2 "⚠ CONSTRAINTS.md changed since $BASE. Loosening it needs the owner's OK in its own commit:"
    git diff "$BASE" -- CONSTRAINTS.md | grep -E '^[-+][^-+]' >&2
  fi
  (( failures == 0 )) && pass "floor guard (since $BASE)"
}

file_length() {
  local before=$failures f n limit
  for f in Sources/**/*.swift; do
    n=$(wc -l < "$f" | tr -d ' ')
    # Exceptions: rows of CONSTRAINTS.md's table like "| E1 | file length | `path` | 1129 | …".
    limit=$(awk -F'|' -v p="\`$f\`" '$3 ~ /file length/ && $4 ~ p { gsub(/ /, "", $5); print $5 }' CONSTRAINTS.md)
    limit=${limit:-400}
    (( n > limit )) && fail "file length: $f has $n lines (limit $limit)"
  done
  (( failures == before )) && pass "file length (400, plus dated exceptions)"
}

contrast() {
  python3 -I - Sources/Quadra/Theme.swift <<'PY' || failures=$((failures + 1))
import re, sys
src = open(sys.argv[1]).read()
def palette(name):
    body = re.search(r'static let %s = Palette\((.*?)\n    \)' % name, src, re.S).group(1)
    out = {}
    for key, val in re.findall(r'(\w+):\s*([^,\n]+)', body):
        m = re.search(r'0x([0-9A-Fa-f]{6})', val)
        out[key] = int(m.group(1), 16) if m else (0xFFFFFF if '.white' in val else 0x000000 if '.black' in val else None)
    return out
def lum(h):
    def c(v):
        v /= 255
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * c(h >> 16 & 255) + 0.7152 * c(h >> 8 & 255) + 0.0722 * c(h & 255)
def ratio(a, b):
    hi, lo = sorted((lum(a), lum(b)), reverse=True)
    return (hi + 0.05) / (lo + 0.05)
bad = []
for theme in ('dark', 'light'):
    p = palette(theme)
    for fg in ('text', 'secondaryText', 'error'):
        for bg in ('background', 'surface'):
            if p.get(fg) is None or p.get(bg) is None:
                print(f'! contrast: could not read {theme}.{fg} or {theme}.{bg}', file=sys.stderr); sys.exit(2)
            r = ratio(p[fg], p[bg])
            if r < 4.5: bad.append(f'{theme} {fg} on {bg}: {r:.2f}:1')
if bad:
    print('✗ contrast below 4.5:1:\n  ' + '\n  '.join(bad), file=sys.stderr); sys.exit(1)
print('✓ contrast (WCAG AA 4.5:1, both themes)')
PY
}

warnings() {
  # A separate build folder with warnings as errors, so a file with a warning never gets cached
  # and an incremental build can't hide it.
  if swift build -c release --scratch-path .build/check -Xswiftc -warnings-as-errors > .build/check.log 2>&1; then
    pass "zero build warnings"
  else
    fail "build warnings or errors:"; grep -E 'error:|warning:' .build/check.log | sort -u | head -20 >&2
  fi
}

tests_and_coverage() {
  if xcode-select -p | grep -q "Xcode.app"; then
    # shortcut: with Xcode, tests run via swift test but coverage isn't measured; add llvm-cov on the .xctest bundle if Xcode is installed.
    Scripts/test.sh > .build/test.log 2>&1 && pass "tests" || { fail "tests"; tail -20 .build/test.log >&2; }
    print -u2 "⚠ engine coverage not measured with Xcode toolchain"
    return
  fi
  local CLT=/Library/Developer/CommandLineTools F L OUT=.build/coverage
  F=$CLT/Library/Developer/Frameworks; L=$CLT/Library/Developer/usr/lib
  mkdir -p $OUT; rm -f $OUT/*.profraw
  # Same runner as Scripts/test.sh, built with coverage instrumentation; one run gives both answers.
  cat Tests/CalcEngineTests/*.swift | sed 's/@testable import CalcEngine//' > $OUT/Tests.swift
  print 'import Testing\nimport Foundation\n@main struct Runner { static func main() async { exit(await Testing.__swiftPMEntryPoint()) } }' > $OUT/main.swift
  swiftc -parse-as-library -Onone -module-name EngineTestRunner -profile-generate -profile-coverage-mapping \
    -plugin-path $CLT/usr/lib/swift/host/plugins/testing -F $F -L $L \
    -Xlinker -rpath -Xlinker $F -Xlinker -rpath -Xlinker $L \
    Sources/CalcEngine/*.swift $OUT/Tests.swift $OUT/main.swift -o $OUT/runner > .build/test.log 2>&1 \
    || { fail "tests did not compile"; grep error: .build/test.log | head >&2; return; }
  if LLVM_PROFILE_FILE=$OUT/run.profraw $OUT/runner >> .build/test.log 2>&1; then
    pass "tests ($(grep -oE '[0-9]+ tests? in [0-9]+ suites?' .build/test.log | tail -1))"
  else
    fail "tests"; grep -E '✘|failed' .build/test.log | head -20 >&2; return
  fi
  xcrun llvm-profdata merge -sparse $OUT/run.profraw -o $OUT/run.profdata || broken "llvm-profdata failed"
  local cov min
  cov=$(xcrun llvm-cov report $OUT/runner -instr-profile=$OUT/run.profdata Sources/CalcEngine/*.swift 2>/dev/null \
        | awk '/^TOTAL/ { print $10 }' | tr -d '%')
  [[ -n $cov ]] || broken "could not read coverage"
  min=$(grep -oE 'Sources/CalcEngine` ≥ \*\*[0-9.]+%' CONSTRAINTS.md | grep -oE '[0-9.]+%' | tr -d '%')
  [[ -n $min ]] || broken "could not read the coverage threshold from CONSTRAINTS.md"
  if (( cov >= min )); then pass "engine coverage ${cov}% (≥ ${min}%)"; else fail "engine coverage ${cov}% is below ${min}%"; fi
}

motion_curves() {
  # Every animation curve lives in Motion.swift (SPEC-motion.md). Core Animation timing functions are exempt.
  local hits
  hits=$(grep -nE '\.(spring|smooth|snappy|easeInOut)\(|\.easeIn\(|\.easeOut\(|withAnimation \{|\.animation\(\)' Sources/Quadra/*.swift \
         | grep -v '^Sources/Quadra/Motion\.swift:' | grep -v CAMediaTimingFunction)
  if [[ -n $hits ]]; then fail "motion: curve built outside Motion.swift:\n$hits"; else pass "motion curves (Motion.swift only)"; fi
}

idle_cpu() {
  local pid samples avg
  pid=$(pgrep -x Quadra) || broken "Quadra isn't running; open build/Quadra.app and leave it idle"
  samples=$(top -l 6 -s 2 -pid $pid -stats cpu | awk '/^[0-9.]+$/' | tail -5)
  avg=$(print -r -- "$samples" | awk '{ s += $1 } END { printf "%.1f", s / NR }')
  if (( avg <= 3 )); then pass "idle CPU ${avg}% (≤ 3%)"; else fail "idle CPU ${avg}% (limit 3%)"; fi
}

case $MODE in
  fast) floor_guard; file_length; contrast; motion_curves ;;
  task) floor_guard; file_length; contrast; motion_curves; warnings; tests_and_coverage ;;
  cpu)  idle_cpu ;;
  *)    broken "unknown mode '$MODE' (use: fast, task or cpu)" ;;
esac
(( failures == 0 )) || { print -u2 "$failures check(s) failed"; exit 1; }
