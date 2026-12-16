# Phase 26 Report — r48: smooth motion, the conversation-return camera, the HUD stretch, the cuts

**Date:** 2026-11-25 · **Tree:** r48 · **Spec:** r22 (bible rev 16) ·
**Gate:** GREEN, 8 lanes · **Suite:** 320/320 · **Selftest:** 36/36 ·
**Verdict:** movement renders smoothly at any refresh rate, the camera
survives conversations, the HUD scales with the window, and the dialog
camera cuts instead of lerping.

## 1. The movement judder (E-184)

The sim steps at the fixed 60 Hz physics rate; capsules were read at the
render rate. On a 120/144 Hz display several rendered frames showed the
same position, then a jump — the "un-smooth" look. Fix: physics
interpolation. `movement_layer.advance_steps` snapshots each actor's
pre-step position into `render_prev` (a read-only mirror; the sim never
consumes it — the batch path just leaves stale entries behind, which the
snap guard makes harmless), and `world_scene._process` renders
`prev.lerp(position, Engine.get_physics_interpolation_fraction())` with
a >1 m snap for transitions/teleports. The camera rides the capsule, so
it inherited the smoothness for free.

## 2. The conversation-return camera (E-183)

Two stacked defects, both confirmed by a selftest reproduction (written
first, failing, then fixed):

1. **PC clobbers the r44 override on every activation.** Phantom
   Camera's `set_is_active()` does `_center_on_active = center_on_active`
   — it re-seeds the PRIVATE flag from the exported property. The r44
   fix wrote the private flag once at setup; the conversation return
   re-activated the FOLLOW PCam, the export's `true` came back, and
   FRAMED's seat fell to PC's snap-behind-at-target-height. The host now
   sets the PUBLIC `pcam.center_on_active = false`, which survives every
   re-activation.
2. **The dialog-close hand-off asked the wrong table.** With the E-179
   persistent orbit, the service's `resolve_owner_layer()` answered
   MANUAL — a layer the playground never seats. The MANUAL PCam sits at
   the world origin, so the camera teleported there after EVERY
   conversation (the CAMDEBUG proof: `active_layer=6, cam=(0,0,0)`).
   The playground now owns FOLLOW explicitly and DIALOG while the
   balloon is up.

The reproduction also caught a knock-on: with the camera mis-seated, the
floor-click projection missed (both fixed by the same change).

## 3. The HUD stretch (E-185)

The demo HUD was designed at 1920×1080 *pixels* with no stretch mode:
on any other window size the balloon's fixed `position = (160, 640)`
landed its top-left mid-screen (the user's report) and the overlays
overflowed. Now: `window/stretch/mode = canvas_items` +
`aspect = expand`; the balloon is anchored bottom-centre (the 1600×400
design box, 40 px off the bottom); the overlays are FULL_RECT.

**Coordinate-space regression, caught and fixed in the same pass:** with
the stretch on, delivered click events speak CANVAS space while
`Camera3D.unproject_position` speaks WINDOW pixels — every click missed.
`click_at` maps the event through `get_viewport().get_final_transform()`
before the screen-space pick. The selftest's click checks (crew, locker,
floor) pin it.

## 4. The dialog cuts (E-185, user ruling)

Phantom Camera tweens layer switches over the incoming PCam's
`tween_duration` (default 1 s). Zeroed on every layer: entering AND
leaving a conversation is a hard cut (KotOR's behavior; FB-CAM-08's
spirit). The camera service's style-parameter blends (`tick_blend`) are
untouched — only the layer switch cuts.

## Verification

- Selftest 36/36 — new checks: rendered motion steps stay small (and on
  a display, move every frame), the balloon sits bottom-centre, the
  camera re-seats above the floor after a conversation AND tracks the
  leader rigidly (distance-to-capsule constant within 0.35 m).
  Reproduction-first: the camera checks failed before the fix.
- Suite 320/320 (0 errors, 0 failures). CI gate GREEN, 8 lanes,
  exit 0.
- Headless caveat: the headless viewport is 64×64, so the
  balloon-geometry check verifies the anchoring math, not the visual —
  one human glance at `./play.sh` on a real window is the last word
  (and `./play.sh -- --selftest` saves the screenshots).
