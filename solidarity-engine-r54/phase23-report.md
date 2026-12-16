# Phase 23 Report — r44: the human-playable playground (E-168…E-174)

**Date:** 2026-11-25 · **Tree:** r44 · **Spec:** r22 ·
**Gate:** GREEN, 9/9 lanes · **Suite:** 319/319 (314 + 5) ·
**Verdict:** the engine is PLAYABLE — one scene boots the real machine
(sim, world services, HUD, balloon, PCam rig, hub, saves) into the three
Spire areas with the FULL FB-INP key map, and a scripted keyboard walk
proves every wire headless.

## What landed

- **`game/demo/playground.tscn` + `playground.gd`** — the composition root:
  party of three (Captain + Witch + Engineer from the roster), a starter
  kit (sparking_iron, the hybrid heal, bulkhead_cut, reignition; medpacs, a
  grenade, the stealth generator, plating_vest), the crew NPC (a real
  interactable → the mutiny conversation), and the three areas walked by
  real door intents.
- **`playground_input.gd`** — the input host: connects the router's
  signals to intents, routes movement through `sim.move_input` at the
  physics-step edge (D-150), dead-reckons the leader's capsule between
  ticks (the sim publishes positions only at boundaries — presentation
  reads, sim authoritative), and modes the keys (balloon → hub → world).
- **`demo_widgets.gd` + `room_builder.gd`** — the key legend, the event
  ticker (rejection reasons are the answer to "why did nothing happen"),
  the interaction prompt, the quickbar strip, and the fog-of-war map.
- **`selftest.gd`** — THE KEYBOARD WALK: presses real keys through the
  router and synthetic keys through the tree, asserts the sim answered
  (16 checks: walk, targets, quickbar, locker, doors both ways, dialogue
  by number keys, hub, stance, solo, stealth, save, load, leader cycle),
  and saves screenshots to `screenshots/` when a display exists.
- **Engine fixes** (each with a regression test; rulings E-168…E-174 in
  DECISIONS-ENGINE.md): the router's r22 keys + the toggle_solo intent;
  the world spine's pause-tree gate, TACTICAL release tick, and the
  intent-queue fix (mid-window presses evaporated since Phase 2); the nav
  stability assert moved to per-query with a bounded late-bake grace; the
  ROUND_START arming trigger's self-call fix; the Ch10 discovery sweep's
  live caller (it had none); the camera host's deferred manager bind.

## The bootstrap fix (why a fresh clone ran RED)

A fresh clone of r43 ran the gate RED: 3 errors + 4 failures + a closed
lint gate — ALL fixture-shaped. `saves/first_planet_auto.json` (generated
by the vertical slice) ships in no zip; the suite's phase-14/5 cases and
the lint's golden-saves set consume it, and the gate ran the slice AFTER
them. The slice lane now runs first (it bootstraps the fixture and is the
same ratchet), and both CI scripts autodetect Godot instead of the old
hard-coded path.

## Verification

```
tools/ci_gate.sh                       → GREEN, 9/9 lanes
  gdUnit suite: 319/319 (0 err / 0 fail) · lint: 30 sets OPEN
  balance: in band · feel: byte-identical · mos: exact · decisions: indexed
  vertical slice: PASS (bootstraps the fixture) · corpus: 0 errors / 0 warnings
playground --selftest (headless): 16/16 checks pass (screenshots need a display)
```

## What remains

- The cutscene audio steps (Ch12's sequencer vocabulary) — the next engine
  flank.
- The [P] name/tuning finals (65 ability files) — the user's eye.
- M-01 (walk/run pace) — needs runtime observation of the user's KotOR.
- The DM translation-export lane; quickbar item-slot translation (O-3).
- Content: the first planet, the docks chapter.