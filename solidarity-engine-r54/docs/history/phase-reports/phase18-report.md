# Phase 18 Report — the r22 conformance pass IV: the F-19 narration queue policy (r39)

**Date:** 2026-11-24 · **Tree:** r39 · **Spec:** r22 (rev 15 bible) ·
**Gate:** CI GREEN, 9/9 lanes · **Suite:** 278/278 (262 + 16 new) ·
**Verdict:** one voice, one law — the speech side finally has its queue
discipline, and the classes are law, not vibes.

The r22-resolutions register's engine queue is now **fully closed**:
items 1–9 all DONE across passes I–IV.

## What landed

1. **Template class annotations** (E-156): all 83 TEMPLATES entries
   declare `"class": 1|2|3` — 1 combat outcomes (damage, downed, kills,
   refusals, the fight's frame, reinforcements); 2 state changes
   (stealth/arming/battery/stance/target changes, discovery,
   progression, loot, world state); 3 telemetry (queue mutations,
   movement records, bookkeeping, transitions, cutscene machinery). The
   lint's `ch9_narration_coverage` set now **fails CI** for any template
   without a class in range — "coverage without law" (the r20 gap) is
   closed at last.
2. **The narration consumer** (`game/src/presentation/audio/narration_consumer.gd`,
   E-156/E-157): the queue policy as a pure state machine —
   presentation-local (INV-01), zero sim writes, hearing exactly what
   the HUD hears on the same flush, reading the profile per batch
   (mid-session flips work, AC-10.12).
3. **The policy, stated as machinery:**
   - *Priority classes:* the queue is stable-sorted by class; same-class
     in event order; a class-N+1 utterance never pre-empts a queued
     class-N one
   - *One utterance per actor-group:* per combatant-subject the
     highest-class line speaks; several class-1 damage-family hits
     coalesce into the new `hits_taken` template — "{count} hits,
     {total}." — the law's "Two hits, nine total", never "Hit for five.
     Hit for four." The player's own action lines are exempt (the
     controlled actor is never coalesced away)
   - *Pre-emption:* a class-1 arrival cuts a speaking class-2/3 line
     mid-utterance; class-1 never cuts class-1. Dialogue-flow events
     bypass the queue; while Dialog runs the queue holds
   - *Suppression:* `intent_rejected` repeats (same reason, one tick)
     collapse to one; the terse register drops class-3 (the verbose
     register keeps everything)
4. **The pacing model** (E-157): one utterance starts per tick boundary
   (the 3 s tick is the line budget at rate 1.0); the runtime's
   duration-based pacing refines it when audio exists. Deterministic,
   headless-provable.

## Acceptance criteria (tests/test_ac_phase18.gd, 16 cases)

- Every template declares a class in 1..3 (the suite's mirror of the
  lint's new assertion)
- Class ordering: the class-3 line queues behind the class-1 one, never
  ahead; class-1 pre-empts a speaking class-2 line (the cut flag proves
  the interruption); class-1 never pre-empts class-1
- Coalescing: two hits on one subject = ONE summary line (both
  registers); different subjects both speak; the highest class wins per
  subject; the player's action speaks even when the target's group
  would coalesce
- Suppression: three rejections, two with the same reason → one dropped,
  two spoken/queued; terse drops class-3; verbose keeps it
- Dialogue: `line_shown` bypasses while the queue holds; the drain
  resumes after Dialog ends
- Profile flips mid-session (terse line then verbose line, same
  consumer)
- **INV-01 proven with teeth**: a real 4-tick fight run twice — consumer
  attached vs detached — the event-log hashes are byte-identical, and the
  attached run actually spoke
- The whole-fight smoke: every spoken line renders non-empty; when the
  flushes stop, the queue drains to zero within its own size (the
  coalescing + class-3 drops keep production near the drain rate)

## Verification

```
tools/ci_gate.sh --quick (SPEC_ROOT=…)   → GREEN, 9/9 lanes
  gdUnit suite: 278/278 (0 err / 0 fail / 0 flaky / 0 skipped)
  lint gate: 30 sets — ch9_narration_coverage now asserts the classes
  balance harness: in band; feel projection: byte-identical;
  ratchet: PASS; corpus: 0 errors / 0 warnings
```

## The engine queue after this pass

**CLOSED — items 1–9 of the r22-resolutions register all DONE**
(r36/r37/r38/r39, passes I–IV). What remains is beyond the register's
engine list: the addon vendoring ports (LimboAI / Dialogue Manager /
Phantom Camera, D-03 rev 2 — needs the vendor zips fetched), cutscene
audio steps, support battery ability content, and M-01's walk/run
reference measurement — plus the content-side spire nav/rooms authoring
noted at r38.
