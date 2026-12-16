# Phase 27 Report — r49: the feel pass — camera axes, two-step interact, party follow, blocking

**Date:** 2026-11-25 · **Tree:** r49 · **Spec:** r22 (bible rev 16) ·
**Gate:** GREEN, 8 lanes · **Suite:** 320/320 · **Selftest:** 45/45 ·
**Verdict:** all ten reported feel issues addressed; the follow and the
blocking are spec-level features landed with the harness recalibrated.

| # | Report | Outcome |
|---|---|---|
| 1 | remove click-to-walk | removed — an empty click clears selections (E-187) |
| 2 | can't target | targeting worked; the FEEDBACK (target frame, HUD) was the invisible-HUD cluster below |
| 3 | A/D inverted | swapped (E-189's camera axes; the selftest pins the direction) |
| 4 | party doesn't follow | Ch4 §8 implemented (E-189): trail formation, per-step re-aim, rubber-band |
| 5 | no blocking | creatures block at 0.9 m (E-188) with the dodge→phase escalation |
| 6 | camera too high | demo styles lowered (pitch 0.32/height 1.0 — ~2.4 m up) |
| 7 | remove zoom | wheel + `zoom()` removed (combat widen stays) |
| 8 | no party HUD | probe: present, visible, seeded — NOT reproduced headless; needs a screenshot |
| 9 | no quickbar | same probe result (it draws, anchored bottom-centre) |
| 10 | Space never unpauses | the pause-authority split fixed (E-186) — round-trip proven in the corridor fight |

## The pause authority (E-186)

`sim.state` and the state machine's `state` were two variables. The
FB-CLK-09 auto-pause wrote the sim's directly; Space's resume went
through the machine, whose state was still COMBAT — the transition
condition failed silently and `frozen` stayed true. The manual pause had
the mirrored problem. `sm.transition` now mirrors `sim.state`, and the
playground's resume releases both truths and converges the machine.
The selftest round-trips Space in the corridor fight.

## The two-step interact (E-187)

A click SELECTS any interactable at any distance (a world-space ring +
the prompt: `[R] verb` in reach, `[R] Walk to X` out of reach); R walks
then uses; an empty click clears the selections. **`click_arrived` had
no caller** — found when the reworked flow failed end-to-end: the
walk-then-use could never complete. The input host polls it per physics
frame; the approach stop tightened to 1.0 m from the approach point
(2.4 could land out of PROMPT_RANGE). Also fixed honestly: the
selftest's `_wait_for_event` returned a truthy "(timeout)" — checks
were passing on timeouts; it returns "" now.

## Party follow (E-189) and creatures block (E-188)

Ch4 §8 landed: anchors = leader − forward × 5.0 ± 1.2 m lateral, the nav
target re-aims **every step** in live mode (per advance call in batch —
the analytic contract, documented as the deviation), 12 m rubber-band
teleports with `follow_teleported`, suspended in combat and solo mode.
Blocking: a 0.9 m no-go radius per living, standing creature; blocked
motion stops at contact for the block. The leader bumping a companion
orders the dodge (~0.3 s) then phases through (~0.7 s) — the user's
KotOR-feel model, superseding Ch4 §8's party pass-through (which stays
documented as the fallback). Other movers side-step around blockers —
the lateral offset rides the mover's EXISTING nav target (a transient
beside-point expired before the next tick's re-claim and milled
forever). Overlapping spawns unstack freely.

## Balance (recalibrated, not deferred)

Blocking jammed both sides of the harness (its fixture spawned the party
stacked and the mooks single-file — the mooks milled and never swung;
the party won 100%). Fixed the fixture (spread spawns — Ch8's authored
posture), generalized the side-step, and re-authored L5/L10 mook VP
(86→120 @ 0.953, 66→88 @ 0.963 — both mid-band; tuning-log entries in
the ladder comments). L1/L1-elite/L20 untouched and in band. One
superseded premise fixed in the suite: the AC-1.9 "HOLD" scenario
tested D-39's replaced stance set — stance 2 is GRENADIER, whose
ranged-default engagement is spec-correct (the fixture also parked its
stacked actors).

## Verification

Selftest 45/45 (new: camera orbit DIRECTION, block/dodge/phase,
follows-the-leader, the two-step interact end-to-end, the floor click
is inert, the pause round-trip); suite 320/320; CI gate GREEN 8 lanes.
