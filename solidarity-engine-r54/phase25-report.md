# Phase 25 Report — r47: the movement ruling, camera authority, model facing, the approach ring

**Date:** 2026-11-25 · **Tree:** r47 · **Spec:** r22 (bible rev 16) ·
**Gate:** GREEN, 8 lanes · **Suite:** 320/320 · **Selftest:** 32/32 ·
**Verdict:** movement has real speeds, the camera has exactly one
authority, the models visibly face where they walk, and the speed ruling
flushed out a latent chase bug in auto-basic.

## The movement ruling (M-01 closed, bible rev 16)

User ruling: **walk 1.0 m/s, run 6.0 m/s** — the animation-reference
values; **run is the player's default**, walk is cutscene and
travel-to-mark locomotion. The bible rows, the revision register (row
16), the generator and both JSON copies moved together (byte-equality
verified by the gate's feel lane; status `locked` — the checker's
legend only knows locked/tunable/pending). `MovementLayer`'s constants updated;
the playground input host stamps `run` unless SHIFT is held (SHIFT
walks). The engine contracts around speed are untouched and re-proven:
the stealth-walk cap, the RUNNING break, the mm-grid snapping, the
mid-window edge semantics (their phase-16 tests updated to the new
displacements: 3.0 m walk / 18.0 m run per tick, one step ≈ 1.7 cm,
the discovery crossing at step 570).

**Balance (report-and-defer → nothing owed):** the quick harness stays
GREEN — every cell in band (largest drift Δ0.012 on ladder_L1_elite,
band ±0.05), TTK identical in all five cells. Faster approach did not
move the outcomes; no recalibration deferred.

## Camera authority (E-179)

The user's model: the camera MOVES WITH the player — strafing keeps the
relative orientation; it never plants and never eases back; only A/D
(and the wheel) rotate it. Two violations found and removed:
1. **FB-CAM-11's ease-back** — the service decayed the orbit toward zero
   whenever the leader moved. The service gains `orbit_ease_back`
   (default `true` — the spec behavior stands); the playground opts out.
2. **The snapshot-era capsule lerp** (`lerp(delta * 6)`) — with live
   60 Hz positions it was pure lag: ~1 m of trail at run speed, and a
   forward drift after every stop. Capsules now read the sim position
   directly.

Movement forward is the camera's real basis (`-basis.z` flattened), so W
is exactly the way the camera faces (the old camera→leader derivation
degenerated on the follow axis). Selftest proofs: strafe drift
0.00 m, `manual_orbit` bit-identical under strafe, orbit sweep and zoom
unchanged. Combat widen (FB-CAM-13) stays ON per ruling.

## The testable facing (E-180)

Every capsule yaws toward its own frame-to-frame displacement at
12 rad/s (FB-MOV-08's demo value, [M] pending) and carries a
programmatic FRONT/RIGHT/BACK/LEFT **TextMesh word ring** (FRONT on
local +Z — the wedge's side). The words yaw with the rig, so facing is
readable from any angle — the required engine bit made human-checkable
until a real model exists. One honest deviation from the requested
"texture": a UV-baked texture was rejected because the CapsuleMesh
unwrap's orientation cannot be verified headless (and renders blank
without a display); the word ring is programmatic, renders everywhere,
and is trivially swappable for baked art later.

## The grey-box flourish (E-181)

X drove the strike state (an orange lunge) — misleading. `flourish` is
now its own visual state: the wedge (the weapon proxy) spins one full
revolution over 0.5 s and settles to idle. The real flourish remains a
Chapter-14 animation asset.

## E-182 — the approach ring (the real bug the ruling exposed)

The AC-1.9 probe showed the witch TELEPORTING between two points with
the distance pinned at 3.0 m and zero resolves: at the placeholder
0.67 m/s, auto-basic's APPROACH (nav target = the enemy's CENTER) was
re-checked by the arbiter before arrival; at 1.0 m/s (let alone 6.0),
two mutual approaches covered the whole gap in one tick, swapped
positions every tick, and never engaged — an infinite chase. The
approach now walks to a point on the engage ring
(0.8 × FB-CBT-12's 2.0 m standoff); AC-1.9 converges (dist 0.2 m,
resolve at tick 3, combat ends tick 5). Masked since Phase 7 by the
slow placeholder speed.

## Verification

- Suite 320/320 (0 errors, 0 failures; the gate judges the Overall
  Summary line — the runner's exit 101 is the documented orphan noise).
- Selftest 32/32 — new checks: strafe moves the leader (5.30 m per
  0.9 s ≈ 5.9 m/s), strafe does not rotate the camera, the camera moves
  with the player (drift 0.00 m), the capsule faces its motion
  (yaw err 0.00 rad), the flourish lifecycle (starts, settles).
- CI gate GREEN (8 lanes): suite, lint + seed-violation inverse, balance
  quick, feel byte-equality, MOS tables, golden ratchet, vertical slice,
  corpus checker.
- Screenshots on a display run (`./play.sh -- --selftest`) — the word
  ring's readability is worth one human glance; the numbers above are
  the headless proof.
