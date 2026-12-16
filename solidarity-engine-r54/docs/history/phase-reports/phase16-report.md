# Phase 16 Report — the r22 conformance pass II: the D-150 movement layer (r37)

**Date:** 2026-11-24 · **Tree:** r37 · **Spec:** r22 (rev 15 bible) ·
**Gate:** CI GREEN, 9/9 lanes · **Suite:** 251/251 (242 + 9 new) ·
**Verdict:** the determinism envelope's last engine piece is live.

Phase D item 1 — the one that "restructures the sim core" — landed without
moving a single balance band, golden ratchet, or existing test.

## What landed

1. **The movement layer** (`game/src/sim/movement_layer.gd`): the physics-
   step movement authority. 60 Hz steps (FB-CLK-10), 180 per 3 s tick
   (FB-CLK-01); linear motion toward nav targets at the actor's mode speed,
   resolved analytically per input-stamp block (E-144 — the same continuous
   motion a per-step loop produces, without drift, at the stand-in's cost).
2. **Input at the movement edge** (D-150's core rule): `sim.move_input()`
   — step-stamped movement inputs applied AT their step; an input at step
   90 of a window moves for half the window. An unstamped input = "now".
   Movement input never rides the tick's intent bus (E-146).
3. **Quantized per-tick positions**: the millimeter snap at every boundary
   (E-145) — "the sim owns quantized per-tick positions" as written, and
   the reason the stand-in's choreography survived the authority change.
4. **The movement record joins the replay log**: a `moved` event
   `{actor, from, to, mode}` for every actor whose quantized position
   changed, riding the tick's single flush (Ch1 §6.1's exact shape).
   Stationary actors emit nothing; arrival clears the nav target.
5. **Modes**: walk (2/3 m/s) and run (4/3 m/s = 2×) — engine defaults
   preserving E-106's 2.0 m/tick stand-in while FB-MOV-01/02 stay [M]
   pending M-01 (E-148: the measurement swaps two constants).
6. **The stealth movement discipline** (D-148's last open piece, E-149):
   HIDDEN actors are capped at walk (the stealth-walk; an ongoing run is
   capped, not broken); a RUN input while HIDDEN breaks the mode first
   (`stealth_broken{RUNNING}`) and then runs; the record marks HIDDEN
   movers `mode: "stealth"`.
7. **Fork fidelity**: the movement clock is derived from the tick counter
   (E-147); `move_mode` joins the sheet — a fork keeps running.

## Acceptance criteria (tests/test_ac_phase16.gd, 9 cases)

- The record: shape + walk displacement (from 0.0 to 2.0 in one tick),
  riding the flush; stationary silence; arrival clears and stops.
- The edge: a stamp at step 90 → 1.0 m (half-window); a stamp at step 179
  → one physics step (~1.1 cm, snapped); unstamped → the full window.
- Modes: run doubles speed and records `mode: "run"`.
- Stealth: the walk cap records `mode: "stealth"`; the run input breaks
  RUNNING first, then covers 4.0 m.
- **AC-1.15**: the same seed + step-stamped script replayed with 30/60/144
  rendered-frame cadences (pure noise between physics steps) →
  **byte-identical event streams and identical movement records**; and the
  zero-action session (walk/run/chase, no combat) forks byte-identically
  through a save.

## Verification

```
tools/ci_gate.sh --quick (SPEC_ROOT=…)   → GREEN, 9/9 lanes
  gdUnit suite: 251/251 (0 err / 0 fail / 0 flaky / 0 skipped)
  balance harness: all 5 cells in band — the walk default preserved the
    stand-in's displacement, so the bands never moved
  vertical slice ratchet: PASS; spec corpus: 0 errors / 0 warnings
```

No golden re-derivation was needed: the replay gates are same-seed
byte-identity properties, and the `moved` events are deterministic
functions of the step clock — the fixture replays agree with themselves
exactly as before, now with movement records in the stream.

## The Phase D queue after this pass

DONE: items 1–6 (movement layer, four policies, stealth — complete now
including the RUNNING break, disengage/AREA_TRANSITION, kill credit,
reason enum, leader auto-basic). OPEN: Godot-native nav/LOS (D-151 —
raycast LOS joins the per-step sweep), the LimboAI/Dialogue Manager/
Phantom Camera vendoring ports (D-03 rev 2), the narration queue policy's
consumer classes, the cutscene audio steps, and support battery ability
content. M-01 (walk/run reference measurement) retires the two engine
default constants.
