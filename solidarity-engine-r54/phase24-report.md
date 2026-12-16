# Phase 24 Report — r45/r46: the orbit camera, the safe start, click-to-interact, THE LIVE MOVEMENT MODE

**Date:** 2026-11-25 · **Tree:** r45 · **Spec:** r22 ·
**Gate:** GREEN, 9/9 lanes · **Suite:** 319/319 · **Selftest:** 25/25 ·
**Verdict:** the camera answers the keys, the start room is a safe
exploration space, and the mouse interacts with the world.

## The floor camera (E-175)

Three compounding causes, all confirmed in code:
1. PC's FRAMED follow rides the relative offset the PCam held on its first
   tick; later external transforms are discarded by its own `process_logic`.
   The playground rig booted at the origin → a foot-level seat, forever.
2. PC's `_center_on_active` (default ON) snaps the seat to
   `target + BACK * follow_distance` at the TARGET's height — 1 m behind,
   y = 0.
3. The playground's orbit/zoom bypassed the camera service, and
   `apply_follow` then overwrote the PCam with the un-orbited position.

Fixes: `apply_follow` seats the FOLLOW PCam from the service frame
(position, orientation, the depth band centred on the service distance,
`_is_previous_tick_valid = false`); setup sets `_center_on_active = false`
for the FOLLOW layer; the playground drives `manual_orbit` (A/D, with the
FB-CAM-11 ease-back) and `manual_zoom_step` (the wheel, FB-CAM-12); combat
widens via `on_combat_started/ended`; the DIALOG PCam owns the camera while
the balloon is up. **The manager is now an autoload** (`PhantomCameraManager`
in project.godot — PC's own ship mode): a manager created during a scene's
_ready landed after the PCams entered the tree, so PC's `node_added`
registration never fired and the host never assigned an active PCam (the
camera sat at the origin — invisible to the headless suite until the selftest
measured it).

## The safe start (E-176)

The playground registers duplicated area dicts — `spire_deck.gd` is
untouched (tests and the ratchet read it as authored). The bunk room spawns
no creatures; the crew NPC and the lockers live there. The corridor gains
`raider_corridor` (a real CREATURE instance — kills persist through the
world diff per O-10) behind the door; the armory's elite stays behind the
locked bulkhead. Hostiles are area-local and perception is LOS-gated
(D-151), so nothing aggroes through a door.

## Click-to-interact / click-to-walk (E-177)

Screen-space pick (project the interactables' and capsules' positions —
no physics bodies on grey boxes), routed through the SAME `interact` intent
path as R. Click a person to talk, a locker to open, a door to walk
through; out of reach the party walks there first (arrival fires the
interact). Floor clicks walk the party. Enemy clicks select the target.
Every demo overlay widget is `MOUSE_FILTER_IGNORE` — full-screen draw
Controls were eating every mouse event before `_unhandled_input`.

## The selftest (25 checks)

Safe start → camera seat/orbit/zoom → walk → click-crew dialogue →
click-locker → click-floor walk → hub → stance → solo → stealth (and
unstealth) → quicksave → quickload → door to the corridor → the raider
behind it → the fight → victory → the camera re-seated → the door home.
Headless-verified (the display run also saves screenshots).

## Also fixed on the way

- The equipment service is injected onto the actors by the composition
  (`actor.equipment = ws.equipment` — the stealth gate reads the ACTOR's
  reference; the tests' own pattern), and the stealth generator is
  acquired before it is equipped (equip requires holding the item).

## The live movement mode (r46, E-178) — the desync's root cause

Real-time play surfaced the movement feel's root cause: the engine resolved
the whole 180-step window in one analytic batch at tick time, so the
authoritative position froze between ticks. The spec (Ch1 §6.1) says the
live position advances every physics step and the tick only snapshots.
`movement_layer` now has `advance_steps(sim, n)` + `settle(sim)`: the
headless batch is byte-identical to before (the suite, the balance harness
and the golden ratchet untouched — proven by tests/test_ac_phase23.gd's
live-vs-batch identity test), and the playground advances **one physics
step per frame** — the position is continuous at 60 Hz, exactly what the
player sees; ranges, prompts and perception read the same numbers. The
dead-reckoning offset and the 100 m move lookahead are gone (a 0.5 m
horizon; release stamps a hold — the actor stops within a step). The
FB-CLK-09 tactical auto-pause choice now also survives loads.

## What remains

The cutscene audio steps; the [P] finals; M-01; the DM export lane; the
quickbar item-slot translation (O-3); the D-99 dead-zone hold (O-4 — the
follow is glued to the service frame in the playground).