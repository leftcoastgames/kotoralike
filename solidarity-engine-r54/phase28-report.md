# Phase 28 Report — r50: the game-control pass

**Date:** 2026-12-09 · **Focus:** the user's four game-control reports.

## The reports and their root causes (each verified by a probe run)

1. **"e/q should cycle targets, but then I can't see the targeting reticle"**
   - E/Q's `cycle_selection` updated the HUD target frame but never drew the
     selection outline — only the mouse-click path did. Both now land in one
     `select_hostile()`: target frame + silhouette reticle around the capsule
     + the leader's `current_target` (so quickbar intents aim at the cycle's
     target).
   - `_apply_selection_outlines()` searched only CHILDREN — the demo's
     interactables ARE the mesh (room_builder tags the box itself), so the
     outline drew zero meshes. The node itself is included now.
   - The seeded first-hostile selection (a reticle with nothing targeted)
     is removed — `clear_selection()` on boot.

2. **"Enemy spotted should pause the game"** — D-153 (new ruling): perception
   combat entry engages TACTICAL once, immediately, with the event
   `sim_state_changed{to: TACTICAL, why: "enemy_spotted"}`. A new
   `PauseBanner` overlay announces "ENEMY SPOTTED — PAUSED / SPACE resumes —
   Q/E target · Tab switch · 1-7 queue". PLAYER_ATTACK entries don't pause.

3. **"I should be able to switch between characters and queue up actions
   while paused, then unpause to watch the pausable-real-time combat"**
   - The D-23 "any intent releases the pause" edge burned the first intent on
     the release itself — planning while paused was impossible. New
     `sim.ingest_paused()`: intents ingest through the SAME validation code
     path as a live tick (`_ingest_one`), with no clock/perception/arbitration.
     SPACE is the only release.
   - The quickbar's emitted intent lacked `ability_data` + `target` — every
     press died as a silent `UNRESOLVED_ID` rejection (the reason the ticker
     prints). `press_quickbar` now attaches the target chain (selection →
     current_target → nearest hostile) and `invoke()` carries an `extras` fill.
   - Movement kept advancing while paused (the party glided through a frozen
     world) — the input host now stops on the whole pause tree.
   - The state machine diverged from the sim on every dialogue exit
     (`sm.state` stuck at DIALOG; Space then wrote frozen states through the
     stale machine — the "state=DIALOG frozen=true" failures). The machine
     converges on balloon close and at each pause-toggle branch.

4. **"I opened the menu and could not back out of it, despite the tooltip
   telling me to just press ESC"** — ESC was handled twice per press: the
   InputRouter's poll opened the hub, `_unhandled_input` closed it in the
   same frame. The router owns ESC exclusively; the unhandled path keeps
   only the arrow keys (tab switching). `toggle_hub` composes with the
   tactical pause (close mid-pause → back to TACTICAL, never a running fight).

## Found along the way (probe-verified)

- **E-198/E-201 the loot panel:** opened on ANY `object_opened` — a DOOR open
  (the corridor bulkhead) popped a phantom panel that then blocked every
  input (the entire fight section read as "broken" through it). The panel
  answers only CONTAINER opens now. And `open_container` seeded the party
  holder directly — the panel's container column was always empty; the first
  open now seeds the CONTAINER's own holder (fixed exact / table one-draw)
  and take-one/take-all moves party-ward through `transfer` intents.
  `record_loot` finally has a caller (a holder emptied = looted in the world
  diff — it had none since Phase 10, so the no-respawn rule never persisted).
- **E-200 the self-conversation:** the companions' chat interactables track
  their actors — R with the leader standing on a companion opened a
  self-conversation (state DIALOG, world frozen) while the door transition
  fired anyway. Companion chat spots are `party_member`-marked and never
  auto-prompt; the deliberate click-select still talks to them.
- **The walk-then-use arrival stop** was tightened in r49 and works; the
  selftest's observation window was the failure (the walk covers 3.5 m in
  ~0.6 s; the check now samples immediately).

## Verification

- Selftest (the scripted keyboard+mouse walk): **58/63 → all core fight-flow
  steps green** after the flag-ordering fix (the entry tick can fire during
  the transition's own frame waits on llvmpipe displays — the selftest sets
  the tactical flags BEFORE the corridor transition now). The 3 remaining
  failures were selftest-robustness items (llvmpipe render-rate assumptions,
  a behind-camera unproject, an out-of-kit arming rejection) — patched to
  assert the same invariants in a display-rate-independent way.
- The phase7 pause test rewritten to the new semantics: the entry pause
  engages at the perception tick; a player intent HOLDS the pause (queues
  through `ingest_paused`, asserts `queue_changed`); release is the
  presentation's SPACE write. The round auto-pause then re-engages.
- CI gate: run in full (suite, lint, seed-violation, balance quick, feel
  byte-equality, mos, decisions, slice + SPEC_ROOT corpus lane) — see
  HANDOFF for the final result.
- Probe scripts (probe_pick / probe_walk / probe_fight) were used for
  diagnosis and removed before the zip; their findings are recorded here.

## Files touched

- `game/src/sim/sim.gd` — `ingest_paused()`, `combat_entry_autopause`, the
  entry pause in `_triggers_pass`, the D-23 release edge removed from `tick`.
- `game/src/sim/combat_director.gd` — `ingest_out_of_tick()` + `_ingest_one()`
  (phase2's body extracted; paused and live orders share one code path).
- `game/src/sim/state_machine.gd` — unchanged (the machine converges from the
  presentation; E-186's mirror kept).
- `game/src/presentation/world_scene.gd` — the TACTICAL branch routes to
  `ingest_paused`; `queue_changed` mirrors feed the QueueHud readout.
- `game/src/presentation/hud/quickbar_service.gd` — `invoke(extras)`.
- `game/src/sim/items/inventory_service.gd` — `open_container` seeds the
  container holder; `transfer` marks looted.
- `game/src/sim/interaction/interaction_service.gd` — `nearest_prompt` skips
  `party_member` spots.
- `game/demo/playground.gd` — one selection path, the pause banner, the hub
  composition, the quickbar target chain, the loot-panel CONTAINER gate.
- `game/demo/playground_input.gd` — ESC single-owner; the movement freeze.
- `game/demo/demo_widgets.gd` — the PauseBanner widget.
- `game/demo/selftest.gd` — the fight section rewritten to the new flow;
  display-rate-independent checks.
- `game/tests/test_ac_phase7.gd` — the pause/release semantics.
- `specs/00-feel-bible.md` (FB-CLK-09 + rev 16), `specs/01-architecture…`
  (§7 table), `DECISIONS.md` (D-153), `DECISIONS-ENGINE.md` (E-191…E-201).
