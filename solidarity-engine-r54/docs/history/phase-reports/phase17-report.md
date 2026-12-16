# Phase 17 Report — the r22 conformance pass III: D-151 (Godot-native nav/LOS) + the per-step perception sweep (r38)

**Date:** 2026-11-24 · **Tree:** r38 · **Spec:** r22 (rev 15 bible) ·
**Gate:** CI GREEN, 9/9 lanes · **Suite:** 262/262 (251 + 11 new) ·
**Verdict:** perception is real — radius gates are gone, walls mean what
they say, and every discovery carries its physics step.

Phase D queue items 7 and 8 landed together, as they belong: the sweep is
what makes the raycast LOS load-bearing.

## What landed

1. **The world nav host** (`game/src/sim/world_nav.gd`, E-150): per area,
   a dedicated physics space with authored full-height wall bodies on a
   walls-only mask + a NavigationServer3D map with the authored walkable
   polygons + the room graph (rooms-as-boxes, door adjacency). ONE
   `los_clear` rule serves perception, AoE expansion, and the stealth
   detection gate. E-105's authored blocker segments lift mechanically
   into rotated wall bodies — the phase10 geometry answers identically on
   the new mechanism by construction. RVO never exists (D-150's deviation).
2. **The commit cadence + E-105's bridge** (E-152): the servers register
   authored data across sync cycles; until the canary answers, LOS runs
   the authored segment math on the same data (identical verdicts — the
   swap is unobservable). Once live, the raycast is authoritative and
   `map_get_iteration_id` is asserted stable per query.
3. **The per-step perception sweep** (AC-1.16, E-151): inside the
   movement layer's blocks, every un-SEEN cross-faction pair is checked
   for the first physics step inside the sight radius — the exact closed
   form of the per-step predicate (piecewise-linear relative motion, a
   quadratic per segment; no 180-iteration loops, the harness stayed
   fast). At the crossing step: the room pre-filter, then LOS, then a
   `perceived{observer, discovered, step}` event stamped with the global
   step, riding the tick's flush. The fold stays phase 3's refresh.
4. **Perception is LOS-gated everywhere** (E-153): the phase-3 refresh
   (SEEN needs the gate; HEARD stays radius-only — sound goes through
   walls), the stealth detection window's observer set, and — the real
   find — `any_combat_pair`, the combat entry, which had a raw 12/6 m
   radius that started fights through walls. It reads the maps now: a
   walled pair does not fight; a HEARD pair in the open still does,
   exactly as before. The crate-wall armory finally means what its
   content comment says.
5. **Nav waypoints** (E-152/E-155): committed nav targets route through
   `map_get_path` (synchronous, static map, iteration-asserted); the walk
   follows the polyline, popping waypoints mid-block; restore re-derives
   the routes from the restored position — the nav fork test holds the
   suffix byte-identical. Areas without authored polys walk straight
   lines, byte-identical to before.
6. **The fork discipline held by construction** (E-154): the sweep reads
   the party actor's perception map as known state → the map joins the
   sheet (a fork must not re-discover); world actors' maps stay pure
   phase-3 output, never serialized.

## Acceptance criteria (tests/test_ac_phase17.gd, 11 cases)

- LOS: live and exact (through-wall blocked, through-doorway clear,
  same-side clear); identical verdicts before and after the servers commit
- AoE: the phase10 semantics on the raycast — three victims contest, the
  walled one is excluded + `aoe_blocked`, and the host actually raycast
- Paths: the route goes around the wall through the doorway (every
  waypoint in walkable space); the movement follows it and never
  penetrates the wall footprint; no nav data means the straight line
- **AC-1.16**: a walker crossing the 12 m radius mid-interval is
  discovered at the analytic step (810 — stamped, not the tick boundary),
  folded into perceived the same tick
- Walled pairs: in-radius + walled = no discovery; stepping into the
  doorway = discovery. Closed-room pairs fail the room graph without a
  raycast (door open/closed)
- Stealth: a HIDDEN actor in-radius but behind a wall survives three full
  detection windows; the guard rounding the doorway is detected on the
  next one
- The nav fork: save mid-walk, restore, re-derive the route — the suffix
  streams are byte-identical

## The pass flushed out three engine bugs (E-150/E-154/E-155)

The wall-box basis was perpendicular to the run (`Basis.looking_at` puts
local −Z on the segment); the combat entry fought through walls (the raw
radius); and the first waypoint walk re-targeted consumed targets forever
(hung the suite's approach loop). Each caught by a conformance test, each
in the decision log.

## Verification

```
tools/ci_gate.sh --quick (SPEC_ROOT=…)   → GREEN, 9/9 lanes
  gdUnit suite: 262/262 (0 err / 0 fail / 0 flaky / 0 skipped)
  balance harness: all 5 cells in band (the fights still open — the maps
    carry the entries in the open; the sweep adds step-stamped events,
    deterministic functions of the step clock)
  vertical slice ratchet: PASS; spec corpus: 0 errors / 0 warnings
```

## The Phase D queue after this pass

DONE: items 1–8 (movement layer, four policies, stealth complete,
disengage, kill credit, reason enum, leader auto-basic, nav/LOS, the
per-step sweep). OPEN: the narration queue policy's consumer classes
(F-19), the LimboAI/Dialogue Manager/Phantom Camera vendoring ports
(D-03 rev 2), the cutscene audio steps, support battery ability content,
and M-01's walk/run measurement. The spire areas could author nav polys +
rooms now that the host consumes them — a content pass, not an engine one.
