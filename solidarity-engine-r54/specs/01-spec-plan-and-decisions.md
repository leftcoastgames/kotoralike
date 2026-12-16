# 01 — Spec Plan: System Inventory, Decisions, Roadmap

Companion to `00-research-and-references.md`. This file is the plan of record for the engine spec we're building across this conversation: the full system inventory, the key decisions (with my recommendations), and the turn-by-turn roadmap. Your gameplay/setting notes are already folded in.

---

> **SUPERSEDED (R21, 2026-11-23):** this document is read-only history. Decisions live inline in the spec chapters (D-01…D-146); the Solidarity Engine phased plan (`download/solidarity-engine-plan.md`) owns build order. Its four open questions, answered: **(1) KotOR ownership** — assumed *not owned*; the M-protocol's inputs are named in Phase 6 with the research doc's documented figures as the fallback input, deviation noted in the tuning log. **(2) Godot version** — 4.7.2 stable (2026-08-18), pinned. **(3) VO commissioning** — not commissioned; zero-VO launch posture stands (D-130 rev 2). **(4) Minigames** — out of scope v1 (D-10); chapter 06 reserved.

## 1. What the research changes about our design (read this first)

### The round-length correction
Our notes say "six-second combat rounds." KotOR's actual model, verified across three reimplementations: **3-second combat rounds, 6-second full round** — each combatant resolves attacks twice per 6 s, and movement is continuous real-time *during* rounds (rounds gate attack resolution, not locomotion). 

This matters directly for the **bioelectric battery** ("every ~20 seconds, or maybe every three combat rounds"): with true KotOR rounds, 3 rounds = 9 s; with 6 s rounds, 3 rounds = 18 s ≈ your 20 s intuition. **Recommendation:** define OUR round as 6 s (your stated feel) with a 3 s half-round attack tick (KotOR's rhythm) — then battery = 3 rounds = 18 s, or a decoupled flat 20 s timer if you prefer. This is Decision #3 below.

### The arming system slots perfectly into the round scheduler
KotOR's "always pick your best attack" problem is a symptom of its action queue being *stateless* — the queue never changes based on what just happened. Your arming system makes combat stateful: arming events (miss, crit, MOS threshold) fire off the resolution step of each round, which is exactly where the engine already emits events. The spec's combat director will treat "arming triggers" as first-class data on every ability, evaluated by the rules engine at resolution time.

### 3d6 + MOS replaces the d20 layer cleanly
KotOR's math (verified): `d20 + AB vs Defense(10+)`, nat 20/1 auto-hit/miss, crit = threat range + confirmation roll. Our replacement maps 1:1 onto the same resolution pipeline: `3d6 + bonuses vs DC`, MOS 0 = hit, MOS ≥3 = success+1 (1.5× damage), MOS ≥6 = crit (2× damage). KotOR's crit-confirmation subsystem gets deleted outright — MOS thresholds replace it. Stacked +MOS bonuses become the push-your-luck layer on top.

### Your 8 intelligences ↔ KotOR's 8 skills
Uncanny symmetry: KotOR has exactly 8 skills (Computer Use, Demolitions, Stealth, Awareness, Persuade, Repair, Security, Treat Injury); we have 8 intelligences (Physical, Interpersonal, Intrapersonal, Natural, Logical, Musical, Spatial, Linguistic). The engine shape carries over: stat-gated dialogue options and environment checks against the same check pipeline — just `stat + 3d6 vs DC` instead of skills, and no skill-point allocation sub-game unless you want one.

### No-morality → ChoiceMemory system
"No meter, only consequences" still needs an engine representation. Spec: a **choice-flag database** (global + per-NPC booleans/counters, persisted in saves) with a query API for dialogue conditions and NPC reaction scripts. The mutiny cold open is the canonical test: three branches → flags → the Commissar (apologist mode) or the Doctor ("that's bullshit" mode) callback scenes read the flags later. This is KotOR's global-boolean + journal system minus the light/dark meter.

### The MAX scene is a standard dialogue hub pattern
Anya-order question list → "Breaking down?" collapses group 1 and unlocks group 2 → mutually-exclusive closers with three different reactions. This is exactly KotOR's DLG conditional-link pattern, and Dialogue Manager does it natively (conditions on links, mutations on nodes). No custom dialogue machinery needed for the *logic* — only for the *presentation* (numbered full-sentence options, subtitle bar, shot cycling).

### Chapter-per-planet = module architecture
KotOR's module system (self-contained area packs, layered resource overrides, explicit entry points) maps to your release model: each planet = a chapter = a content pack loaded by the same engine core. The tutorial planet (mutiny cold open → bathroom-mirror character creator) is the vertical slice AND the demo. The player's ship is the Ebon Hawk analog: hub for between-planet crew conversations (the MAX scene lives there).

---

## 2. System inventory (the spec skeleton — each numbered item becomes a spec chapter)

### Group A — Core
1. **Game state machine & scene flow** — Frontend → Character Creator (bathroom mirror) → Planet/Module → Dialog/Cutscene overlay; loading screen flow; pause tree (menu pause vs combat pause vs dialog lock); LimboHSM as the state machine backbone.
2. **Input & controls** — KotOR default map (WASD + Z/C strafe, Space pause, Tab leader switch, 1–7 action bar, G stealth toggle analog); full remapping via InputMap; gamepad from day one (the original PC build lacked it — we fix that); input routing by game state (who receives clicks: HUD, world targeting, dialog).
3. **Rules engine** — 3d6+MOS roller; the 8 intelligences; arming system (arming-trigger types: on-miss, on-crit, on-MOS≥N, on-kill, on-ally-event...); battery resource (timer, round-coupled variant); derived stats; effects/buffs (stacking rules for +MOS bonuses); damage ladder (1×/1.5×/2×).
4. **Data layer** — typed Godot Resources as our "GFF"; 2DA-style tables (classes/abilities/items/enemies) as Resources with row/label lookup; text lives in translation keys (TLK discipline); IDs and cross-references.
5. **Save/load & persistence** — JSON-based saves; module state snapshot; choice flags; "fresh spawn vs restore" discipline (KotOR skips enter-scripts on restore — we replicate that explicitly); chapter-release save compatibility.

### Group B — Simulation
6. **Combat director** — 6 s round scheduler with 3 s half-round ticks (Decision #3); 4-slot action queue UI semantics; click-to-target with ability icons above the target (our signature KotOR UI); MOS resolution pipeline with arming-event emission; grenades/AoE; difficulty scaling (damage % model); combat log.
7. **Party & companions** — 3 active + roster; leader switching (Tab); companion combat AI on LimboAI behavior trees (KotOR had scripted AI, no gambits — we can do better with BTs); solo-mode analog; party follow steering (NavigationAgent avoidance).
8. **Progression** — XP curve (KotOR's L×1000 threshold as the starting point); levels; ability acquisition & prerequisites; the build-combo ("state machine on your character") support: the spec must make inter-ability arming chains queryable/inspectable for players; equipment (9-slot baseline: head, body, hands, weapon L/R, arms L/R, implant-analog, belt-analog — rename to fit setting).
9. **World & area system** — planet/chapter packs; area composition (rooms, visibility, navmesh-as-walkmesh); transitions (doors with `LinkedTo`-style links, loading screens); triggers; containers; spawn/encounter management; ghost-machine trash-mob spawning as the encounter template.
10. **Interaction & checks** — interaction prompts; environment stat checks (3d6+MOS vs DC, gated like `(logic)` dialogue options); gated doors/containers analog to Security; the setting's moneyless printer-economy interactions (license-gated printing = a check-gated reward system).

### Group C — Presentation
11. **Camera system** — shoulder follow (Phantom Camera Third Person) with collision pull-in; dialog shot system (three KotOR families: over-shoulder close, far wide, side two-shot; snap cuts on speaker change); cutscene camera control; per-area style data (the `camerastyle.2da` analog as a Resource).
12. **Dialogue & cinematics** — Dialogue Manager integration + custom KotOR-aesthetic UI (numbered full-sentence replies, subtitle + speaker, VO timing driving node duration, bark bubbles for one-liners); hub mechanics; stat-gates; choice-flag mutations; stunt-animation choreography hooks; the cutscene sequencer we build ourselves (AnimationPlayer + Phantom Camera + dialogue events) — an acknowledged ecosystem gap we fill.
13. **HUD & menus** — three party bars with portraits; 4-slot action queue; target icons above enemies; quickbar (1–7); minimap + full map; Esc menu tabs (Equip / Inventory / Journal / Map / Characters / Abilities / Messages / Options — our Information-analog replaces Messages?); frontend menus; the bathroom-mirror character creator as a spec'd scene.
14. **Animation** — locomotion (walk/run crossover like KotOR's animSpeed > 0.75 rule); combat animations on the round scheduler; the signature plasma-torch draw/reignition animations as data-driven ability sequences; lipsync.
15. **Audio** — AudioStreamInteractive music states (explore ↔ combat transitions); VO pipeline; ambience per area; the reignition sparker SFX design slot.

### Group D — Content & pipeline
16. **Content authoring** — dialogue authoring workflow (Dialogue Manager syntax in-editor); area building; creature/item/ability DBs; a "feel-values" tuning panel; purchased-asset import pipeline (FBX/GLTF, materials, naming conventions, cohesion QA rules — per the notes, lots of purchased assets, zero AI-generated player-facing content).
17. **Testing & CI** — gdUnit4 suites; rules-engine unit tests (dice distributions, MOS thresholds, arming chains); input-simulation tests; golden save-file tests.
18. **Feel-values table** — every tunable constant from `00-research-and-references.md` §2 as a single data Resource (round length, battery timing, camera params, strafe/turn rates, queue capacity...) so "make it feel like KotOR" is a data file, not scattered magic numbers.

---

## 3. Key decisions (my recommendations — confirm or override next turn)

| # | Decision | Recommendation | Rationale |
|---|---|---|---|
| 1 | Language | **GDScript-first** | AI-driven development workflow (your stated model): GDScript has the tightest engine integration, no build step, all shortlisted addons are GDScript-compatible. C# door stays open — Phantom Camera / Dialogue Manager / LimboAI / gdUnit4Net all support it if we ever switch. |
| 2 | Godot version | **4.4.x stable floor, latest stable at kickoff** | Phantom Camera v0.12 and gloot need 4.4+; Dialogue Manager's current line tracks 4.6/4.7. Pin the exact version in turn 2. |
| 3 | Round length | **6 s round, 3 s half-round attack tick; battery = 3 rounds (18 s)** | Matches your "six-second" intuition AND KotOR's real 3 s-tick rhythm. Battery as flat 20 s timer is the alternative if you want it decoupled from rounds. |
| 4 | Active party size | **3 (KotOR standard)**; crew roster of 5 from the notes | The HUD, action queue, and party-AI systems are all designed around 3 in the reference material. |
| 5 | Minigames | **Defer all three** (cards/swoop/turret analogs); spec a generic "standalone minigame scene" interface only | Chapter-release model lets us add one later; none are required by the cold-open vertical slice. |
| 6 | Dialogue authoring | **Dialogue Manager `.dialogue` files** (its own syntax + conditions/mutations), NOT KotOR DLG format | Solo dev + AI-driven dev; DLG compatibility buys nothing for original content and costs a format toolchain. |
| 7 | Scripting model | **No script VM** — GDScript event bus on game objects, keeping KotOr's event *taxonomy* (heartbeat, perception, attacked, damaged, disturbed, end-round, death, dialogue, blocked, area enter/exit, spawn) | NWScript compatibility only matters for running BioWare content, which we're not doing. The event taxonomy is the valuable part and it's free. |
| 8 | Save format | **JSON via FileAccess (possibly encrypted)** | Loading untrusted `.tres` can execute embedded scripts — a real security footgun for a commercial game. |
| 9 | KOTOR formats in the pipeline | **Offline reference only** — PyKotor (LGPL) as a dev machine tool to dump 2DA/TLK values from your own install into our feel-values table | Never shipped; never vendored; GPL engines read for behavior only, per the legal framework in doc 00. |
| 10 | Content pack format | **Godot PCK packs per planet/chapter**, layered loading (core → chapter → patch), KotOR's override-priority philosophy | Matches chapter-by-chapter release; enables patches without full reinstall. |

---

## 4. Roadmap for the rest of this conversation

Each turn produces spec chapter(s) in this folder — pseudocode, example `.tres`/`.tscn`/`.dialogue` resources, and acceptance criteria per system (so an AI coding agent can implement and self-verify against the spec).

- **Turn 2 — Architecture & Core (Group A):** project layout, autoloads, game state machine, input map, the rules engine (dice/MOS/arming/battery) with pseudocode + example resources; decisions 1–3 locked.
- **Turn 3 — Combat & Party (Group B.1):** combat director, action queue, targeting, companion AI BTs, party management.
- **Turn 4 — Presentation (Group C):** dialogue integration + KotOR balloon UI, camera system, HUD & menus, cutscene sequencer.
- **Turn 5 — World & Progression (Group B.2):** areas/packs, transitions, triggers, persistence, XP/leveling, equipment.
- **Turn 6 — Pipeline & Plan (Group D):** content authoring workflows, testing, feel-values table, then the master implementation plan (milestones, vertical-slice scope = mutiny cold open → chargen → first planet beat, risk register).

## 5. Open questions (I'll take silence as "go with the recommendations")

1. Round length & battery coupling (Decision #3) — 3 rounds or flat 20 s?
2. Any appetite for a card-game analog in v1, or fully deferred (Decision #5)?
3. Target platforms — PC only, or Steam Deck/controller parity from day one (affects input spec)?
4. Do you already own KotOR on Steam/GOG (so I can spec the PyKotor reference-dump pipeline concretely)?
5. Any addon or toolchain you're already attached to that the shortlist should accommodate?
