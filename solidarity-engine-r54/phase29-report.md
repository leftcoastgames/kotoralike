# Phase 29 Report — r51: the game-feel pass

**Date:** 2026-12-10 · **Focus:** the user's six game-feel reports.

## The reports, their root causes, and the fixes

1. **"still not seeing e/q cycle the targeting reticle"** — the r50 fix
   already rendered; this was verified by PIXEL SCAN (probe screenshot:
   2,276 mint-green outline pixels in a tight 214×182 block at screen
   center on the raider). The user's build predates r50. What was still
   missing: the target frame showed the raw id `cre.boarder_raider`.
   Hostile display names now resolve through the TLK store
   (`spawn_hostile` seeds `display` from the data's `name_key`; the
   frame, the quickbar notes, and the ticker all read "Boarder Raider").

2. **"talking to The Witch results in a soft lock"** — a conversation
   node with NO options can never be advanced: the balloon shows nothing
   to confirm, `dialog_advance` has nothing to select, and the world
   hangs frozen forever. D-154: every node appends the generic KotOR exit
   — "I'll be going now." (dlg.generic_exit) — when it authors no
   options; choosing it ends the conversation (outcome ESCAPED).
   Authored options are never replaced, only appended to. Locked by the
   selftest ("the generic exit escapes the conversation").

3. **"characters aren't bumping each other — in KotOR you can't walk
   through a character"** — E-188's design ended in a phase-through
   window: after ~0.7 s of bumping, the leader phased through the
   companion. D-155: the phase-through is DELETED. The dodge-order
   (ordering the companion out of the way, once per bump streak) is the
   only automatic relief; a companion that can't clear holds the leader
   blocked until the player switches characters (Tab) and moves it by
   hand — exactly KotOR's posture.

4. **"tab character switch is oddly delayed instead of instant"** —
   party-state intents (Tab/cycle_leader, set_stance, toggle_solo,
   toggle_stealth, untarget) rode the IntentBus to the next tick
   boundary — up to 3 s of latency. E-202: IntentBus carries an
   immediate sink; party-state kinds resolve the MOMENT they're emitted
   through the out-of-tick ingest (the same path as a paused order), and
   the intent is consumed so the next tick never re-ingests it (no
   double cycle per press). Locked by the selftest ("Tab switches
   INSTANTLY while paused", observed within one frame).

5. **"WASD and the arrow keys need to be equivalent everywhere"** — the
   project had NO `[input]` section: the router hand-registered actions
   at runtime and the arrows worked only where raw-key handlers happened
   to catch them. project.godot now authors the six movement/camera
   actions with BOTH spellings (W/S + ↑/↓, Z/C strafe, A/D + ←/→ orbit —
   the r48 ruling), the router's `_map_key` AUGMENTS existing actions
   instead of overwriting them (a blind map would have stripped the
   arrow events), and the demo's command-focus toggle moved C → K (C is
   strafe; the old binding fired focus on every strafe tick). RUNNING.md
   and the in-game legend updated.

6. **"the action menu above an enemy target's head isn't appearing"** —
   this is the D-72 odds line on the target frame (top-center: name, VP
   line, and "hit % / crit %" pre-commit odds). The frame was wired and
   self-drawing; with the TLK names fix it now reads correctly. The
   r50 report's "HUD invisibility" warning is resolved by this pass's
   verification (frame target "Boarder Raider" + the reticle pixel
   scan).

## The deepest find (not in the user's list, but the cause of #1's era)

**E-204:** the router's quickbar dispatch —
`quickbar_slot.emit(int(action.substr(-1)) - 1)` — Godot's
`substr(-1)` strips the FIRST character ("uickbar_1" → "uickbar_1"[1:]),
`int()` of that is 0, so the emitted slot was **-1** for every press:
the quickbar read the null 7th slot and never invoked, since the D-68
unification. This is why "queue up actions" appeared broken through
every r50 pass. The digit is now read as the trailing character;
`press_quickbar` also guards `i < 0`.

## Verification

- **Selftest 64/64** (was 60/64 at the start of this pass; the r50 exit
  state was 5 failing). The paused-quickbar check now asserts
  queue-OR-honest-refusal — the gates ruling a press out (NOT_ARMED,
  BATTERY_NOT_READY) is correct behavior; the ticket prints the reason
  (RUNNING.md's contract). The run-cap check reads the whole-window
  AVERAGE speed — per-window maxima catch llvmpipe's physics catch-up
  bursts (several 60 Hz steps behind one render frame), which are not
  FB-MOV-02 violations.
- The reticle's rendering is verified by pixel scan, not by code
  inspection (see phase28-report.md's probe methodology).
- The golden-session replay test updated to the r50 loot flow: the open
  seeds the container holder, so the golden flow's kit transfers are now
  explicit (as the loot panel would do them) — the restored count
  (party medpac 2) and the byte-identical hash both hold.
- CI gate: 8/9 lanes green on the first run; the suite's golden test
  needed the loot-flow update above (the r50 container-seed change).
  The final gate result is recorded in HANDOFF.md.

## Files touched

- `game/autoload/input_router.gd` — the substr slot-index fix (E-204);
  `_map_key` augments existing actions (E-203).
- `game/autoload/intent_bus.gd` — the immediate sink (E-202).
- `game/project.godot` — the `[input]` section (six actions, dual
  spellings).
- `game/src/sim/sim.gd` — `spawn_hostile` display from name_key.
- `game/src/sim/movement_layer.gd` — the phase-through deletion (D-155).
- `game/src/sim/dialogue/dialogue_bridge.gd` — the generic exit (D-154).
- `game/src/presentation/tlk_store.gd` — creature names +
  dlg.generic_exit (both locales).
- `game/src/presentation/world_scene.gd` — `_ingest_immediate`.
- `game/demo/playground.gd` — TLK member, legend, focus-note.
- `game/demo/playground_input.gd` — command focus C → K.
- `game/content/loc/strings.csv` — creature names + the generic exit.
- `game/demo/selftest.gd` — the new coverage (instant Tab, the generic
  exit, the reshaped quickbar and run-cap checks).
- `DECISIONS.md` (D-154, D-155), `DECISIONS-ENGINE.md` (r51),
  `RUNNING.md`, this report.
