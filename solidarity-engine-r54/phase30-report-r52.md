# Phase 30 Report — r52: the boot pass

**Date:** 2026-12-10 · **Focus:** the user's three reports — play.sh not
loading, the editor's runtime errors, and Q/E still invisible.

## The user was right: last turn was not done

The r51 "green" shipped with two runtime errors and a broken first-run
experience. The process bug beneath it all (**E-211**): the CI lanes and
my selftest wrapper judged by EXIT CODE and the suite's own summary —
Godot's runtime `E 0:00:00` lines never failed anything. My terminal
greps looked for `SCRIPT ERROR` and `FAILED`, never for `E ` lines.
Every "verified" turn before was one silent push_error away from lying.

## Report 1 — "play.sh didn't load the game as expected"

A fresh checkout has no `.godot` cache. Running the game directly makes
the FIRST invocation do a cold import inline — dozens of class_name
resolution errors spool to the console and the main scene can fail to
load on that same run. The r51 zip deleted `.godot`, forcing every user
down this path. Fixes (E-210):

- `play.sh` detects a missing cache, imports headlessly, then launches.
- The zip now SHIPS the `.godot` cache (previous zips stripped it).

## Report 2 — the editor's runtime errors

- **E-209 `capsule_actor.gd:72`** — `crew.setup()` is called BEFORE
  `add_child()`; `global_position` is empty outside the tree. `setup()`
  now seeds the local transform and never reads a global.
- **E-208 `companion_bt.gd:73`** — LimboAI's `_initialize_bt()` resolves
  agent paths via `get_path()`; on a node outside the tree that errors
  on every tick. The policy now owns an off-stage host node under the
  scene root; each BTPlayer enters it for init, then leaves (headless
  driver). `dispose()` frees the host.

## Report 3 — "Q/E STILL did not visually give me a selection marker"

Two independent root causes, both now fixed and pixel-verified:

1. **E/Q did nothing at all in hostile-free rooms (D-156):** the cycle
   only read `_hostile_ids()` — the bunk room has zero hostiles, so Q
   was a no-op there. The cycle now takes EVERY living creature:
   hostiles first by distance, then friendly NPCs, then companions. Only
   a HOSTILE becomes the leader's attack target (a friendly cycled for
   inspection targets nothing for attack).
2. **The reticle is invisible when the target is off-screen (D-157):**
   the Witch idles BEHIND the resting party in the bunk room — the world
   outline renders on a capsule the camera cannot see. The target frame
   now draws an OFF-SCREEN edge marker: a border arrow pointing toward
   the target with its name plate. Every Q/E press answers visually
   wherever the target is.

## The honest verification (no probe cheats this time)

The probe walks the REAL flow: fresh boot (cold import), Q in the bunk
room, select the door + R (the game's own approach machinery), the real
combat entry, Q in combat. Pixel scans on the screenshots:

- T1 (bunk room, Witch off-screen): 58 green px at x1676..1808 y530..562
  — the edge marker arrow + name plate at the right border.
- T3 (combat, Raider on-screen): 6,513 green px centered on the raider
  — the world outline reticle.

Exit code 0, zero E-lines in the log.

## The gate hardening (E-211)

- `lane()` fails on any `E ` / `SCRIPT ERROR` line in its log — not just
  on exit code.
- The suite's verdict also greps its log for E-lines (the r51 suite ran
  "green" while printing the orphan-get_path errors).

## Verification

- Selftest: **64/64, zero E-lines** in the log.
- Targeting probe: exit 0, all three stages PASS (see the pixel scans).
- CI gate: recorded in HANDOFF.md (the lanes are now E-line-hardened;
  the golden ratchet lane itself re-validates the boot).

## Files touched

- `play.sh` — import-before-launch (E-210).
- `game/src/presentation/anim_bridge/capsule_actor.gd` — no global read
  in setup (E-209).
- `game/src/sim/companion_bt.gd` — off-stage host, in-tree init,
  dispose frees it (E-208).
- `game/src/presentation/hud/target_frame.gd` — the off-screen edge
  marker (D-157).
- `game/demo/playground.gd` — target-anyone cycle (D-156), the edge
  marker projection, hostile-only attack targets.
- `tools/ci_gate.sh` — E-line-hardened lanes and suite verdict (E-211).
- `DECISIONS.md` (D-156, D-157), `DECISIONS-ENGINE.md` (r52), the feel
  bible (rev 18), Ch2/Ch9 spec citations, this report.
