# Phase 19 Report — r40: vendors, the placeholder content pass, and the support battery pipeline

**Date:** 2026-11-24 · **Tree:** r40 · **Spec:** r22 (rev 15 bible) ·
**Gate:** CI GREEN, 9/9 lanes · **Suite:** 288/288 (278 + 10 new) ·
**Verdict:** the addons are vendored for real, the 60 tree abilities are
authored content, and the SUPPORT stance's battery leg finally has
something to spend — the content pass flushed out a missing resolution
pipeline and a real teardown bug on its way in.

## What landed

### 1. The vendored addons (D-03 rev 2, E-159)

Fetched from the upstream GitHub releases (the network question
answered: github.com reachable; the API was rate-limited to zero, so
asset discovery rode the release HTML pages):

| Addon | Version | License | Form |
| --- | --- | --- | --- |
| Dialogue Manager | v4.2.0 | MIT (Nathan Hoad) | source archive → `addons/dialogue_manager` |
| LimboAI | v1.8.1 | MIT (Serhii Snitsaruk) | gdextension-4.6 release asset → `addons/limboai` |
| Phantom Camera | v0.12 | MIT (Marcus Skov) | source archive → `addons/phantom_camera` |

- `VENDORED.md` records the pins, licenses, and the sha256 of each
  fetched zip; the credits ledger carries the three rows.
- **Binaries slimmed:** LimboAI's zip ships every platform (88 MB
  extracted); the repo keeps the addon tree + the linux x86_64 pair (the
  CI platform). The manifest records the exact asset for re-fetch.
- **Boot-verified on 4.7.2 headless:** after `--import`, the LimboAI
  GDExtension loads live — `BTPlayer`, `LimboHSM`, `Blackboard`,
  `BehaviorTree` all resolve in ClassDB. The port passes have a working
  native runtime to build against.
- **Vendored ≠ enabled:** nothing is turned on in project.godot; the
  ports (dialogue→DM, BTs→LimboAI, camera→Phantom Camera) are separate
  engine passes.

### 2. The placeholder content pass (E-160)

- **The 60 tree abilities authored** — the D-55 wireframe stubs (all
  type-0 melee) are real content now: 28 weaponskills (D-25 arming
  triggers across the vocabulary, grant-on-kill effects, tag-driven
  pairs) and 32 batteries, per the theme mapping (Soldier = direct
  combat, Scientist = support, Engineer = combat powers). Names land in
  both TLK locales and the loc CSV (key parity). Everything is `[P]`
  placeholder-marked — names and tuning are working values, ids are
  pinned (trees/saves/tests never move).
- **The support battery kit** (the Scientist tree): heal tiers 6→14,
  revive 6→12, crossover hybrids. This is what D-147's SUPPORT stance
  was waiting for.
- **The spire nav/rooms authoring:** all three areas carry polys +
  rooms (the armory's route detours around the crate wall — never
  through it; full-edge adjacency throughout).
- **FB-MOV-01/02 filled as [P] placeholders** (0.67 / 1.33 m/s — the
  engine's E-106 stand-ins), M-01's measurement explicitly still
  pending.

### 3. The support battery pipeline (E-160's engine piece)

The kit exposed the gap: **HEAL/REVIVE effects had no resolution path.**
`_resolve` now routes pure support utilities (battery + HEAL/REVIVE +
no damage) outside the attack pipeline — target validation BEFORE the
binary spend (an invalid target never burns the battery, D-14), the
heal mirrors `resolve_medical` exactly (VP clamp + D-42
threat-on-heal) and emits `heal_applied` (the derived catalog picked it
up; the narration template landed with class 2); the revive reuses
`revived`'s event shape. The BT's support leg order: REVIVE battery
first (a downed ally is the deepest need — medpacs cannot), then
medpacs, then the heal battery; `default_claim` threads the db
(optional — old callers unchanged). Hybrids (damage + heal) are not
support utilities; they ride the attack pipeline (their heal effects
wait for the combat effect pipeline — documented).

### 4. A real bug flushed out (E-161)

The spire nav authoring made the world service's area-switch teardown
fire for the first time — it called `.free()` on the RefCounted WorldNav
(an error, and the server RIDs leaked). Teardown is now
`WorldNav.teardown()`: wall bodies, region, map, and physics space
freed server-side; the host dies with its last reference. Caught by the
phase-15 transition test within one suite run.

## Acceptance criteria (tests/test_ac_phase19.gd, 10 cases)

- Vendor integrity: the three addon trees present, plugin versions
  match the pins, licenses in-tree, ledger rows, VENDORED.md sha256
- Content: all 60 tree abilities resolve with real content (BATTERY or
  WEAPONSKILL, never the type-0 stubs), names in both locales; the
  scientist kit carries ≥10 pure support batteries spanning heal AND
  revive
- The pipeline live: heal (claim → resolve → VP lands → `heal_applied`
  → battery spent, no second heal while recharging), revive (claims
  over heal, ally stands at the effect's VP, `revived`), hybrid
  exclusion (Borrowed Vigor never offered as support)
- The spire nav: the host builds from the authored armory (raycasts
  live, LOS blocked through the crate wall — E-105 preserved), the path
  detours around the wall band, the room graph answers near/far

## Verification

```
tools/ci_gate.sh --quick (SPEC_ROOT=…)   → GREEN, 9/9 lanes
  gdUnit suite: 288/288 (0 err / 0 fail / 0 flaky / 0 skipped)
  lint gate: 30 sets (localization parity restored over the loc CSV)
  balance harness: in band; feel projection: byte-identical;
  ratchet: PASS; corpus: 0 errors / 0 warnings
```

## What remains

- **The addon PORTS** (engine passes): dialogue runtime → Dialogue
  Manager, companion BTs → LimboAI (update_mode MANUAL is spec law),
  camera rig → Phantom Camera. The vendors are inert until then.
- **Cutscene audio steps** (Ch12's audio timing vocabulary).
- **M-01's walk/run reference measurement** (the [P] placeholders stand
  in until the reference pass).
- **The content finals**: the [P] names/tuning across the 60 abilities,
  and the combat-effect pipeline for hybrid heal-on-attack abilities.
