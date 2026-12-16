# Phase 15 Report — the r22 conformance pass I (D-147/D-148/D-149/F-32/F-51, engine-side)

**Date:** 2026-11-24 · **Tree:** r36 · **Spec:** r22 (rev 15 bible) ·
**Gate:** CI GREEN, 9/9 lanes · **Suite:** 242/242 (228 + 14 new) ·
**Verdict:** the four ruled systems are live engine behavior.

Phase D item 1 (the D-150 movement layer) is deliberately NOT in this pass —
it restructures the sim core and rides alone. This pass lands the policy and
rules layer the rulings defined, each test-first.

## What landed

1. **The four policies (D-147)** — `Stance { MELEE, RANGED, GRENADIER,
   SUPPORT }` replaces Aggressive/Ranged/Hold (S-06). `CompanionBT` is the
   four-policy tree: MELEE closes on "the opponent the player is targeting"
   (the leader's `current_target`, new actor field) and claims ARMED
   weaponskills "whenever they arm"; RANGED plants feet and HOLDS FIRE out
   of range (never chases); GRENADIER throws at the best cluster (max
   covered, ZERO allies in blast — holds the grenade when every cluster is
   ally-covered) and runs the ranged leg when the stack is empty; SUPPORT
   medpacs the neediest ally below FB-CBT-30 (0.90 VP) through the item
   pipeline and only attacks when nothing qualifies. Player queues always
   yield the BT (D-59). `_ingest_set_stance` validates 0–3; `cycle_leader`
   assigns the ex-leader the weapon-appropriate default (tags:
   melee→MELEE, ranged/thrown→RANGED).
2. **The leader auto-basic (F-11)** — an idle leader in combat auto-fills
   the basic against their current target, threat fallback: KotOR's Default
   Attack for the player character. The policy fallback (`_fallback_target`)
   replaces `_stance_autobasic`, per-stance aware.
3. **Stealth (D-148 rev 2)** — mode + belt generator (`item.stealth_field_
   generator`, real equipment service, ownership-gated equip) + auto-solo +
   the corrected detection: **one roll per 6-tick window (18 s, FB-CLK-11)**
   from `check:STEALTH`, that single total vs EACH observer's lower-of
   (Spatial, Musical); breaks on ACTION / COMBAT_ENTRY / DETECTED; HIDDEN
   actors are invisible to hostile perception and never open combat by
   proximity. RUNNING break deferred to the movement layer (open).
4. **Combat persistence (D-149)** — the `untarget` intent (FB-INP-18's F
   key) clears targeting, emits `untargeted`, ends nothing; the world
   service's transition gains the **party-gathered gate**
   (`PARTY_NOT_GATHERED` refusal, new reason code) and
   `end_combat_area_transition` (combat_ended{AREA_TRANSITION} through the
   out-of-tick emit path); re-entry resets living combatants via the
   diff-spawn (O-10 confirmed).
5. **Kill credit (F-32)** — `_kill_credit_for`: the resolving action's
   actor first, ledger winner as the environment fallback, SELF_KILL when
   nothing contributed. Both damage paths share it.
6. **Reason enum sync (F-28/F-51)** — ON_COOLDOWN removed; PACK_TOO_OLD,
   CARRY_CAP, LICENSE_REQUIRED, PARTY_NOT_GATHERED join.
7. **The save fork corpus hardened (E-137/E-138)** — the queue,
   current_target, initiative, telegraphs and the grant-fired ledger
   round-trip; out-of-combat restores rebuild the arbitration order. The
   fork property now survives an out-of-combat save point.
8. **Content/services** — `item.stealth_field_generator` (belt family);
   `resolve_medical` (the medpac heal actually applies VP now, ally-targeted
   for SUPPORT); throws consume grenades when the inventory is wired;
   narration templates for stealth_changed/stealth_detected/stealth_broken/
   untargeted.

## The bugs the pass found (E-134, E-135, E-137, E-138)

- **Companion policies never ran** (phase 4 skipped every party actor since
  r3x; the stance fallback drove them) — exposed by wiring the policies.
- **Enemies self-attacked** through the leaked player-target preference —
  caught by the BALANCE HARNESS (win rates saturated 1.000), which is exactly
  what the bands are for. The unit tests missed it; the harness didn't.
- **Four non-round-tripping save fields** (queue / current_target /
  initiative / telegraphs+grant_fired) — caught by the fork corpus test,
  one divergent event downstream of an out-of-combat save.
- **Out-of-combat restores lost the arbitration order** — the fork skipped
  queue pops entirely.

## Acceptance criteria (new suite: tests/test_ac_phase15.gd, 14 cases)

- AC-2.17 (5 tests): toggle gates + auto-solo; BAD_SLOT without the
  generator; **certain detection** (mover 18 vs observer-lower 8: always
  spots) fires ONLY at the 6-tick boundary (tick 6, never earlier);
  **impossible detection** (mover 8 vs 18) survives three full windows;
  HIDDEN never opens combat by proximity.
- AC-2.18: the disengage untarges, `combat_ended` does NOT fire, the fight
  keeps resolving.
- AC-2.19: the idle leader's basic resolves with zero intents; the
  ex-leader's default stance is weapon-appropriate (torchsword → MELEE).
- AC-2.6: attacker-first kill credit; ledger fallback; SELF_KILL.
- AC-2.7 (5 tests): MELEE claims the armed weaponskill; RANGED holds fire
  at range and claims in-band; GRENADIER picks the cluster, skips
  ally-covered clusters, holds when all are covered, runs ranged when
  empty; SUPPORT medpacs < 0.90 (neediest, heal lands, stack decrements)
  and falls to the basic when nobody qualifies; a non-empty player queue
  yields the BT.
- AC-8.2: the straggler blocks the mid-combat transition
  (PARTY_NOT_GATHERED); gathered → AREA_TRANSITION publishes; re-entry
  resets the living raider (full VP, spawn position) while kills persist.

## Updated existing tests

- `test_ac_ch3_ch4` AC-4.6: stance 2 is GRENADIER now (HOLD deleted, S-06) —
  the no-inventory grenadier falls to the ranged leg.
- `test_ac_phase7` 7.13: the mook's VP ×10 — the leader auto-basic kills
  the old mook before the pause-release assertion (F-11's cadence change,
  not a regression).
- `test_replay_save` / `test_ac_phase6`: unchanged assertions, green again
  after the E-137/E-138 round-trip fixes (the stream changes were the
  intended r22 conformance — named here per the re-derivation discipline).

## Verification

```
tools/ci_gate.sh --quick (SPEC_ROOT=…)   → GREEN, 9/9 lanes
  gdUnit suite: 242/242 (0 err / 0 fail / 0 flaky / 0 skipped)
  balance harness: all 5 ladder cells in band (win rates restored)
  vertical slice ratchet: PASS (unchanged)
  spec corpus spec_check: 0 errors / 0 warnings / 25 PASS families
```

## Deliberately deferred (the Phase D queue's remainder)

The D-150 movement layer (per-step movement, movement records in replay,
the 30/60/144 matrix — includes stealth's RUNNING break and the walk-mode
cap); LimboAI vendoring + the BTPlayer port (the hand-rolled BT is
semantics-identical and test-covered; D-03 rev 2's vendoring is the swap);
the addon ports (Dialogue Manager, Phantom Camera); raycast LOS
(D-151's sweep — perception rides radius gates until then); the narration
queue policy's consumer classes; cutscene audio steps; support battery
abilities (no content yet — the leg is structural).
