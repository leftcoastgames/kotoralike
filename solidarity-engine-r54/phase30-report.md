# Phase 30 Report — r54: the bracket placement fix + the map/portrait pass

**Date:** 2026-12-10 · **Focus:** the user's bracket placement report
("stuck at 0,0, sometimes the correct one"), then the continue-build
bucket: the corner minimap and portrait click-to-target, both spec'd
from day one and never shipped. (r53's report is archived as
`phase30-report-r53.md`.)

## The report — "the selection box gets stuck at 0,0 on multiple
targets, although SOMETIMES it will find the correct one"

**E-213, confirmed:** the r53 bracket code read mesh-LOCAL `get_aabb()`
values (centered on each child mesh) and used them as WORLD
coordinates, attached to the target's PARENT. Every box landed around
the parent's origin — targets idling near the scene origin (the party
in the bunk room) looked right, everything else got a box at (0,0).
"Sometimes correct" was the tell: it depended on where the target
stood, not what it was.

**The fix (D-162):** ONE box source — `selection_brackets.box_local`,
the wrapped box in the TARGET's own local frame (full child transforms,
bracket meshes excluded so they never grow the box). Both renderers use
it: the world L-marks are authored in that frame and attached to the
TARGET (they ride it — a walking selection carries its brackets), the
HUD pair projects it through `global_transform`. Godot 4.7 note: AABB
transforms are `t * aabb` (`Transform3D.xform(AABB)` is not a method).

**The verification gap that let it ship — closed:** my r53 pixel scans
asserted PRESENCE and HOLLOWNESS, never POSITION. probe54 asserts
position: segment attachment to the selected node (16/16), XZ-center
error (<0.7m; measured 0.00–0.08m), body-column containment, and the
projected rect center vs the target's own projection (3–83px) — on
four target kinds (object, companion, door, combat hostile). The
selftest gained the attachment assert (65 checks).

## Continue-building: two spec'd-never-shipped features

- **D-163 — the corner minimap (Ch9 §7/AC-9.7):** north-up with the
  player arrow; VISITED-ONLY fog — the old feed marked every room of an
  area visited ON ENTRY (the fog was a lie); now the room the party
  STANDS IN becomes visited, per frame (containment test). Hostile dots
  ride the phase-3 perceived maps (mutual perception — a dot breaking
  LOS breaks, no radar through walls). One datasource with the full map
  (map_service.snapshot — the property-test surface). Demo caveat: both
  demo areas are single-nav-room, so multi-room hiding can't be probed
  in-game; the code path only marks the containment room.
- **D-164 — portrait click-to-target (Ch9 §4):** the party bars expose
  portrait hit rects (local frame → global rect mapping); the click
  pipeline asks the widget BEFORE the world pick — one selection
  authority, the same select_hostile path Q/E uses for friendlies.

## Verification

probe54 full PASS (brackets ×4 kinds with position assertions, minimap
— hostile dot perceived-only, party 3 markers, honest fog; portrait
click — the Witch's portrait selects her, frame "The Witch"), zero
E-lines; selftest 65/65 zero E-lines; the CI gate ran twice (see
HANDOFF).

## Files touched

- `game/src/presentation/hud/selection_brackets.gd` — box_local (the
  single source), global-transform projection
- `game/demo/playground.gd` — world brackets target-local + attached
  to the target; the minimap feed (containment visit, party positions,
  mutual perception); portrait click routing
- `game/src/presentation/hud/minimap_hud.gd` (new), `party_bars.gd`
  (portrait hit rects), `game/src/sim/world_service.gd` unchanged this
  rev — sim untouched: all three changes are presentation + feed
- `game/demo/probe54.gd` (the verification probe), `selftest.gd` (+1)
- `DECISIONS.md` (D-162..164), `DECISIONS-ENGINE.md` (r54), the feel
  bible (rev 20), Ch9 citations, this report
