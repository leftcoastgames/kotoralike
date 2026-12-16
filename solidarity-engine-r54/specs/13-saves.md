# Spec Chapter 13 — Saves & Persistence

**Status:** authoritative · **Depends on:** `DECISIONS.md` (D-04, D-06, D-07, D-08, D-11, D-16, D-21, D-23, D-29, D-30, D-33, D-47, D-52, D-54, D-56 rev 2, D-57, D-64, D-67, D-68, D-70 rev 2, D-76 rev 2, D-78 rev 2, D-82, D-88…D-96, D-97…D-103, D-104…D-110, D-111…D-117), `00-feel-bible.md` (none new — saves are architecture, not feel; the bible is at rev 15), Chapter 1 (§2 layers & valve, §4 phases, §6 determinism & golden replay, §7 states & pause, §8 event catalog, §9 layout), Chapter 2 (§2 entry, §12 events), Chapter 3 (§2 pending picks, §10 harness), Chapter 4 (AC-4.13's field list, §13 handoff), Chapter 5 (§6 store API, §15 handoff), Chapter 7 (§11 containers, §15 handoff), Chapter 8 (§4 enter-skip, §6 world diff, §13 handoff), Chapter 9 (§5 quickbar, §8 hub, §12–13 accessibility/profile, §15 handoff), Chapter 10 (§13 settings profile, §14 handoff), Chapter 11 (§10 transition rules, §14 handoff), Chapter 12 (§6 cursor, §15 handoff) · **Consumers:** Chapters 14, 15, 16 (and the CI harness forever)

## 1. Scope

This chapter delivers persistence: the save-file format and its atomic write discipline, the payload — one section per system, every field the earlier chapters enumerated — the sources-vs-derived rule, the save-as-replay-checkpoint braid that makes saves verifiable, format versioning with pure migrations and the content-pack manifest, slot policy and autosave cadence, save/load legality and their UI contract on Chapter 9's hub, the settings-profile lifetime, crash recovery, and the canonical worked example: the first-planet autosave. What is not here: hub rendering (Chapter 9's zero-state chrome draws the root action row and slot grids from this chapter's data), minigame save internals (D-10 — v1 ships the contract boundary only), replay-log retention policy (Chapter 1 §6 owns the log; this chapter consumes it), and cloud/backup sync (out of scope v1; the file format is sync-friendly by being single-file atomic).

Design intent in three sentences: **a save is a checkpoint in a replay, not a photograph of RAM** — it stores sources (bought stats, dumps, diffs, counters) and re-derives everything else, which is what makes load honest and file format cheap. **Every save is verifiable** — embedded hash, atomic rename, and the CI fork test that replays to the save point and proves load-and-run matches byte-for-byte; corruption is refused loudly, never patched silently. **Nothing the player built is ever hostage to one file** — three-deep autosave ring, crash recovery offers the newest readable slot, and the only things a save ever refuses are the states that would lie (mid-combat, mid-sentence, mid-cutscene — frozen states snapshot fine as autosaves, but manual saves happen when the player owns the moment).

## 2. Position in the machine: the PERSISTENCE layer (D-06)

The save service sits in the PERSISTENCE layer (Chapter 1 §2) beside the replay log: it collects **service dumps** through the same read-only discipline the HUD obeys — each system serializes itself (ChoiceMemory `dump()`, the item service's records, the party service's fields); nothing reaches into `src/sim/` internals to scrape state. Files are **JSON via FileAccess, never `.tres`** (D-06 — embedded-script execution risk; a save file is data a build must be able to trust from anyone's disk), written atomically (§3) and loaded through validation that can refuse (§11). Saves are taken **only at safe points**: between ticks (Chapter 1 §4) or inside frozen states (Dialog/Cutscene/menu pause — the clock is stopped, so the snapshot is exact by construction); the tick in flight always completes first. Wall-clock appears in `meta` only (created_at, playtime) — the simulation never reads it back (Chapter 1 §6 conventions).

## 3. The file: shape and atomicity (D-111, D-112)

One JSON object per slot file:

```
{ "format_version": 1,
  "encryption": null,                      // v1 ships plaintext; D-06's optional hook, reserved
  "payload_sha256": "<hex>",               // over the canonical serialization of "payload" only
  "meta":     { save_id, created_at, playtime_s, kind: MANUAL|AUTO, trigger,
                area_key, leader_name, leader_level, screenshot_ref },
  "payload":  { clock, party, sheets, items, world, memory, suspended,
                profile, packs } }         // §4's table, verbatim
```

Writes are **atomic**: serialize → write `<slot>.tmp` → fsync → rename over `<slot>.json`. A crash mid-save leaves the previous file intact; a crash mid-rename is resolved by the filesystem. The hash covers `payload` only (meta carries timestamps a re-save would legitimately change — §5's round-trip test depends on this split). Loads verify the hash first and refuse on mismatch (§11) — a save file is never partially trusted.

## 4. The payload: one section per system (D-111)

Every field below was enumerated by its owning chapter; this table is the contract those enumerations land in:

| Section | Fields | Owning promise |
|---|---|---|
| `clock` | `tick_index`, `run_seed`, `rng_counters{<purpose>:<owner> → draws}` (D-143's named registry, e.g. `bark:npc.crew`) | Ch1 §6 conventions 1/3 |
| `party` | composition (`active[≤3]`, `bench[]`), `leader`, stances, `solo_mode`, auto-level flags, per-companion flags | AC-4.13, Ch4 §2 |
| `sheets` | per party actor: `xp`, `level`, bought stats, `spent_stat_points` (ordered — the 4/8/12/16/20 history Ch9 renders), `learned[]` (ordered), `armed{}` , `pending_picks[]` (level-up + banked auto-level, source-tagged), `vp_frac`, `battery_segments` | AC-3.10, Ch3 §2, AC-4.13 |
| `items` | inventory records `{item_id, count, upgrades[]}`, 9-slot assignments, per-area container states `{looted, contents, bash_broken[]}` (draws persisted, Ch7 §11, Ch10 §11). ~~materials, licenses~~ (R21 cut: Ch7 §3 makes materials and licenses ordinary inventory items — a `materials`/`licenses` sub-section would be a second representation of `items.inventory`; the serializer has no such keys) | Ch7 §15 |
| `world` | `area_key` + entry point, per-area diffs: `killed, looted, moved, triggered_once, doors_locked/unlocked, discovered, unlocked{object, method}, stations_enabled, reaction_fired` | Ch8 §6/§13, Ch10 §11 |
| `memory` | ChoiceMemory `dump()` (both scopes, flags + counters), consumed `once` watches, journal `{quest → entry}` | Ch5 §6/§15 |
| `suspended` | exactly one non-null: `dialog{convo, node}` (resume-at-node, D-67) or `cutscene{cutscene_id, step_index, entered_from}` (Ch12 §6) — **harness-only** (R21: no play-reachable writer; §9) | Ch5 §15, Ch12 §15 |
| `combat` | present iff saved during tactical pause: `initiative[]{actor, score, position}` in order, per-actor `queues[]` (slot contents + `granted_by` flags), `threat{actor → {actor: value}}` tables, `battery{actor → segments}`, `telegraphs[]{actor, ability, resolve_tick}`, `rng_counters` continuation | R21 (C-4 resolution); Ch2 §3/§6/§7, Ch3 §7 |
| `profile` | settings profile verbatim incl. `schema_version` (D-96), quickbar pages per character (D-68) | Ch9 §5/§15, Ch10 §13/§14 |
| `packs` | `{pack_id → version}` of every content pack in the layer stack (core → chapter → patch, D-07) | D-07/D-114 |

No currency field exists anywhere (the moneyless lint, Ch9 §9 — extended here: the serializer has no such key to write).

## 5. Sources saved, derived rebuilt (D-111)

The save stores **sources**; everything derivable is rebuilt on load by the same pure functions the live game uses: effective stats from bought + gear (D-34 rev 3 / D-75 rev 2), max VP from the sheet (FB-CBT-21), ability availability from learned sets + tree gates, gear-granted quickbar entries from equip state (they appear and disappear with it — Ch9 §5). Nothing presentational persists at all: no camera state crosses a load (D-97, Ch11 §10's rule), no HUD state (zero-authoritative, Ch9 §1), no AI/BT internals — trees re-derive from world state, asserted by AC-4.13's save-diff method now generalized (AC-13.3). The **one deliberate exception**: `armed{}` states are stored even though replay can derive them — a pure load has no event history to replay, arming predicates read *history* (last miss, last kill), and re-walking history at load would be replay at the wrong layer. The exception is paid for: CI cross-checks stored armed states against replay-derived ones every golden-save run (AC-13.7) — drift is a build failure, not a player's problem.

## 6. The checkpoint braid: a save is a verified replay checkpoint (D-113)

Every save carries `{run_seed, tick_index, rng_counters}` — the three things a replay needs to continue from this point. The CI **fork test** (the save-format verification Chapter 1 §6 promised): take a golden save, then (a) load it and run N ticks, (b) replay the log from run start to the save point and run N ticks — the two event streams must be **byte-identical**, which proves the payload captures exactly what the simulation needs and nothing it doesn't. Stream counters continue across restore: a loot draw made one tick after load matches the draw the uninterrupted run would have made (AC-13.6) — restore is invisible to determinism. Golden-save fixtures live in `examples/save/` and ride every CI run beside the golden replays (D-08).

## 7. Versioning, migrations, and the pack manifest (D-114)

`format_version` starts at 1 and only ever rises; old saves load through a **linear chain of pure migrations** `v1→v2→…→current`, each a function old-dict → new-dict, each with its own fixture, the applied chain recorded in `save_loaded{migrations[]}`. A save whose `format_version` is **newer** than the build knows is refused with `NEWER_FORMAT` — forward-compat is a named error, not a best-effort parse (the player is told to update, never shown garbage). The `packs` manifest (D-07's layer stack) records every content pack id and version the save was made with: a missing pack refuses naming the pack (`MISSING_PACK: <id>`); a version older than the save's is the same refusal — layered content cannot half-load. The settings profile's `schema_version` rides the same chain (§10).

## 8. Slots and autosave cadence (D-115)

**Ten manual slots + a three-deep rolling autosave ring** (oldest overwritten, never deleted by the player's save — the ring is recovery, the slots are the player's). Autosaves fire at exactly three triggers: **area transition** (after Chapter 8 §4's enter-once lands — the party stands in the new area, diffs applied; r22/D-149 ordering: a mid-combat escape through a transition publishes `combat_ended{AREA_TRANSITION}` at the boundary *before* this trigger fires, so the escape itself is a legal saved checkpoint — the flight is kept, and the next area's autosave is the first safe moment), **cutscene terminator** (Chapter 12 §15's hook), and **char-gen completion** (the first planet's first save). Triggers are naturally spaced; no timer debounce exists — wall-clock never gates a save. Quick-save keys don't exist (controller-first parity, D-11 — the hub is the one manual surface, identical on every device). Slot names are TLK-safe strings (D-63 validation); rename and delete-with-confirm are slot-grid actions.

## 9. Legality and surfaces: the root action row (D-112)

Chapter 9's hub carries a **root action row** beside its eight tabs — Resume · **Save** · **Load** · Exit — hub chrome Ch9 §8 renders; this chapter owns the entries' behavior. **Save** is enabled exactly when the WORLD sub-state under the hub is Exploration or tactical pause: refused with `save_refused{IN_COMBAT}` when in combat *outside* tactical pause (initiative, queues, telegraphs, mid-round batteries are the most volatile state in the machine), unreachable during Dialog/Cutscene (the Options subset carries no save entry, Ch9 §2). Saving during **tactical pause** is legal and round-trips: the payload's `combat` section (R21, §4) serializes the paused fight wholesale — initiative order and scores, per-actor queues with granted flags, threat tables, battery states, telegraph register, RNG stream counters — and restore resumes the fight at the frozen tick boundary with `combat_started{reason: RESTORE}`. This is the R21 resolution of the three-chapter pull (Ch9 §8's browse-only hub vs this chapter's tactical-pause clause): the schema owns the truth, Ch9 §8 is amended to render Save during tactical pause, and combat-outside-pause save remains refused exactly as v1 intended. **Load** is enabled wherever it is reachable — the root row and FRONTEND (Chapter 1 §7's `FRONTEND → (LOAD) WORLD` edge) — because loading replaces world state wholesale and needs no snapshot. Autosaves obey the same legality by construction: their triggers fire outside combat, outside Dialog and outside Cutscene — none of the three triggers can land mid-sentence or mid-timeline, so the `suspended` section is **harness-only in practice**: the test harness (and only it) writes suspended Dialog/Cutscene payloads to exercise resume-at-node (D-67) and resume-at-step (D-106); a player-facing suspended save never occurs in v1. Restoring such a harness save still resumes at the node/step boundary as authored — the machinery is specified and tested, deliberately unreachable by play. The three autosave triggers stand at exactly three; a fourth (mid-conversation) trigger was considered and rejected in R21 (fights the deliberate-combat pacing and the replay braid). The slot grid renders from `meta` alone — kind, trigger, area, leader, level, playtime, screenshot — no shadow state, same rule as every Chapter 9 screen.

## 10. The profile and player data (D-116)

The settings profile persists **in-save and authoritative** (Ch10 §13): difficulty (D-23), narration register, remaps, comfort fields (Ch11 §14's `zoom_step` and friends) — loading a save loads its profile, hot-applied (D-96). New games are **seeded, not blank**: a boot-time cache of the last applied profile (written on every profile change, outside any save) seeds CHAR_GEN's defaults, so accessibility settings survive into a new run without a save existing — but loading a save always applies *that save's* profile verbatim; the cache never overwrites a character's settings on load. Quickbar pages ride the save as per-character data (D-68 — the page tuned for that fighter loads with that fighter). The profile's `schema_version` migrates through §7's chain with the save that carries it.

## 11. Crash recovery and integrity (D-117)

Boot after an unclean exit offers (never auto-loads) the newest **readable** autosave, named with its trigger and tick — "Recovered: area transition, tick 1,204". Per-slot integrity is reported on the slot grid: verified, refused (`CORRUPT`, `NEWER_FORMAT`, `MISSING_PACK: <id>`, `PACK_TOO_OLD: <id, needed, installed>` — r22/E-122), or empty — refusal is loud and specific; **no file is ever auto-deleted or auto-repaired** (a corrupted slot stays corrupted until the player deletes it deliberately). The `.tmp` orphan an interrupted write leaves behind is cleaned at boot. Manual save refuses are equally specific (`save_refused{IN_COMBAT}`), and every save/load event is narrated (§13) — the blind player hears "Autosaved. Docks, fourth minute" exactly as the sighted player sees the toast.

## 12. Worked example — the first-planet autosave (canonical fixture)

`examples/save/first_planet_auto.json` (abbreviated; the file is **AC-13.2's structure fixture** — `payload_sha256` is null there by design, hash tests generate real saves, and the fork test's saves are generated headless):

```
{ "format_version": 1, "encryption": null, "payload_sha256": "…",
  "meta": { "save_id": "a91f…", "created_at": "2026-11-22T…", "playtime_s": 731,
            "kind": "AUTO", "trigger": "CHAR_GEN_DONE",
            "area_key": "area.first_planet_docks", "leader_name": "—player-set—",
            "leader_level": 1, "screenshot_ref": "shots/a91f.png" },
  "payload": {
    "clock":  { "tick_index": 0, "run_seed": "9d2c…", "rng_counters": { "bark:npc.crew": 2 } },
    "party":  { "active": ["actor.player"], "bench": [], "leader": "actor.player",
                "stances": {}, "solo_mode": false, "auto_level": {}, "flags": {} },
    "sheets": { "actor.player": { "xp": 0, "level": 1, "bought": {"PHYSICAL":8,…},
                "spent_stat_points": [], "learned": [],
                "armed": {}, "pending_picks": [], "vp_frac": 1.0, "battery_segments": 6 } },
    "items":  { "inventory": [{ "item_id": "item.torchsword", "count": 1, "upgrades": [] }],
                "slots": {}, "containers": {} },
    "world":  { "area_key": "area.first_planet_docks", "entry_point": "entry.docks_pad",
                "diffs": { "area.first_planet_docks":
                  { "killed": [], "looted": {}, "moved": {}, "triggered_once": ["trg.docks_arrival"],
                    "doors_locked": {}, "doors_unlocked": {}, "discovered": ["entry.docks_pad"],
                    "unlocked": {}, "stations_enabled": [], "reaction_fired": [] } } },
    "memory": { "store": { "global": { "mutiny.stance": "CHOICE.MUTINY.LOYALIST" }, "npc.captain": { "spared": true } },
                "once_consumed": [], "journal": { "quest.arrival": "entry.landed" } },
    "suspended": { "dialog": null, "cutscene": null },
    "combat":  { },
    "profile": { "schema_version": 1, "…": "Ch10 §13's fields verbatim",
                 "quickbar": { "actor.player": [null, null, null, null, null, null, null] } },
    "packs":  { "pack.core": "0.1.0", "pack.ch1_docks": "0.1.0" } } }
```

Three deliberate reads: the **bark counter** in `clock` (the cold open's variant draws are why restore stays replay-identical), `suspended` both-null (manual-save territory: the world owns the moment), and **`learned` empty** (the synthesized basic is never a *learned* ability, and the starting kit is empty at chargen — D-53/D-54's grants are idempotent, a re-grant at load dedupes, AC-13.12; the fixture's `items` section carries no `materials`/`licenses` keys — §4's R21 cut, r22 fixture sync: the serializer has no such keys, F-40).

## 13. Event catalog additions (extends Chapters 1–12)

`save_written{slot, kind: MANUAL | AUTO, trigger, tick}` · `save_loaded{save_id, format_version, migrations[]}` · `save_refused{slot, reason: IN_COMBAT | CORRUPT | NEWER_FORMAT | MISSING_PACK | PACK_TOO_OLD}` (r22/F-51: E-122's older-pack refusal joins the named set; the engine-side twin of D-114's two refusals) — all narratable in both registers (D-95's lint covers them), all tick-stamped (convention 1: every save references the tick).

## 14. Acceptance criteria (headless, gdUnit4 — the chapter's definition of done)

- **AC-13.1** File discipline: saves parse as JSON with `format_version` + verifying `payload_sha256`; writes are temp-then-rename (harness observes no `<slot>.json` mid-write state); no save path touches `.tres` (negative test); `encryption` is null in v1.
- **AC-13.2** Payload completeness: §4's table is a checklist — a save taken in each legality context contains every field, including AC-4.13's party set, AC-3.10's progression set, Ch5 §15's memory set, Ch7's item/container set, Ch8 §6 + Ch10 §11's diff fields, and Ch12 §6's cursor shape when suspended.
- **AC-13.3** Sources-not-derived: no camera, HUD, or AI/BT-internal field appears in any payload (save-diff test, AC-4.13's method); load rebuilds effective stats, max VP, and gear-granted quickbar entries from sources and they match the pre-save live values.
- **AC-13.4** Round-trip idempotence: save → load → save produces a byte-identical payload (meta excluded by construction); double-load applies grants/enters/triggers idempotently (D-54, Ch8 §4, once-watches stay consumed).
- **AC-13.5** Checkpoint braid: the fork test — load+run vs replay-to-save+run — byte-identical event streams over N ticks, on every golden-save fixture.
- **AC-13.6** RNG continuity: post-restore loot/bash/initiative draws match an uninterrupted run's sequence (counters carried, AC-13.5's mechanical foundation asserted directly).
- **AC-13.7** Armed-state exception: stored `armed{}` equals replay-derived arming at the save tick on every fixture — divergence fails CI.
- **AC-13.8** Legality: manual save enabled exactly in Exploration/tactical pause; refused with `IN_COMBAT` in combat; unreachable in Dialog/Cutscene; load reachable from the root row and FRONTEND; autosaves fire at exactly the three triggers (no timer paths — negative test).
- **AC-13.9** Migrations: a vN fixture loads through the pure chain to current; `NEWER_FORMAT` refuses with the named error; applied migrations appear in `save_loaded`.
- **AC-13.10** Pack manifest: a save with a missing/older pack refuses naming the pack; complete manifests load.
- **AC-13.11** Integrity: a truncated or bit-flipped file fails hash verification and is refused, never deleted or repaired; boot after a simulated crash offers the newest readable autosave with trigger+tick; `.tmp` orphans are cleaned.
- **AC-13.12** Idempotence backstops: the §12 fixture double-loads without duplicating the starting kit, re-consuming the arrival trigger, or re-firing `once` watches.
- **AC-13.13** Profile lifetime: profile round-trips with `schema_version`; the last-applied cache seeds a new game but never overwrites a loaded save's profile (order-dependent test); quickbar pages persist per character (AC-9.5 re-asserted).
- **AC-13.14** Narration & surfaces: the three new events carry terse+verbose templates (D-95 lint); the slot grid renders from `meta` alone (no shadow state — property test with a hand-built meta).

## 15. Handoff

Chapter 9 receives: the root action row entries and the slot-grid data contract (`meta`'s fields; rendering is its zero-state chrome). Chapter 14 receives: nothing to persist — animation state is presentation, re-derived from world state on load (asserted by AC-13.3's absence rule). Chapter 15 receives: the same nothing — audio settings live in the profile, mixer state derives from it. Chapter 16 receives: the content-facing rules — pack ids and versions in every manifest, save-visible ids (area/quest/item/flag keys) are stable public API once shipped, and the golden-save fixtures (`examples/save/`) as the format's regression ratchet. Chapters 1–12's save promises are consumed, not extended: every enumeration cited in §4 lands verbatim.

## 16. Revision history

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-11-22 | Initial chapter. JSON service dumps with atomic writes + embedded hash (D-111/D-112), the payload table consolidating every chapter's enumeration, sources-saved-derived-rebuilt with the verified armed-state exception, save-as-replay-checkpoint with the CI fork test (D-113), format versioning + pure migrations + pack manifest (D-114), 10 slots + 3-ring autosaves at three triggers (D-115), root-action-row legality rules, profile in-save-authoritative + new-game seeding (D-116), crash recovery with loud refusals (D-117), the first-planet autosave fixture, 3 new events, 14 acceptance criteria. No feel constants added — the bible stays rev 9. |
| 2 | 2026-11-22 | **R20 consistency pass:** `rng_counters` keys stated as D-143's full stream names (`<purpose>:<owner>` — §4's table and §12's example fixed from the dot/pipe shorthand); the fixture regenerated to a legal post-chargen sheet (30/30 point-buy spent, learned set empty per D-53 — the synthesized basic is never "learned", choice memory carries `CHOICE.MUTINY.LOYALIST`, the quickbar references `ability.basic_strike`, packs name the base pack). |
| 3 | 2026-11-23 | **Solidarity Engine Phase 0 (R21):** §8/§9/§12 resolved — suspended-save re-scoped harness-only; tactical-pause save legal via the new `combat` payload section (the schema owns the truth over Ch9 §8's browse-only hub, which is amended); the fixture regenerated per D-53/D-54/D-64 rev 3 (learned set empty, bare→`CHOICE.MUTINY.LOYALIST`, quickbar synthesizes the basic from equip); `items.materials`/`licenses` cut (Ch7 owns inventory as items). |
| 4 | 2026-11-24 | **r22:** §12's fixture drops the `materials`/`licenses` keys (F-40/N-3 — §4's R21 cut finally rippled; the engine's writer never emitted them); §13/§11 the save-refusal set gains **`PACK_TOO_OLD`** (E-122, F-51); §9 the area-transition autosave's ordering under D-149 stated (the escape is a legal saved checkpoint); §12's 'learned' read corrected to *empty*. |
