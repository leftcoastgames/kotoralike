# HANDOFF.md — r54: the bracket placement fix + the map/portrait pass

**Phase 30 (r54, 2026-12-10) landed:** the user's bracket placement
report, root-caused and fixed with POSITION assertions (the thing the
r53 scans lacked); then two more spec'd-never-shipped features.

**E-213 (the report):** "the selection box gets stuck at 0,0 on
multiple targets, sometimes the correct one." The r53 code read
mesh-LOCAL `get_aabb()` values as WORLD coordinates and attached the
segments to the target's parent — every box landed around the parent's
origin; targets idling near the scene origin looked right. **D-162:**
ONE box source (`selection_brackets.box_local` — the target's own
frame, bracket meshes excluded). The world L-marks are authored in that
frame and attached to the TARGET (they ride it); the HUD pair projects
it through `global_transform`. Godot 4.7: AABB transforms are
`t * aabb` — `Transform3D.xform(AABB)` is not a method.

**D-163 — the corner minimap (Ch9 §7/AC-9.7):** north-up arrow,
VISITED-ONLY fog (the room the party STANDS IN becomes visited, per
frame — the old feed marked the whole area on entry, a lie), hostile
dots only while mutually perceived (the phase-3 maps — no radar
through walls), discovered objects once seen, the whole party (leader
arrow + companion dots). ONE datasource with the full map.

**D-164 — portrait click-to-target (Ch9 §4):** the bars expose
portrait hit rects (local → global rect mapping); the click pipeline
asks the widget BEFORE the world pick; one selection authority.

**Verification:** probe54 full PASS — brackets on four target kinds
with POSITION assertions (attachment 16/16, XZ error 0.00–0.08m,
projected rect center 3–83px), minimap (hostile dot perceived-only,
party 3, honest fog), portrait click (the Witch's portrait selects
her). Zero E-lines. Selftest 65/65. CI gate GREEN twice: once after
the E-213 fix, once on the complete changeset — all 9 lanes.

## KNOWN ISSUES / open items for the next agent

1. The r43 baselines (unchanged): decisions ids 18/19/20/152 missing
   from the log; the corpus lane's four INFO items.
2. The minimap's multi-room hiding can't be probed in the demo (both
   areas are single-nav-room); the code path only marks the containment
   room. A multi-room area (the first planet) will exercise it.
3. The full map (M) and the minimap share the snapshot, but the full
   map's render still draws unvisited rooms as dim boxes (the overlay's
   old behavior) — Ch9 §7 says unexplored rooms NEVER render; aligning
   the overlay is a small next-step.
4. The armory elite still sits behind the locked bulkhead (the pips'
   showcase; the corridor raider exercises the non-elite gate).
5. Cutscene audio steps, [P] name/tuning finals, M-01, the DM
   translation-export lane, and content (the first planet, the docks
   chapter) — unchanged.

## How to verify from scratch

```
GODOT=/path/to/Godot_v4.7.2 SPEC_ROOT=. ./tools/ci_gate.sh
DISPLAY=:99 GODOT=... ./play.sh -- --selftest          # 65/65, zero E-lines
DISPLAY=:99 GODOT=... ./play.sh -- --probe54           # brackets/minimap/portrait probe
DISPLAY=:99 GODOT=... ./play.sh -- --probe-entry       # entry placement probe
```

Key map (RUNNING.md): W/S or ↑/↓ move, Z/C strafe, A/D or ←/→ orbit,
Q/E cycle EVERYTHING interactable, R interact (walk-then-use), M map,
Tab switch leader, SPACE resume.
