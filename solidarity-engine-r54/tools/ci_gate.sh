#!/usr/bin/env bash
# ci_gate.sh — THE ONE CI RUN (Ch16 §8; D-133) — the spec_check port.
# Every check the machine chapters defined, in one command, one report,
# fail-closed exit. The spec corpus's spec_check.py checks map onto the
# engine's own artifacts here:
#   catalog closure   -> the lint gate's derived-catalog + narration sets
#   wireframe topology-> ch3_tree_topology (inside the lint gate)
#   citation closure  -> tools/decisions_index.py (D-numbers cross-indexed)
# Lanes: suite, lint gate, seed-violation (must BITE — an inverse test),
# balance harness (quick), feel projection (byte-identical), mos table,
# decisions index, vertical slice (the D-138 ratchet).
#
# Usage: tools/ci_gate.sh [--quick]
#   --quick skips the balance harness's full cells (quick mode is the CI
#   default; full runs stay a release-time choice).
# Env: GODOT (defaults to the pinned 4.7.2 binary), SPEC_ROOT (optional —
#   when set and spec_check.py exists there, the corpus lane runs too).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# the pinned binary: $GODOT wins, then the vendored path, then the Godots
# version manager's install (this workstation), then PATH (r44: the old
# hard-coded /home/z/... default pointed at a machine that isn't this one)
GODOT="${GODOT:-}"
if [ -z "$GODOT" ]; then
	for c in \
		"$ROOT/tools/bin/Godot_v4.7.2-stable_linux.x86_64" \
		"$HOME/.var/app/io.github.MakovWait.Godots/data/godot/app_userdata/Godots/versions/Godot_v4_7_2-stable_linux_x86_64/Godot_v4.7.2-stable_linux.x86_64" \
		"$(command -v godot 2>/dev/null || true)"; do
		if [ -n "$c" ] && [ -x "$c" ]; then GODOT="$c"; break; fi
	done
fi
if [ -z "$GODOT" ]; then
	echo "ci_gate: no Godot 4.7.2 found — set GODOT=/path/to/Godot_v4.7.2-stable_linux.x86_64" >&2
	exit 2
fi
QUICK="${1:-}"
declare -a NAMES RESULTS

GODOT_ARGS="--headless --path $ROOT/game"
PASS=0; FAIL=0

lane() {  # lane <name> <command...>
    local name="$1"; shift
    local LOG="/tmp/ci_${name// /_}.log"
    if "$@" > "$LOG" 2>&1 && ! grep -qE '^(E |   E |SCRIPT ERROR)' "$LOG"; then
        # r52/E-211: a lane that "exits 0" while printing runtime errors
        # (orphan get_path, null transforms) is NOT green — the gate used
        # to pass those turns green (the r51 boot shipped two runtime
        # errors). Fail on Godot's E-lines and SCRIPT ERRORs in the log.
        RESULTS+=("PASS"); PASS=$((PASS+1))
    else
        RESULTS+=("FAIL"); FAIL=$((FAIL+1))
    fi
    NAMES+=("$name")
}

lane_inverse() {  # lane_inverse <name> <command...> — success = exit NONZERO
    local name="$1"; shift
    if "$@" > "/tmp/ci_${name// /_}.log" 2>&1; then
        RESULTS+=("FAIL"); FAIL=$((FAIL+1))   # it should have refused
    else
        RESULTS+=("PASS"); PASS=$((PASS+1))
    fi
    NAMES+=("$name")
}

echo "CI GATE — one run, one report, fail closed"
echo "root: $ROOT"

# 0. the vertical slice FIRST - it is also the BOOTSTRAP: it writes
# saves/first_planet_auto.json, which the suite phase-14/5 cases and
# the lint golden-saves set consume (a fresh clone without it ran RED:
# 3 errors + 4 failures + a closed gate on 2026-11-25, all this).
lane "vertical slice (golden ratchet)" \
    timeout 180 "$GODOT" $GODOT_ARGS -s tools/vertical_slice.gd

# 1. the suite (every chapter's ACs). The tool's PROCESS exit code carries
#    Godot shutdown noise (leaked-RID warnings exit 101 even at 0 failures),
#    so the lane's verdict is the suite's own Overall Summary line: green
#    iff test cases ran with zero errors/failures/flaky/skipped.
SUITE_LOG=/tmp/ci_gdUnit_suite_all.log
if timeout 580 "$GODOT" $GODOT_ARGS -s -d --remote-debug tcp://127.0.0.1:1 \
        res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a tests/ > "$SUITE_LOG" 2>&1; then :; fi
SUMMARY="$(grep -o 'Overall Summary:.*[0-9]* skipped' "$SUITE_LOG" | tail -1)"
if [ -n "$SUMMARY" ] \
        && ! echo "$SUMMARY" | grep -qE '[1-9][0-9]* (errors|failures|flaky|skipped)' \
        && echo "$SUMMARY" | grep -qE '[1-9][0-9]* test cases' \
        && ! grep -qE '^(E |   E |SCRIPT ERROR)' "$SUITE_LOG"; then
    # r52/E-211: the suite's own summary can be green while the log
    # carries runtime E-lines (the r51 orphan-get_path errors ran green)
    RESULTS+=("PASS"); PASS=$((PASS+1))
else
    RESULTS+=("FAIL"); FAIL=$((FAIL+1))
fi
NAMES+=("gdUnit suite (all)")

# 2. the lint gate (30 sets) — must be OPEN
lane "lint gate (30 sets, OPEN)" \
    timeout 120 "$GODOT" $GODOT_ARGS -s tools/lint_runner.gd

# 3. the seed violation — must BITE (the gate refuses bad seed content)
lane_inverse "seed-violation bites" \
    timeout 120 "$GODOT" $GODOT_ARGS -s tools/lint_runner.gd -- --seed-violation

# 4. the balance harness (quick lane by default)
lane "balance harness (quick)" \
    timeout 300 "$GODOT" $GODOT_ARGS res://tools/balance_harness.tscn -- --quick

# 5. feel projection — the JSON must be byte-identical to the bible's math
lane "feel projection byte-identical" \
    python3 "$ROOT/scripts/gen_feel_constants.py" --check

# 6. the mos table — the spec's self-claimed numbers stay exact
lane "mos_table exact" \
    python3 "$ROOT/scripts/mos_table.py"

# 7. citation closure — D-numbers cross-indexed across docs
lane "decisions index" \
    python3 "$ROOT/tools/decisions_index.py"

# 9. optional: the spec corpus's own spec_check.py (when SPEC_ROOT points
#    at a checkout) — the corpus lane; absent = skipped loudly, not silently
if [ -n "${SPEC_ROOT:-}" ] && [ -f "$SPEC_ROOT/scripts/spec_check.py" ]; then
    lane "spec corpus spec_check" \
        python3 "$SPEC_ROOT/scripts/spec_check.py" --root "$SPEC_ROOT" --fail-on-errors
else
    NAMES+=("spec corpus spec_check (SKIPPED: SPEC_ROOT unset)")
    RESULTS+=("--")
fi

echo
echo "CI GATE REPORT"
for i in "${!NAMES[@]}"; do
    printf '  [%s] %s\n' "${RESULTS[$i]}" "${NAMES[$i]}"
done
echo
if [ "$FAIL" -eq 0 ]; then
    echo "CI GATE: GREEN ($PASS lanes passed)"
    exit 0
else
    echo "CI GATE: RED ($FAIL lanes failed — logs in /tmp/ci_*.log)"
    exit 1
fi
