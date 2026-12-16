# Untitled KotOR-like — Engine Spec (r22)

The engine specification for a classless, deliberate-combat RPG in the spirit
of classic 2003-era BioWare — built on **Godot 4.7.2 / GDScript-first**
(D-01…D-03, pinned in `TOOLCHAIN.md`), authored chapter by chapter. Every
chapter is implementable **headless**: pseudocode, data schemas, and
acceptance criteria an AI coding agent can implement and self-verify against.

**This corpus lives inside the engine repo** (r22, E-133's unification): the
corpus root is this directory — `specs/`, `examples/`, `scripts/`, this
README, `DECISIONS.md`, and the resolutions registers. The engine itself
(`game/`, `tools/`) builds from this spec; `scripts/spec_check.py` runs as
the CI gate's optional `SPEC_ROOT` lane. The uploaded r20 originals (a
read-only evidence copy) live outside this tree and are never edited.

## Reading order (for any agent working on this project)

1. **`DECISIONS.md`** — the decision log. Authoritative; read before
   proposing anything. `locked` = do not relitigate; `default` = tunable;
   the superseded and revision registers record what changed and why.
   **R22 (2026-11-24) is the current ruling round**: D-147…D-152 plus
   revisions to D-03/24/34/39/45/59/94/144 — user rulings from the gap
   analysis; see `r22-resolutions.md` for the per-finding dispositions.
2. **`specs/00-research-and-references.md`** — the research dossier: legal
   framework (what may be read, vendored, or shipped), feel-values with
   per-engine attribution, the addon shortlist re-baselined on 4.7.2, and
   the **declared-deviations table** (§2) — what departs from KotOR and why.
3. **`specs/00-feel-bible.md`** — every tunable constant (`FB-XXX-nn`),
   with provenance and a measurement protocol (rev 16 — the r47 movement ruling).
4. The chapters, in order (each names its dependencies and consumers in its
   header).

## Layout

| Path | Contents |
|---|---|
| `DECISIONS.md` | Decision log, D-01…D-152, superseded + revision registers, open items O-01…O-11 |
| `specs/00-research-and-references.md` | Research dossier + the declared-deviations table (r22) |
| `specs/00-feel-bible.md` | All tunable constants + measurement recipes M-01…M-13 (**rev 16** — R21's FB-CLK-08/FB-DLG-01/FB-CRD fixes; r22's combat-local parity fix, FB-CLK-10, FB-CBT-30, the FB-CBT-03 removal, deviation labels; **r47's movement ruling: walk 1.0, run 6.0, run is the default**) |
| `specs/01-architecture-and-game-loop.md` | Ch. 1 (**rev 6**) — layers, the one-way valve, clocks, tick phases, ability model, determinism/replay, **§6.1 the movement & input authority (D-150, r22)** |
| `specs/02-combat-director.md` | Ch. 2 (**rev 8**) — lifecycle & the three exits (D-149), initiative, 3d6+MOS with choose-best pairs, **the stealth system (D-148, §4.6)**, **the four stances (D-147, §7)**, AoE, targeting, balance harness |
| `specs/03-progression-and-trees.md` | Ch. 3 (rev 5) — XP/level-up, point buy, classless trees, `grant_action`, chain inspector, v1 topology |
| `specs/04-party-and-companion-ai.md` | Ch. 4 (**rev 5**) — party service, one-leader control, solo mode, **the four-policy LimboAI tree (MANUAL ticking, §5–§6)**, continuous following, auto-level |
| `specs/05-dialogue-and-choicememory.md` | Ch. 5 (rev 8) — **Dialogue Manager v4.2.0 integration (vendored, D-03 rev 2)**, ChoiceMemory + watches, stat-thresholded gates, reading-first pacing |
| *(no chapter 6)* | **The numbering skips 05 → 07 by design**: chapter 06 was never drafted (HUD content landed as Chapter 9; the minigame contract boundary lives in Ch13 §1, D-10). The gap is deliberate and chapters 07–16 do not renumber. |
| `specs/07-items-and-equipment.md` | Ch. 7 (rev 4) — ItemData family, 9 slots with choose-better two-weapon (metric: expected damage per swing), effective stats, licenses + caps, **the support-item condition table (§8, D-147)**, the stealth field generator (§7, D-148) |
| `specs/08-world-and-encounters.md` | Ch. 8 (**rev 4**) — area architecture, **Godot-native navigation & LOS (D-151, §3)**, the zone-transition combat break (D-149, §4), per-step perception, idle leashes / unbounded pursuit, encounters, the reference ladder |
| `specs/09-hud-and-menus.md` | Ch. 9 (rev 7) — zero-state HUD, pause tree, party bars with the four stance glyphs, printer refusal codes, honest maps, the eight-tab hub |
| `specs/10-interaction-and-accessibility.md` | Ch. 10 (rev 6) — the Interactable contract, gates, locks/bashing, **the narration queue policy (§12, r22)**, settings profile, voice annex |
| `specs/11-camera.md` | Ch. 11 (rev 1) — pure-presentation camera, the six-layer Phantom Camera priority stack, CameraStyle data, comfort suite |
| `specs/12-cutscenes.md` | Ch. 12 (**rev 4**) — data timelines with the **closed step vocabulary incl. `sound`/`music`/`vfx` (r22)**, the pure cursor with the memory-fold rule, travel-to-mark through the one locomotion system (E-119) |
| `specs/13-saves.md` | Ch. 13 (**rev 4**) — JSON service dumps, payload hash, refusals (IN_COMBAT, PACK_TOO_OLD), migrations, 10 slots + 3 autosave triggers, the r22-synced fixture |
| `specs/14-animation.md` | Ch. 14 (**rev 4**) — the bus-is-the-only-animator bridge, one AnimationTree locomotion, **the stated windup/contact anchoring (r22, §5)**, the slot-hook ↔ Odyssey-hook mapping (§8) |
| `specs/15-audio.md` | Ch. 15 (rev 3) — the bus-is-the-only-conductor, six buses, music state maps, the cue table, the one voice pipeline |
| `specs/16-content-and-pipeline.md` | Ch. 16 (rev 4) — data over closed schemas, the one lint gate, save-visible ids, the four-station import pipeline, the vertical-slice ratchet, inline credits |
| `examples/` | Data-model seeds — **37 files, the engine's re-derived set (r22 citation sync)**: `abilities/` (schemas + 5 `.tres`), `ai/` (bt_pick_target, bt_claim_empty_slot, bt_follow_leader), `audio/`, `camera/`, `creatures/`, `cutscene/` (data + the mutiny cold-open), `dialogue/`, `encounters/reference_ladder.json`, `feel_constants.json`, `interaction/`, `items/`, `party/companion_roster.json`, `pipeline/` (lint_runner, pack_manifest, credit_queue), `profile/`, `save/first_planet_auto.json` (the golden fixture), `trees/` (2) |
| `scripts/mos_table.py` | Computed 3d6 reference tables — the source every probability figure in Chapters 2–3 is verified against |
| `scripts/gen_feel_constants.py` | Feel-bible → JSON regenerator (byte-equality CI gate; encodes bible rev 15) |
| `scripts/spec_check.py` | The structural spec checker (23 check functions; scoped to the corpus paths, r22) — file-existence, bible↔JSON bidirectional value comparison, closed-vocabulary closures, fixture validation, computed math, cross-reference integrity, README rev drift |
| `scripts/r22_history_repair.py` | The r22 history-register repair (N-1): renumbered every chapter's revision rows monotonically after R21's mid-table insertions |
| `r21-resolutions.md`, `r22-resolutions.md` | The per-round resolution registers — what each review finding became, and who decided |

## Chapter status

Done: **0** research + feel bible (**rev 15**) · **1** architecture & game loop
(**rev 6**) · **2** combat director (**rev 8**) · **3** progression & ability
trees (rev 5) · **4** party & companion AI (**rev 5**) · **5** dialogue &
ChoiceMemory (rev 8) · **7** items & equipment (rev 4) · **8** world &
encounters (**rev 4**) · **9** HUD & menus (rev 7) · **10** interaction &
accessibility (rev 6) · **11** camera (rev 1) · **12** cutscenes (**rev 4**) ·
**13** saves (**rev 4**) · **14** animation (**rev 4**) · **15** audio (rev 3) ·
**16** content authoring & pipeline (rev 4).

**r22 (2026-11-24) closed the review's design gaps under the user's
rulings** — the four-stance companion auto-use, the full stealth system with
the user's roll formula, the KotOR combat-persistence model (disengage button
+ zone-transition break), the movement & input authority, Godot-native
navigation/LOS, and the addon vendoring decision (D-03 rev 2). The mechanical
drift batch (F-04, F-20…F-57) landed with it; the R21 history-row corruption
was repaired. The engine ladder has since closed (r36–r44: the movement
layer, stealth, the four-policy BTs, the disengage, Godot-native nav, the
addon ports, and the rendered human-playable playground — `RUNNING.md`
plays it); what remains is **content** — the ability name/tuning finals,
the first planet, the docks chapter — measured by Chapter 16's one lint
gate, the vertical-slice ratchet, and the corpus checker's zero-error run
(`SPEC_ROOT=… tools/ci_gate.sh`).

## Conventions that hold repo-wide

- **No d20** (D-31): every roll is `3d6 + (best of stat pair − 10) + mods` vs
  a DC that *is* the defender's best of a declared pair — both sides
  choose-best (D-33/34), reading **effective** values (D-34 rev 3/D-75 rev 2;
  the sheet and gates read *bought* stats). +MOS stacking is uncapped
  (D-36 rev 3); two-weapon fighting is choose-better on **expected damage
  per swing** (r22); the balance harness watches it all.
- **Binary battery** (D-14): battery abilities cost the whole battery; 18 s
  combat recharge; snap-full at combat entry.
- **Text lives in translation keys** (TLK discipline) — except dialogue
  lines, which localize through Dialogue Manager's own export (D-63).
- **Determinism** (D-150, the envelope): seeded per-actor RNG streams
  (enum-named keys), stable iteration order, ticks as the only clock,
  **movement records in the replay** — golden replays must reproduce event
  streams *and* positions byte-identically at 30/60/144 fps (Ch. 1 §6/§6.1).
- **Saves are JSON, never `.tres`** (D-06); content ships as layered PCK
  packs (D-07).
- **Declared deviations live in one table** (research §2, r22): a deliberate
  simplification is not an error — an unlisted one is a gap. New deviations
  are spec revisions to that table, exactly like reason codes (D-144).
