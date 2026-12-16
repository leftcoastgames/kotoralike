# Phase 20 Report — r41: the addon ports (LimboAI, Dialogue Manager, Phantom Camera)

**Date:** 2026-11-24 · **Tree:** r41 · **Spec:** r22 ·
**Gate:** CI GREEN, 9/9 lanes · **Suite:** 297/297 (288 + 9 new) ·
**Verdict:** D-03 rev 2's three ports have landed — the hand-rolled BT,
dialogue runtime, and camera rig are replaced by the vendored addons, and
every claim/event/hash contract held byte-identical through the swap.

## What landed

### Port 1 — LimboAI (E-162): the tree is the driver

`default_claim` drives a real LimboAI behavior tree
(`content/core/ai/companion_policy.tres`):

- **One persistent BTPlayer per companion**, `update_mode = MANUAL` (F-23 —
  the engine default PHYSICS ticking is wrong for a tick-quantized sim);
  phase 4 fires exactly one `update(delta)` per tick per active tree.
- **Custom tasks** (`bt_policy_action.gd` / `bt_policy_condition.gd`)
  delegate to the SAME leg functions — the tree reproduces the
  hand-rolled control flow exactly: guards → enemy branch → the stance
  switch (GRENADIER is ONE leg so the hold rule never falls through).
- **Parity by construction and by proof:** the golden replay, fork
  corpus, balance harness, and the 14 phase-10/15 policy expectations all
  pass unmodified; the phase-20 parity battery walks five scenarios
  (every stance, enemy, queue-owned) asserting the tree's claim equals
  the legs' claim.
- Headless recipe (probed and recorded): `agent_node = ^"."` +
  `set_scene_root_hint` + `_initialize_bt()`, vars on the INSTANCE's
  blackboard via `get_var`/`set_var`.

### Port 2 — Dialogue Manager (E-163): the compiler and walker are DM's

- The cold open is authored in **DM syntax** (`{id, source}`) —
  compiled at runtime headless, walked via `get_next_dialogue_line`.
  The hand-rolled node dict is gone (runtime rewritten, fixtures
  re-authored).
- The `do set_choice(...)` mutations execute through a **state adapter**
  routing to the bridge's own mutation vocabulary — the same
  ChoiceMemory writes, the same events, DM never touches the sim.
- The bridge's valve contract is unchanged: entry/exit, gates
  (`[#gate: INTERPERSONAL 16]` folds to the pure-threshold dict),
  presence hiding (`[#if-present: x]`), pacing (FB-DLG), and every
  event shape — the phase-3/7/12 conversation tests pass unmodified.
- Line text = TLK keys (D-63 discipline); the line cache guarantees a
  node's mutations can never re-run on re-reads; the id registry scans
  the DM-form choice keys (`flag.mutiny.stance` still enumerated).

### Port 3 — Phantom Camera (E-164): the rendered side finally exists

`camera_host.gd` — the render rig the service's doc always promised:

- A `PhantomCameraHost` under a real `Camera3D` (PC's contract: the
  host's parent IS the camera) + **one PCam per D-98 layer**.
- **PC's priority system IS the D-98 stack:** the owner takes its layer
  value (1–6), the inactive rest at 0 (PC forbids negatives — probed:
  `set_priority` clamps with `maxi(0, value)`); the highest active
  priority owns the camera, exactly one owner per frame, transitions
  tween through PC's native blends.
- The FOLLOW PCam runs **FRAMED follow** (the dead-zone framing the spec
  wanted); the DIALOG PCam seats the three conversation families'
  framing; the manager singleton self-registers when the plugin autoload
  hasn't (idempotent, headless and ship both work).
- **INV-01 with teeth:** the same fight with the host attached and
  driven vs detached — the event-log hashes are byte-identical.

## Acceptance criteria (tests/test_ac_phase20.gd, 9 cases)

- The policy tree loads with the stance structure (guards → enemy →
  4-stance switch); **every companion BTPlayer is MANUAL** (F-23, the CI
  law); the parity battery (5 scenarios) — tree claim == leg claim
- The cold open is DM source (no node dict), compiles, walks: entry
  events, three visible options, the loyalist choice's mutations land
  (set_choice + counter via the adapter), the closer plays, COMPLETED;
  the `[#...]` tags parse to the bridge's presence/gate shapes
- The camera host builds the priority stack (6 PCams, FRAMED follow,
  owner/inactive priorities), layer transitions follow the service's
  resolution (DIALOG → 4; closed → AREA, the table's standing owner),
  and the INV-1 hash proof

## Verification

```
tools/ci_gate.sh --quick (SPEC_ROOT=…)   → GREEN, 9/9 lanes
  gdUnit suite: 297/297 (288 + 9 port proofs; 0 err / 0 fail)
  lint gate: 30 sets · balance: in band · feel projection: byte-identical
  golden ratchet: PASS · corpus: 0 errors / 0 warnings
```

## What remains

- The DM **choice-list UI** (the KotOR-aesthetic balloon — ours to build,
  per D-03; the runtime is pull-based and ready).
- The presentation slice wiring the camera_host into the game scenes
  (the test rooms still hand-roll raw Camera3Ds).
- Cutscene audio steps (Ch12), M-01's walk/run measurement, the content
  finals (the [P] names/tuning, the hybrid heal-on-attack pipeline).
