# Phase 30 Report — r53: the interaction pass

**Date:** 2026-12-10 · **Focus:** the user's three rulings on the Q/E
cycle, the selection highlight, and the combat actions menu — plus the
r50 entry-placement item, closed. (r52's report is archived as
`phase30-report-r52.md`.)

## Report 1 — "Q/E only selects party members; it should cycle
everything interactable in the environment"

The cycle read creatures only (D-156's list) — the environment never
entered it. **D-158:** ONE list now: every living actor (hostiles by
distance, then friendly NPCs, then companions) AND every discovered
environment interactable (doors, lockers, bunks, stations, the crew's
talk spot). The selection path splits by what the id IS:

- actors → the combat frame/odds; hostiles only become the attack target
- objects → the frame with their label; the R two-step (walk then use)
  survives unchanged

The crew prop carries the interact_id meta the room builder gives
authored instances; the node lookup falls back to the capsule registry
(companion chat spots). Verified by probe: Q in the bunk room lands on
`npc_crew`, frame "Crew", brackets tracked.

## Report 2 — "still not seeing the combat actions menu above a
targeted enemy"

A spec'd-but-never-shipped feature: Ch9 §6/AC-9.6's "overhead target
icons — the signature KotOR gesture." **D-160 ships it** as
`overhead_menu.gd`: a panel floats above the SELECTED hostile's head —
its name, the leader's head-of-queue ability (the next commitment) with
pre-spend odds REQUESTED from Rules, and the battery pips for elites
only (D-32's telegraph language). Never for friendlies or non-targetable
actors. First run drew nothing: the widget read its own 0x0 rect for the
viewport bounds, so the on-screen guard rejected everything — it now
reads the viewport and is FULL_RECT anchored. Pixel-verified: 807 mint
px at x867..1117 y328..392, directly above the raider's head projection
(y418), with the stalk line connecting.

## Report 3 — "the highlight should be a couple of box corners; it's a
giant brightly colored capsule"

The inverted-hull silhouette (a slightly grown duplicate with front
faces culled, wrapping the whole capsule) read as a filled, brightly
colored capsule. **D-159 retires it.** The highlight is now thin L-marks
at the four vertical corners of the target's own box:

- world-space segments that ride the target and occlude honestly
  (KotOR's look), plus
- a HUD-side pair (`selection_brackets.gd`) that projects the box each
  frame and clamps to the viewport edge off-view.

Pixel-verified HOLLOW on both probe shots: 0 amber pixels in the box
centers (the old silhouette was a filled wrap). The amber that remains
is exactly the corner Ls.

## Bonus: the r50 entry-placement item, closed (E-212)

After a door transition the party landed mid-corridor instead of at the
linked entry mark. THREE stacked causes in the door consumer's
`_enter_area` call, all fixed:

1. the consumer re-entered the area with `entry_point=""` — a SECOND
   transition that re-placed the party at a fallback entry; now the
   route's transition is authoritative and the consumer rebuilds the
   presentation only (`sim_done`)
2. a live click-walk's nav target survived the swap in the OLD area's
   coords — cancelled and nulled for the whole party
3. the queued move STAMPS kept applying after the nav clear (the r49
   drift, resurfacing across a boundary) — `sim.movement.cancel_moves`
   per party member

Probe-verified: the leader stands at the entry mark (0,0,4.5), nav
null, and combat still engages naturally.

## Also shipped

- **D-161:** the target frame's elite battery pips (Ch9 §6: "enemy
  battery pips render for elites/bosses only") — six segments at the
  frame's right edge, the live count, elite-gated.

## Verification

- probe53: P1/P3 PASS, pixel-scanned (brackets hollow; the menu above
  the raider); zero E-lines in the log
- entry probe: PASS (party at the linked entry mark after the door)
- selftest: 64/64, zero E-lines
- CI gate: see HANDOFF (the lanes are E-line-hardened)

## Files touched

- `game/demo/playground.gd` — the unified cycle, select_object, the
  bracket highlight, the widget wiring, E-212's three fixes
- `game/src/presentation/hud/selection_brackets.gd` (new), `overhead_menu.gd`
  (new), `target_frame.gd` (elite pips)
- `game/src/sim/sim_actor.gd` (elite flag), `world_service.gd` (elite
  from the creature's battery flag)
- `game/demo/probe53.gd`, `entry_probe.gd` (the verification probes)
- `DECISIONS.md` (D-158..161), `DECISIONS-ENGINE.md` (r53), the feel
  bible (rev 19), Ch2/Ch9 citations, this report
