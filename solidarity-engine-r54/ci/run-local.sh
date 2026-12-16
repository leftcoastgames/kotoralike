#!/usr/bin/env bash
# ci/run-local.sh — the one command: import -> lint -> test -> replay.
# Presumes GODOT_BIN points at the vendored Godot 4.7.2 binary (Phase 0 pins
# the exact build; this sandbox has no Godot — the runner does).
set -euo pipefail
GODOT_BIN="${GODOT_BIN:-${GODOT:-}}"
if [ -z "$GODOT_BIN" ]; then
	ROOT="$(cd "$(dirname "$0")/.." && pwd)"
	for c in \
		"$ROOT/tools/bin/Godot_v4.7.2-stable_linux.x86_64" \
		"$HOME/.var/app/io.github.MakovWait.Godots/data/godot/app_userdata/Godots/versions/Godot_v4_7_2-stable_linux_x86_64/Godot_v4.7.2-stable_linux.x86_64" \
		"$(command -v godot 2>/dev/null || true)"; do
		if [ -n "$c" ] && [ -x "$c" ]; then GODOT_BIN="$c"; break; fi
	done
fi
GODOT_BIN="${GODOT_BIN:?no Godot found — set GODOT_BIN (or GODOT) to the 4.7.2 binary}"
cd "$(dirname "$0")/../game"
"$GODOT_BIN" --headless --import .                          # import once
"$GODOT_BIN" --headless --script tests/smoke_test.gd .      # smoke
# the gdUnit4 suite (Ch1-4 ACs + golden replay + save fork test) — headless
# direct invocation (runtest.sh doesn't forward --headless in CI containers)
"$GODOT_BIN" --headless --path . -s -d --remote-debug tcp://127.0.0.1:1 \
    res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a tests/
# the visual smoke (Phase 2+): renders the Spire bunk room under Xvfb — real
# engine frames (llvmpipe), sim+presentation together, screenshots + assertions.
# Skipped gracefully when no X server is available (pure-CI runners).
if command -v Xvfb >/dev/null 2>&1; then
    Xvfb :99 -screen 0 1920x1080x24 >/dev/null 2>&1 &
    XVFB_PID=$!
    sleep 2
    DISPLAY=:99 "$GODOT_BIN" --path . --rendering-driver opengl3 \
        res://tests/visual_smoke_run.tscn || exit 1
    # Phase 3: the interactive-systems session (dialogue -> prompt -> gate ->
    # loot -> inventory) — real engine screenshots of every new feature
    DISPLAY=:99 "$GODOT_BIN" --path . --rendering-driver opengl3 \
        res://tests/interact_shots.tscn || exit 1
    # Phase 4: the deck walk (3 areas, door transitions, the camera rig —
    # follow/two-shot/close-cut/letterbox) — the world, visible
    DISPLAY=:99 "$GODOT_BIN" --path . --rendering-driver opengl3 \
        res://tests/deck_shots.tscn || exit 1
    # Phase 5: the vertical slice (cold open → mirror → conversation →
    # combat → autosave) — the spine, visible; and the ONE lint gate runs
    # fail-closed (a seeded violation proves it bites)
    DISPLAY=:99 "$GODOT_BIN" --path . --rendering-driver opengl3 \
        res://tests/slice_shots.tscn || exit 1
    kill $XVFB_PID 2>/dev/null || true
else
    echo "NOTE: no Xvfb - visual smoke skipped (CI-only)"
fi
# Phase 7: the lint gate runs UNCONDITIONALLY (headless; the Xvfb guard was
# for the visual suite only) — and CI proves it bites: a seeded violation
# must close it (exit 1), then the clean gate must pass (exit 0)
"$GODOT_BIN" --headless --path . -s res://tools/lint_runner.gd || exit 1
"$GODOT_BIN" --headless --path . -s res://tools/lint_runner.gd -- --seed-violation \
    && { echo "SEED VIOLATION PASSED THE GATE - gate is broken"; exit 1; } || echo "seed violation bites: OK"
# Phase 6/7: the balance harness (quick CI mode; the calibrated bands bite)
# + the feel-gen byte-equality over BOTH copies (examples + vendored)
"$GODOT_BIN" --headless --path . res://tools/balance_harness.tscn -- --quick || exit 1
python3 ../scripts/gen_feel_constants.py --check || exit 1
python3 ../scripts/mos_table.py || exit 1                     # the spec's math
python3 ../tools/decisions_index.py || exit 1                # register index
echo "PHASE 7 GATE: green"
