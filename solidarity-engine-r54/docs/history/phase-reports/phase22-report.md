# Phase 22 Report — r43: the hybrid heal-on-attack (E-167)

**Date:** 2026-11-24 · **Tree:** r43 · **Spec:** r22 ·
**Gate:** CI GREEN, 9/9 lanes · **Suite:** 314/314 (307 + 7 new) ·
**Verdict:** the last open engine gap is closed — damage+HEAL
crossover abilities heal their caster on a damaging hit, with the
support path's exact discipline.

## What landed

### The combat effect pipeline (E-167)

`_apply_hit_heal_effects` in the director's `_resolve` — the hybrid
abilities (Borrowed Vigor, scientist_t3_x_soldier — BATTERY type with
damage + a HEAL rider) now complete their design when they ride the
attack pipeline:

- **On a damaging hit, the HEAL effects land on the CASTER** —
  KotOR's Drain Life discipline (strike the enemy, the caster heals).
  The spec was silent on hybrid heal semantics; Drain Life is the
  closest KOTOR-sourced reference. **Flagged as an agent decision
  awaiting the user** — the flat effect amount (vs damage-proportional
  like Drain Life) follows the content's explicit `amount` field.
- **The discipline mirrors `_resolve_support_utility`'s HEAL leg line
  for line**: VP rises only below max (clamped), but the D-42 threat
  entry (0.5/pt on the foe's table — the healed is the caster) and
  the `heal_applied{actor, ability, target, amount}` event fire
  regardless — one heal semantics everywhere, so the HUD, ledger, and
  replay never see two kinds of heal.
- **The rider fires on the killing blow** (the hit dealt damage; the
  death cascade runs after it).
- **The early-return gates skip the whole path**: a flat battery
  rejects with BATTERY_NOT_READY before the attack (D-14 — and D-16's
  combat-entry snap means the drain must land mid-fight to bite);
  TARGET_INVALID / OUT_OF_RANGE never resolve, never heal.
- REVIVE on a hybrid is authored nonsense (self-revive mid-fight) and
  ignored by design; pure support utilities never reach the path.
- **Discovered on the way**: this system's FAIL tier deals ladder
  base damage (Ch2 §4.5's ×1 FAIL row — there is no zero-damage
  miss), so the `damage > 0` gate is a safety bound, not a reachable
  miss case with real content. Every resolved attack deals ≥ base.

### Acceptance criteria (tests/test_ac_phase22.gd, 7 cases)

- The hybrid heals its caster on hit (action_resolved + heal_applied
  with the caster as actor AND target, VP +4, battery spent)
- The rider fires on the killing blow (actor_died + heal both land)
- Full-VP mirrors the support discipline (event fires, VP clamped)
- D-42: the foe's threat entry carries damage weight + heal weight
- Flat battery mid-fight: BATTERY_NOT_READY, no hybrid resolution, no
  heal, no VP rise (the requeued basic + the raider's counter still
  resolve — combat is live)
- Invalid target: no resolution, no heal
- The regression that matters: the pure heal (Field Patch) still
  routes to the ALLY through the support path — never the caster

## Verification

```
tools/ci_gate.sh --quick (SPEC_ROOT=…)   → GREEN, 9/9 lanes
  gdUnit suite: 314/314 (307 + 7 hybrid proofs; 0 err / 0 fail)
  lint gate: 30 sets · balance: in band · feel projection: byte-identical
  golden ratchet: PASS · corpus: 0 errors / 0 warnings
```

The golden ratchet and feel projection stayed byte-identical: no
ratchet fixture resolves a hybrid ability, so the new events appear
only when hybrid content is cast — pure addition.

## What remains

- **The [P] name/tuning finals** (65 ability files): the names are
  legal working content; the final pass is Chapter-16 authoring
  workflow and wants the user's eye on the tuning.
- **M-01** (walk/run pace): needs runtime observation of the user's
  own KotOR install — the recipe is theirs; the [M] rows stay marked.
- The cutscene audio steps (Ch12's sequencer vocabulary) — the next
  engine flank if the user wants it.
- The DM translation-export lane for the pirate locale (Ch16
  authoring workflow).
