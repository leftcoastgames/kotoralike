# Spec Chapter 8 — World & Encounters

**Status:** authoritative · **Depends on:** `DECISIONS.md` (D-04, D-07, D-15…D-17, D-27, D-30, D-37, D-43, D-45, D-59, D-61…D-67, D-73…D-78, D-79…D-87), `00-feel-bible.md` (FB-CBT-21, FB-DLG-06), Chapter 1 (§4 phase machine, §6 determinism, §7 game states), Chapter 2 (§2 combat lifecycle & perception, §3 initiative, §6 threat, §12 balance harness), Chapter 3 (§2 XP pipeline), Chapter 4 (§2 party service, §6 BT machinery), Chapter 5 (§6 ChoiceMemory, §7 watch grammar), Chapter 7 (items, containers, natural weapons) · **Consumers:** Chapters 9, 10, 11, 12, 13, 15, 16

## 1. Scope

This chapter delivers the world layer: area architecture as typed Resources (the ARE/GIT/LYT/VIS/PTH structure mirror), transitions and their loading contract, triggers, world-state persistence, creature activation and perception, the `CreatureData` schema, encounter authoring, NPC reactions that read ChoiceMemory, death/drops/XP, and the reference encounter ladder the balance harness has been waiting for. What is not here: interaction prompts and environment gates (Chapter 10), camera styles per area (Chapter 11 — this chapter stores the reference), cutscene staging (Chapter 12), save internals (Chapter 13 — this chapter defines the per-area fields), music/ambience content (Chapter 15 — refs only).

Design intent in three sentences: **the world is an instance list plus a diff** — an area is authored data (what exists, where), and the runtime holds only what the party changed, which is why saves are small, replays are exact, and "no respawn" is a data stance rather than a rule to police. **Everything that reacts is data on the D-04 event taxonomy** — triggers, reactions, and morale all speak the event-bus grammar, never scripts (no VM, no engine specials). **Encounters are authored combat, not spawned filler** — placement, leashes, reinforcements, and ambushes are data, tuned against a reference ladder that CI fights 10,000 times per cell so the feel never drifts silently.

## 2. Position in the machine: WorldService on the event bus

`WorldService` (`src/sim/world/`) owns area lifecycle, instance spawn/despawn, and the trigger/reaction evaluation passes. It speaks exclusively through Chapter 1's valve: world mutations happen in phase 6 (post-resolution), trigger and reaction evaluation joins watches at **phase 7** (the trigger/script pass — one settlement point for "the world notices what just happened"), and creature AI ticks at phase 4 via the Chapter 4 BT machinery (D-59 — enemies and companions run the same LimboAI stack; only the trees differ). The KotOR event taxonomy lives here (D-04): `heartbeat` (idle cadence, §7), `perception` (both directions, Ch2 §2), `attacked`, `damaged`, `disturbed` (containers), `end_round`, `death`, `dialogue`, `blocked`, `enter`/`exit` (area and trigger volumes), `spawn` — every handler in the game is data listening for one of these, and the debug overlay can print the stream filtered by event type.

## 3. Areas: the module analog (D-79)

An area is typed Resources mirroring the researched structure (mirror structure, author values — D-04):

| Resource (ours) | Mirrors | Contents |
|---|---|---|
| `AreaData` | ARE | id, display name key, camera style ref (Chapter 11), minimap image ref, music/ambience refs (Chapter 15), outdoor/ambient flags |
| `AreaInstanceList` | GIT | the instance list: creatures, doors, placeables (containers, benches, printers), triggers, sounds — each `{ref_id, position, orientation, spawn_flags}` |
| `AreaLayout` | LYT | rooms as boxes with portals — the geometry-level layout the renderer and minimap consume |
| `AreaVisibility` | VIS | room adjacency (authored); the room graph drives perception pre-filtering and the Ch9 §7 honest-map datasource — visibility itself is raycast LOS, below |
| `AreaNavMesh` | PTH | the area's navigation: a baked `NavigationMesh` on a `NavigationRegion3D`, registered on the world navigation map at load (renamed from `AreaNavGraph` r22 — F-09/D-151) |

**Navigation & LOS are Godot-native (D-151, user-ruled 2026-11-24 — r22 rewrites the r20 claim that handed a PTH point graph to NavigationServer3D, an API that does not exist):**

- **Pathfinding:** each area authors a baked navigation mesh; at load it registers on the navigation map. The sim (and the movement layer, Chapter 1 §6.1) queries **`NavigationServer3D.map_get_path`** — synchronous against the map's last-synced state. Navigation maps are **static after load** in v1 (no runtime baking, no mutation): the map syncs once, every query thereafter sees identical state, and `map_get_iteration_id` is asserted stable per area (the server's own drift detector — a mutation would fail CI, not corrupt a replay). **`NavigationLink3D`** connects doorways, ledges, and choke points (bidirectional, `enabled` gated on door state). **`NavigationAgent3D`** drives per-actor path following in the movement layer, with **RVO avoidance disabled** — neighbor-velocity sampling is frame-order-sensitive and would break D-150's replay envelope (declared deviation, research §2; the spec's pass-through and rubber-band rules cover congestion). NavigationServer3D is an experimental class upstream — the pinned 4.7.2 API is frozen by the toolchain, and the corpus's ACs pin its behavior (determinism is ours to prove, not the server's to promise).
- **Line of sight:** **`PhysicsDirectSpaceState3D.intersect_ray`** raycasts against the area's authored **full-height wall bodies** (a dedicated `walls` collision mask, never a general collision layer). One rule serves all consumers: perception LOS (§7), grenade/AoE expansion (Ch2 §8 — blast center to each radius-qualified target, a blocked target is *excluded*, E-105's semantics on the Godot-native mechanism), and camera pull-in (Ch11). Raycasts are issued only from the fixed-step perception sweep and tick phases, against static geometry and live actor positions — deterministic under D-150 because the step sequence, inputs, and geometry are identical under replay.
- **The room graph** (authored rooms-as-boxes + door adjacency) is the cheap pre-filter: a target in a non-adjacent closed room fails perception without a raycast, and fog-of-war is visited-rooms (Ch9 §7). Rooms are data for AI and maps — Godot 4 has no portal system, and we do not miss it.

Packing: each planet/chapter ships as a PCK with layered override priority, most-local wins (D-07) — the KotOR `override/` philosophy without the file-format archaeology. An area's resources are indexed at transition (§4), never mid-play; hot-reload is a dev-build-only affordance.

## 4. Transitions (D-80)

A door or trigger carries `linked_to: {area, entry_point}`. Crossing it schedules an **area transition**, a strict ordered contract: loading screen → clear scene → index target area resources → spawn from the instance list + world-state diff (§6) → place the party at the entry point → run **enter logic on fresh load only** — skipped when restoring a save (the research-verified KotOR discipline: enter scripts firing on top of a restored save was a classic double-fire bug, and our event-idempotence lint enforces the skip). The loading screen is presentation (Chapter 9 renders it from `AreaData` refs); the contract above is the sim's whole involvement.

**Breaking combat by transition (D-149, r22 — the one mid-fight escape).** A transition during IN_COMBAT is legal **only when the entire party is gathered**: every living party member inside the transition's activation radius (Chapter 4 §8: companions auto-follow the leader toward it — walking to the door *is* the gather; a pinned companion blocks the exit until recalled, which is solo mode's cost). On crossing: `combat_ended{AREA_TRANSITION}` publishes (Chapter 2 §2's third exit), the encounter's live state discards, and **the next time the party enters the area the enemies are back in their original state** — spawn positions, full VP, pre-aggro (user-ruled: KotOR does not reset a running combat any other way; enemies chase forever once aggro'd). Destroyed hostiles and looted containers are *not* revived — the world diff (§6) is untouched by the reset; only the living reset (r22 reading of the ruling, flagged in the resolutions register). Enemies never pursue *across* a transition (KotOR's doors are hard boundaries).

## 5. Triggers: world-side watches (D-81)

A trigger is a volume (box/cylinder in `AreaLayout` coordinates) plus a declarative rule — the *same grammar* as Chapter 5 §7 watches, applied to world events: `{id, events: [ENTER, EXIT, HEARTBEAT], when: <condition>, effects: [...], once: bool}`. Conditions read ChoiceMemory and world state (flag set, item held, creature dead, party level); effects are the watch vocabulary verbatim (`xp_award`, `journal_set`, `flag_set`, `companion_recruit`, `unlock_content`, `grant_item`, plus `force_combat` for ambushes and `start_dialogue`/`start_cutscene` as routing effects that hand off to Chapters 5/12). Once-triggers consume themselves and persist as consumed (§6). There is no second scripting system: a trigger that cannot be said in this grammar does not exist in v1, and the lint says so.

**Ambush interrupts are authored, never out-of-band (r22, F-13):** `force_combat` raised while the clock is frozen (Dialog/Cutscene) queues and fires at the state's exit — there is no out-of-band interrupt that restarts a frozen clock mid-scene. KotOR's mid-conversation ambushes are authored beats (the conversation's own effects), and ours are too: put the `force_combat` in the dialogue's end-effects (Ch5 §7) or in an ENTER trigger on the next area's approach volume.

## 6. World state: the diff is the save (D-82)

The runtime world state is the authored instance list **plus a diff**: `{killed[], looted{container_id}, moved{creature_id, position}`, `triggered_once[]`, `doors_locked/unlocked`}`. Nothing respawns in v1 — a cleared room stays cleared, a looted crate stays empty (supply flows from printers and benches now, Chapter 7 §11; a restocking crate would only muddy authored discovery). The diff is per-area, persisted by Chapter 13, and rebuilt exactly by replaying the event stream (§13 here). Area re-entry applies the diff on top of the fresh instance list — the §4 enter-skip guarantees no double-grant, and grant idempotence (D-54/D-78 discipline) is the backstop.

## 7. Activation & perception (D-83)

Creatures exist in two tick regimes. **Idle** (not perceived by, nor perceiving, the party): heartbeat-only — a slow cadence (a data-authored multiple of the base tick) that runs ambient logic (patrol waypoints, idle barks) at negligible cost, deterministically (heartbeats are scheduled on sim time, never wall-clock). **Active**: perceived — full phase-4 BT ticks, threat participation, and combat eligibility. Promotion is perception **firing both ways from the per-physics-step sweep** (Chapter 1 §6.1, r22/D-150 — the *sweep* is per-step, discoveries fold at the next tick's phase 3; Ch2 §4.6's stealth detection rides the sweep's in-range+LOS gate but rolls on FB-CLK-11's 6-tick cadence, D-148 rev 2); `force_combat` promotes instantly regardless of perception (ambushes). Demotion happens only on combat end + leaving perception. The regimes exist for the same reason room-graph pre-filtering does: a large area ticks thousands of cheap heartbeats, not thousands of brains — and because idle cadence is data, a tense area can heartbeat fast and a dead one slow.

## 8. Creatures (D-84)

`CreatureData` (`examples/creatures/creature_data.gd` seed) — the UTC analog as typed Resource:

| Field | Notes |
|---|---|
| `id`, `name_key` | TLK discipline (D-63) |
| `stats` (8 values, d20 scale) | D-33 scale; bought by content, not point buy |
| `vp` | from data (D-43 enemy side — no player formula) |
| `weapon` → item id | natural-weapon `WeaponData` for unarmed (Chapter 7 §4); equipped items use the same slot model |
| `bt_tree` → LimboAI ref | enemy BTs are content trees on the Chapter 4 §6 machinery (D-59) |
| `battery` | per-actor (D-17); boss batteries telegraph (D-16) |
| `threat_params` | overrides for the Chapter 2 §6 table (proximity weight, decay) |
| `drops` → loot table | §10 here; container discipline from Chapter 7 §11 |
| `xp_bounty` | feeds Chapter 3 §2's `xp_gained` — the D-27 curve applies unchanged |
| `perception` | sight radius/cone, hearing radius — the per-physics-step sweep's parameters (Ch1 §6.1; stealth detection rides the same sweep, Ch2 §4.6) |

Faction is a tag on the instance (`spawn_flags`), not the creature: the same mercenary statblock is hostile in one camp and neutral-with-barks in another, which is how authored worlds reuse content without duplicating data.

## 9. Encounters (D-85)

An encounter is data over the instance list: **placement groups** (formation offsets around an anchor), **patrol routes** (waypoint loops with idle pauses), **idle leashes** (out-of-combat only, r22/D-149: a creature that drifted from its anchor during idle wander walks back — once IN_COMBAT, pursuit is **unbounded**: enemies chase forever, no leash radius, no mid-fight reset or heal; the anti-kiting discipline is the zone transition's reset-to-original-state (§4), not a leash), **reinforcement waves** (delayed spawn groups that enter combat by initiative score, D-37, never mid-tick), and **ambushes** (`force_combat` triggers — combat entry reason `SCRIPT`, D-67; the "conversation goes wrong" beat). Morale/fleeing is content space (Ch2 §2 exit already reserves it): a BT branch on `hp_below` that stops fighting is authored cowardice, not an engine mechanic. Encounter pacing guidance: an area's intended difficulty is the sum of its encounter budgets — a `design_budget` tag per encounter (trash / standard / elite / boss) that the ladder (§11) calibrates against.

## 10. Death, drops & XP

On hostile death (0 VP, Ch2 §2): the creature despawns into a **corpse container** — same `{item_id, count, upgrades}` records and the same fixed-list/weighted-table rules as any container (Chapter 7 §11), stream-disciplined (`stream(creature_id, "loot")`), one draw on first open, persisted as looted. `xp_award` fires as a watch-effect-shaped event into Chapter 3 §2 (kill credit = **the actor whose action resolved the kill** — Chapter 2 §5's one rule, r22/F-32: environment deaths fall back to top cumulative damage, ties by actor ID, deterministic); the D-27 curve and the 80% companion share are untouched. Party deaths route to Chapter 2's downed/revive rules (D-41) — no world-side involvement beyond the WIPE handoff.

## 11. The reference encounter ladder (D-86)

The balance harness's calibration input (Chapter 2 §12 named it, R20 delivered it): a **reference encounter set shipped as data** (`examples/encounters/reference_ladder.json`), crossed with reference builds (the Chapter 3 archetype arrays) at **L1 / L5 / L10 / L20** × difficulty (D-23) × gear tiers (gearless / starter / endgame — the effective-stat delta cell's counterpart). CI fights every cell headless 10k times and asserts the win-rate bands (85–95% for competent builds on standard, per Chapter 2 §12) plus TTK, battery-spend, and chain-coverage distributions. The ladder is calibration, not content — its enemy stat blocks are built from the same laws as the party (D-33 scale arrays, FB-CBT-21-mirrored VP, natural-weapon `WeaponData`, D-84 shape), so a band failure indicts the *rules*, not the fixture; it exists so "this boss feels overtuned" is a diff against a number, not a vibe — and every content patch's encounter edits re-run it as the regression ratchet.

## 12. NPC reactions: consequences with a face (D-87)

The no-meter morality engine (D-30/D-64) needs the world to *react*, not just remember. A **reaction rule** is data: `{when: <ChoiceMemory condition + event>, effects: [...]}` — the trigger grammar (§5) pointed at NPCs: a quartermaster who heard about the mutiny stances (Ch5 §11's flags) greets with a cold bark and a **revoked printer license** (r22, F-50: there are no shops or shopkeepers in the moneyless economy, D-76 — licenses and stations are the gates the world actually controls); a faction turns hostile on a flag (`force_combat`); a rescued stranger's `start_dialogue` offers new nodes (Chapter 5 conditions read the same flags). Reaction barks are seeded-variant barks under FB-DLG-06's cooldown (D-66 presentation contract, E-107's sim-side proxy); hostility flips are instantaneous and permanent-ish (world-state diff, §6). Dialogue interjections (Ch5 §6) are the *conversation* face of the same flags — one memory, two surfaces, no meter anywhere.

## 13. Determinism & saves

Every world mutation is an event on the bus: spawns, despawns, kills, loots, trigger consumptions, door states, reaction firings — a replayed stream rebuilds any area's diff exactly (AC-1.10 family). Randomness is stream-disciplined and scoped: `stream(creature, "loot")`, `stream(npc, "bark")` — never a global RNG, never wall-clock (heartbeats schedule on sim time). The per-area save payload (Chapter 13 serializes, this chapter defines): world-state diff, corpse/container looted flags, triggered-once list, reaction-fired markers. Restores are idempotent: enter logic skipped (§4), grants deduped (D-54), once-triggers stay consumed.

## 14. Acceptance criteria (headless, gdUnit4 — the chapter's definition of done)

- **AC-8.1** Area load: fresh load runs enter logic exactly once; save restore skips it; a double-load emits no duplicate events (property test).
- **AC-8.2** Transition contract: the ordered steps hold (loading → clear → index → spawn → place → enter); a mid-combat transition publishes `combat_ended{AREA_TRANSITION}` **only** with the party gathered (every living member in the activation radius — a straggler blocks it); pursuers never cross the boundary; **re-entry resets the encounter's living combatants** (spawn position, full VP, pre-aggro) while the diff's kills/loots persist.
- **AC-8.3** Triggers: fire on volume events only when conditions hold; once-triggers persist consumed; effects are expressible in the watch grammar or rejected at lint; a `force_combat` raised during Dialog/Cutscene queues and fires at state exit (F-13).
- **AC-8.4** World diff: kill/loot/move/trigger persist across area re-entry and save/load; zero respawn paths exist (arch).
- **AC-8.5** Activation: idle creatures emit heartbeats only (no phase-4 ticks, no threat writes); perception promotes both directions; `force_combat` promotes instantly (counters on the event stream).
- **AC-8.6** Creatures: `CreatureData` validates; every cross-id resolves (weapon→item, bt_tree→resource, drops→items); factions come from `spawn_flags`.
- **AC-8.7** XP: kills emit `xp_gained` through Chapter 3 §2 with the D-27 curve and 80% companion share; kill credit is deterministic (resolving-action killer, top-cumulative-damage fallback, ID tiebreak — Ch2 §5).
- **AC-8.8** Drops: corpses are containers under Chapter 7 §11 rules; weighted draws come from `stream(creature, "loot")` and are replay-stable; looted state persists.
- **AC-8.9** Encounters: reinforcements enter by initiative score at tick boundaries (D-37); ambush triggers emit `force_combat` → entry reason `SCRIPT` (D-67); **in-combat pursuit is unbounded** — a pursued actor 30 m past its idle-leash radius is still chased and attacked (no mid-combat reset exists); idle wander returns to anchor out of combat.
- **AC-8.10** Reactions: ChoiceMemory-conditioned reactions fire on their events; bark variants draw from seeded streams under FB-DLG-06; hostility flips write the world diff.
- **AC-8.11** Ladder: `reference_ladder.json` cells run headless in CI at 10k runs; win-rate bands (85–95% standard/competent) and distribution stability (±2%) asserted; L1/L5/L10/L20 × difficulty × gear-tier coverage complete.
- **AC-8.12** Determinism: golden replays reproduce world event streams byte-identically across two runs of the same seed, heartbeats included.
- **AC-8.13** Saves: per-area payloads restore losslessly; restore + immediate re-save produces identical bytes (the diff-is-the-save round trip).

## 15. Handoff

Chapter 9 receives: area/minimap source data (`AreaLayout`/`AreaVisibility`), discovery events, loading-screen refs. Chapter 10 receives: door/container/bench/printer interaction routing, the `force_combat` and `start_dialogue` hooks, environment-check anchor points. Chapter 11 receives: per-area camera style refs. Chapter 12 receives: `start_cutscene` routing from triggers. Chapter 13 receives: every save field defined here. Chapter 15 receives: music/ambience refs per area. Chapter 16 receives: the area/creature/encounter authoring pipeline — this chapter's schemas are its substrate.

## 16. Revision history

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-11-22 | Initial chapter. Area architecture (ARE/GIT/LYT/VIS/PTH analogs, PCK layering), transition contract (enter-once discipline), triggers as world-side watches, world-state diff (no respawn), idle/active tick regimes, CreatureData, encounter authoring (groups/patrols/leashes/waves/ambushes), death-drops-XP, the reference encounter ladder, NPC reaction rules on ChoiceMemory, determinism & save fields, 13 acceptance criteria. |
| 2 | 2026-11-22 | Chapter 10 rev 2 ripple: §1's "environment checks" mention updated to gates (D-90 rev 2 — thresholds, dice live in combat only). No other change. |
| 3 | 2026-11-22 | **R20 consistency pass:** the reference ladder **ships** (`examples/encounters/reference_ladder.json` — D-86's promised file, authored as calibration data: enemy groups per level band built from the same laws as the party — D-33 scale arrays, FB-CBT-21-mirrored VP, natural-weapon items); §11's "missing input" framing retired. |
| 4 | 2026-11-24 | **r22 (D-151/D-149 — F-08/F-09/F-12/F-13):** §3 navigation & LOS **Godot-native** — `AreaNavMesh` (baked NavigationRegion3D), `NavigationServer3D.map_get_path` on static maps with the iteration-id assert, physics-raycast LOS on a walls mask, authored room graph for perception/fog, NavigationLink3D, avoidance disabled (declared deviation); §4 the **zone-transition combat break** (party-gathered gate, `combat_ended{AREA_TRANSITION}`, enemies reset to original state on re-entry — living only, the diff's kills persist); §5 ambush interrupts documented as authored (queue-until-unfreeze, F-13); §7 perception promotion from the per-step sweep; §9 **idle leashes only** — in-combat pursuit unbounded (D-149); §10 kill credit follows Ch2 §5's rule (F-32); §12 the shopkeeper example replaced by a license-revoking quartermaster (F-50); AC-8.2/8.3/8.7/8.9 updated. |
