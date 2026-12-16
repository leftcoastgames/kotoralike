# Spec Chapter 3 — Progression & Ability Trees

**Status:** authoritative · **Depends on:** `DECISIONS.md` (D-24…D-27, D-33 rev 2, D-34 rev 2, D-46…D-52, D-49 rev 2, D-53…D-55), `00-feel-bible.md` (FB-PROG-*, FB-CBT-21/26/29), Chapter 1 (§5 ability model, §6 determinism, §9 layout), Chapter 2 (§4 rules math, §7 action economy, §12 harness) · **Consumers:** Chapters 4, 5, 7, 8, 9, 16

## 1. Scope

Chapter 2 delivered the rules math and handed this chapter: the d20-like stat scale (bonus = stat − 10, stat-as-DC), choose-best stat pairs on data, the `grant_action` effect, arming-chain queryability, and the balance harness. This chapter specifies what grows and how the player shapes it: XP and the level-up flow, stat point-buy and growth, the classless ability-tree model (tiers, row-gate prerequisites, crossovers), the ability and tree data schemas, `grant_action` semantics, the chain inspector, and the progression harness cells.

Design intent: **the tree is the class** (D-26). KotOR gated progression choices by class and level — the *player* spent the skill points at every level-up, raised attributes and chose feats and powers at set levels, with Auto Level Up as an optional shortcut; the class tables decided when a slot opened, never what filled it (r22, F-04 — manual, Leveling Up). Ours removes the class gate: player-directed point spend at every level, and in a classless system the tree carries all the progression weight (D-38: nothing accrues automatically). The tables-versus-trees contrast survives for *skill ranks* only. The second intent is **legibility**: a character's build is "a state machine on your character" (D-25) only if the machine can be *seen* — hence the chain inspector is a v1 feature (D-51), not a debug tool, and every schema in this chapter exists to make builds inspectable, queryable, and testable headlessly.

## 2. XP, levels, and the level-up flow

**Curve** (D-27 defaults, FB-PROG-01…03): threshold to next level = `level × 1000` XP (cumulative `L×(L−1)×500`; 190,000 XP reaches level 20 — same formula KotOR used, carried as tunable). Level cap 20 (FB-PROG-02). Every companion — active or benched — earns `floor(0.8 × amount)` of each XP award the Captain receives (FB-PROG-03); the Captain always earns full. XP sources are all data: kill XP per creature (Chapter 8), quest/flag awards from ChoiceMemory watches (Chapter 5), discovery awards from area data. Every award emits `xp_gained{actor, amount, source}`.

**Level-up is pending state, not instant mutation.** When a threshold crosses, journal sync (Chapter 1 phase 9) emits `level_up{actor, level, picks_pending}`; derived numbers that scale with level — VP via FB-CBT-21 — recompute immediately (no free heal: max VP grows, current VP is unchanged). The *picks* — one ability choice every level, one stat point at levels 4/8/12/16/20 — wait as pending state until the player emits `spend_pick` intents from the level-up UI (Chapter 9). Multiple thresholds crossed by one award queue multiple pending picks, spent in any order. Pending picks, learned abilities, and spent stat points persist in saves (Chapter 13); the API has no unlearn path (D-52: no respec in v1 — builds are the content).

## 3. Stats: point-buy and growth (D-46, D-47)

**Creation** (FB-PROG-06): the 8 intelligences each start at base 8; the player spends **30 points**; per-stat cap 18; escalating cost — 1/point up to 14, 2/point at 15–16, 3/point at 17–18. Engine validation is exact and headless: confirm requires spent == 30, every stat in [8, 18]; cost from base 8 to 14 is 6, to 16 is 10, to 18 is 16. KotOR's own chargen discipline, carried to eight stats. **Buy points are not stat points once the ladder bites**: the base array totals 64, and the same 30-point budget yields **88 / 90 / 94 total stat points** (averages 11.0 / 11.25 / 11.75) for the Spike / Pair / Generalist exemplars below — escalation spends budget faster than it raises stats (verified in `scripts/mos_table.py` §5).

What the 30 points buy depends on Chapter 2's choose-best pairs, and the exemplar arrays (verified in `scripts/mos_table.py` §5) show the three postures:

| Exemplar | Array (Physical, Interpersonal, Intrapersonal, Natural, Logical, Musical, Spatial, Linguistic) | What it exploits |
|---|---|---|
| **The Spike** | 18, 14, 12, 10, 10, 8, 8, 8 | one +8 identity; every weapon that speaks it |
| **The Pair** | 16, 16, 14, 12, 8, 8, 8, 8 | two +6s — a weapon pair like the Torchsword's [Physical, Natural] always finds a best side |
| **The Generalist** | 14, 14, 14, 14, 14, 8, 8, 8 | five +4s; widest crossover access; nothing below average |

The Pair build is the model's signature: because both sides of every contest are choose-best (D-34 rev 2), two strong stats in a weapon's attack pair keep working when content targets either one — and the same array defends at DC 16 on two fronts. The Generalist's five 14s feed the crossover gates (§4) earliest.

**Growth** (FB-PROG-07): **+1 to one chosen intelligence at levels 4, 8, 12, 16, 20** — five points by cap; a creation-18 stat can reach 23, which is the system's ceiling by construction (the schedule is the cap; no separate engine limit). Growth never shifts the even-matchup baseline (Chapter 2 §4.1: equal-stat contests resolve identically at any tier) — a raised stat only matters against enemies that didn't raise theirs, which is what enemy data is for (Chapter 8). VP recomputes on `stat_raised` and `level_up` per FB-CBT-21: a level-1 actor runs 40 VP (Physical 10) to 48 (Physical 14); a level-20 actor runs 151 (Physical 18) to 161 (Physical 23) — computed, `scripts/mos_table.py` §6.

**Companions** skip point-buy: each arrives with a fixed stat array **and a fixed set of starting abilities** from creature data (Chapter 8, D-54) and grows on the same schedule via the same pick UI. Every tree node may carry `recommended_for: [companion_ids]` — the companion's signature path, marked (not enforced) in the UI; the default selection follows recommendations, the player can override. The Captain builds free of recommendations.

## 4. The tree model (D-48, D-49)

Trees are pure data — any number of them; the v1 tree count and themes are content design (O-07), not engine. A tree is a labeled collection of **nodes** arranged in **tiers 0–N**:

- **Row-gate prerequisites, not parent chains.** A node's gate reads `{in_tree_tier_ge: T, count: M}` — "you hold M abilities from *this* tree at tier ≥ T". Any M qualifying nodes count. This is the job-tree shape: depth is what costs, not graph position, so no node is ever stranded behind one specific pick.
- **Tier 0 is open — to every ability type.** No gates; a level-1 character can enter any tree, and a tier-0 node may be a weaponskill, a battery ability, or anything else (D-49 rev 2). Tier 0 need not carry weaponskills because the attack floor is not on any tree at all: every character always has the **universal basic attack** (D-53) — a synthetic attack built from the currently equipped weapon, no bonuses (§5) — and characters additionally arrive with **starting abilities granted by data** (D-54) at character creation or companion-join, outside the pick economy. A concept that wants a chain from fight one puts its seed (`starts_armed` or otherwise) in those starting grants; no tree-shape rule forces it.
- **Crossover nodes** (D-26, FB-PROG-05 operationalized): a node flagged `crossover: true` sits at tier ≥ 2 and its gate is expressed *only* in the taker's own progression — `{any_tree_tier_ge: T, count: M}` or `{level: L}` — **never** a reference to the donor tree. A mid/high-level character cherry-picks a foreign tree's mid-tier tech without ever buying its basics. Crossovers are lateral by design; the harness asserts it (§10).

**v1 topology target (D-55; the engine schema above stays tree-count-agnostic).** v1 ships **three trees** — working placeholders **Soldier / Scientist / Engineer**, roughly *direct combat / support abilities / combat powers* (the soldier–scout–rogue correspondence and the commissar–witch–doctor flavor are content, still open). Each tree targets **~20 nodes across tiers 0–5** with **crossover bands at tiers 2 and 3** — round(H/3) and round(2H/3) of height H = 5, the "about 1/3 and 2/3 of the tree's height" placement — and hosts **at least one crossover node in each band**. Because crossover gates are tree-agnostic by construction (`any_tree_tier_ge` / `level`, never donor references), every tree is reachable from both other trees automatically: all three pairwise bridges exist the moment each tree hosts its per-band crossovers. The machine-checked topology contract is `examples/trees/v1_tree_wireframe.json` (topology only — placeholder node ids; the 60 real abilities are authored in the content pass, Chapter 16).

**Acquisition** (D-49, FB-PROG-04): exactly **1 pick per level**, 20 picks at cap, 1 pick = 1 node always (no multi-cost nodes), any tree whose gates pass, crossovers included. Picks are permanent (§2). The learned set is an ordered list (pick order) — the chain inspector and saves consume the same ordering.

## 5. Ability data schema (extends Chapter 1 §5)

`AbilityData` (class seed `examples/abilities/ability.gd`; the example `.tres` files in the same folder demonstrate every field):

| Field | Type | Notes |
|---|---|---|
| `id` / `name_key` | StringName | TLK discipline — text lives outside data |
| `type` | enum | `BASIC` / `BATTERY` / `WEAPONSKILL` (D-24) |
| `tags` | Array[StringName] | `melee`, `ranged`, `tech`, `mental`, … — drive pair defaults (Ch. 2 §4.3) |
| `is_weapon_attack` | bool | if true and no explicit pairs, inherit the equipped weapon's |
| `attack_stats` / `defense_stats` | Array[StringName] | choose-best pairs (D-34 rev 2); omitted attack side fills from tags; omitted defense defaults `[Physical, Spatial]` |
| `mods` | int | +MOS on this ability's own rolls; stacks uncapped with all other sources (D-36 rev 2) |
| `damage` | Resource ref | DamageProfile (base, type — Chapter 7 owns the schema) |
| `effects` | Array[EffectData] | typed: `grant_action`, `mod_threat`/`set_threat`, `apply_status`, `heal`, `revive` — §7 |
| `arming_triggers` | Array[ArmingTrigger] | weaponskills only (D-25): event + predicate, OR-combined |
| `starts_armed` | bool | one-free-use designs; granted via starting abilities (D-54), never required by tree shape (D-49 rev 2) |
| `telegraphed` | bool | forces `telegraph_started` (Ch. 2 §9) |
| `recommended_for` | Array[StringName] | companion signature marking (§3) |

Weapons carry the pairs for weapon attacks (`WeaponData` preview in `examples/items/torchsword.tres`; full item schema is Chapter 7): `attack_stats`, `defense_stats`, and for thrown items `accuracy`. The canon example, authored from the design notes verbatim:

> **Torchsword** — *An old Family-issued torchsword, useful for cutting into bulkheads. And fascists.* — Attacks with **Physical or Natural** against an enemy's **Physical or Spatial**.

**The universal basic attack is synthetic, not data** (D-53). Every actor always has a basic attack with their currently equipped weapon: the engine builds it from the equipped `WeaponData` — the weapon's stat pairs, the weapon's damage base, `mods: 0`, no effects, no arming, no cost. It can never be learned, unlearned, or modified by content (content modifies the *weapon*); it sits on no tree, because trees add breadth and never gate the floor. `grant_action`'s `"BASIC"` keyword (§7) resolves to it. `examples/abilities/basic_strike.tres` is its serialized illustration — what the synthesizer emits for a generic melee weapon — not an authored content ability; authored `BASIC`-type abilities remain legal data for special cases, and unarmed creatures carry a natural-weapon item so the same synthesis rule serves everyone (Chapter 8).

**Starting abilities** (D-54): character-creation and companion-join data each carry a `starting_abilities: [ability_ids]` list, granted wholesale outside the pick economy — no `pick_spent` events, no queue slots, no cost. These grants are where concepts get their identity kit (and their chain seeds: `starts_armed` weaponskills ride here, per §4). Content lint: every id resolves in DataDB; grants are one-time and idempotent on save/load.

`examples/abilities/bulkhead_cut.tres` shows a complete weaponskill riding the Torchsword: melee-tagged, inherits the weapon's pairs, arms on `SELF_MOS_GE 4` **or** `ALLY_DOWNED` (the two-trigger OR of D-25), +0 mods, `grant_action` on-kill rider (§7). `sparking_iron.tres` in the same folder demonstrates `starts_armed` — armed from combat start and **re-armed on every ROUND_START** (R21 resolution: the `.tres`'s trigger pair is the data and wins; the historical "one-free-use" description was stale prose). It is a roundly-recharging free weaponskill outside the battery economy, granted via D-54 starting abilities; use it in round 1 and it re-arms each round boundary.

## 6. Tree data schema

`TreeData` (`examples/trees/torches_and_thorns.tres` — an illustrative schema demo themed on the Torchsword; **not** canon content — the v1 taxonomy is D-55's three placeholder trees, whose 60 real abilities are content-pass work):

```gdscript
# TreeData resource (examples/trees/torches_and_thorns.tres, abridged)
id: "tree.torches_and_thorns"
name_key: "tree.torches_and_thorns"
theme_stats: [PHYSICAL, NATURAL]          # informational only
nodes: [
    { id: "t0_sparking_iron", ability: "ability.sparking_iron",   tier: 0 },   # starts_armed — a D-54 starting-grant seed design (D-25)
    { id: "t0_reignition",    ability: "ability.reignition",      tier: 0 },   # arms on SELF_MISS
    { id: "t0_bulkhead_cut",  ability: "ability.bulkhead_cut",    tier: 0 },
    { id: "t1_white_heat",    ability: "ability.white_heat",      tier: 1, gates: { in_tree_tier_ge: 0, count: 1 } },
    { id: "t2_second_wind",   ability: "ability.second_wind",     tier: 2, gates: { in_tree_tier_ge: 1, count: 2 } },
    { id: "t2_line_breaker",  ability: "ability.line_breaker",    tier: 2, gates: { level: 6 }, crossover: true },
    # ... tiers 3–4 elided in the demo file
]
```

Validation (content CI, headless): unique node ids; every `ability` resolves in DataDB; gates reference only `{in_tree_tier_ge, any_tree_tier_ge, count, level}`; `crossover` nodes are tier ≥ 2 with no donor-tree references; v1 trees additionally match the D-55 wireframe (three trees, ~20 nodes over tiers 0–5, crossover nodes only at tiers 2–3, ≥ 1 per band per tree — `examples/trees/v1_tree_wireframe.json`); starting-ability lists (§5, D-54) resolve in DataDB.

## 7. grant_action semantics (D-50)

`grant_action` is the **only** extra-action source in the game (D-38 rev 2 — the engine itself never grants actions, not even on kills). Effect shape:

```gdscript
{ effect: "grant_action", count: 1,
  action: "BASIC" | "<ability_id>",       # what is granted
  window: "THIS_ROUND" | "NEXT_ARBITRATION",
  trigger: "IMMEDIATE" | <arming-trigger predicate, D-25 vocabulary> }
```

Semantics: a granted action enters at the **head** of the actor's queue, marked `granted_by`, visible in the HUD queue and the above-target icons (Chapter 2 §9); it resolves at the actor's next arbitration opportunity and does **not** consume the actor's baseline action (FB-CBT-11) — it is extra by definition. **THIS_ROUND expiry (R21):** a THIS_ROUND-window grant that cannot resolve before the round boundary **expires at that boundary** (emitting `action_granted{…, expired: true}`); it never carries into the next round — NEXT_ARBITRATION is the carry-safe window. The two windows differ exactly when the grant fires in a round's first tick; `bulkhead_cut`'s on-kill rider killing on a second tick therefore resolves *next round* under THIS_ROUND-but-unresolvable → expiry, which is the rule, not a bug. Rate limit: **at most once per source ability per round** (FB-CBT-29) — and loop-proof by construction: a granted action's resolution can never re-trigger its own source in the same round, so grant chains cannot loop regardless of content. The on-kill cleave is now *built*, not assumed: `bulkhead_cut`'s rider (`trigger: SELF_KILL, action: "BASIC", window: THIS_ROUND`) is an authored analogue of the extra action KotOR grants after a kill (StrategyWiki, Combat: one extra action per kill, at most two kills per character per round — r22, F-57), except authored, costed, and inspectable (D-38 rev 2: the *engine* grants nothing automatically). Emits `action_granted{actor, source_ability, count}` (Chapter 2 §10).

## 8. The chain inspector (D-51)

Build-craft is arming chains, and chains must be visible (Chapter 1 §5.2's commitment, now spec'd). The sim exposes a **static-analysis API** — presentation renders it; nothing here mutates sim state (INV-01):

```gdscript
# ChainGraph.build(actor) — deterministic from the actor's learned set
# nodes: [{ability_id, type, armed_state}]
# edges: [{from, to, trigger, label_key}]  — X→Y iff Y has an arming trigger
#         whose event+predicate can be produced by X's resolution
```

Edge labels are translation keys in plain language: "arms when you miss", "arms on a kill", "arms on margin 4+". The player-facing view (Chapter 9 renders; contract here): nodes as ability icons with armed-state pips (live, fed by `arming_changed`), edges as labeled arrows, one TTS-narratable line per node ("Reignition: armed. Readies on your next miss." — D-21/D-29). The **dev/balance view** is the same graph plus per-edge fire-rates from replay logs — this is the same data the harness's chain-coverage cell consumes (§10), so what the player sees and what CI measures are one artifact.

## 9. Event catalog additions (extends Chapters 1–2)

`xp_gained{actor, amount, source: KILL | QUEST | DISCOVERY}` · `level_up{actor, level, picks_pending}` · `pick_spent{actor, tree, node}` · `ability_learned{actor, ability}` · `stat_raised{actor, stat, from, to}`. (`action_granted` is already in Chapter 2 §10.) Every payload is narratable (D-21/D-29).

## 10. Balance harness cells for progression (extends Chapter 2 §12)

All cells ride the same 10k-fight machinery and summary-JSON schema; bands are data, initial values here:

- **Build ladder:** reference builds at L1 / L5 / L10 / L20 vs the reference encounter ladder — win-rate bands, TTK, `actions/tick` p95 ≤ 1.25 (the grant_action economy watch over the 1/tick baseline; the R19-era per-round band, re-denominated 2-ticks-per-round under D-142), chain coverage ≥ 90% (a chain build's weaponskills arm at least once per 3 fights), stacked-MOS distribution (D-36 rev 2's watch cell).
- **Point-buy sweep:** the three §3 exemplars fight identical content; win rates within ±10 pp of each other — no dominant creation array. If violated, the budget (FB-PROG-06) is the tuning knob, not the arrays.
- **Crossover parity:** a crossover-taking build vs an in-tree build with equal picks at the crossover-eligible level — within ±5 pp: crossovers are lateral options, never strict upgrades (FB-PROG-05's intent, made testable).
- **Pacing anchors:** L1 reference fight lasts 2–4 rounds; L20 elite fights 4–8 (deliberate-combat pacing, tunable).

## 11. Acceptance criteria (headless, gdUnit4 — the chapter's definition of done)

- **AC-3.1** Point-buy: confirm rejects spent ≠ 30, any stat < 8 or > 18; cost ladder exact (14 → 6, 15 → 8, 16 → 10, 17 → 13, 18 → 16 points from base 8); the three exemplar arrays validate.
- **AC-3.2** XP: threshold `level × 1000` (cumulative `L×(L−1)×500`; 190,000 at 20); `level_up` carries correct `picks_pending`; one award crossing two thresholds queues two picks.
- **AC-3.3** Companion share: every companion, benched included, earns `floor(0.8 × award)`; Captain earns full; integer XP everywhere.
- **AC-3.4** Growth: stat picks available exactly at levels 4/8/12/16/20 and no others; `stat_raised{from,to}` emitted; VP recomputes per FB-CBT-21 (L1 Physical 10 → 40; L20 Physical 18 → 151).
- **AC-3.5** Tree gates: row gates evaluate as specified (M in-tree nodes at tier ≥ T); crossover gates never reference the donor tree; content lint fails a crossover node at tier < 2.
- **AC-3.6** One pick per level, 1 pick = 1 node; no unlearn/respec API path exists (compile-level absence asserted by the arch test).
- **AC-3.7** Attack floor and grants: the basic attack is synthesized from the equipped weapon for every actor (weapon pairs inherited, `mods: 0`, no effects, no arming) and exists off-tree; `grant_action: "BASIC"` resolves to it; starting-ability lists grant wholesale with no `pick_spent` events; no tree-shape rule couples tier 0 to weaponskills (D-49 rev 2, D-53, D-54). Wireframe lint: v1 trees match D-55 (three trees, ~20 nodes each, tiers 0–5, crossovers only at tiers 2–3, ≥ 1 per band per tree).
- **AC-3.8** grant_action: grants at most once per source ability per round (property test including on-kill self-retrigger loops); granted action resolves at the next arbitration, enters at queue head, does not consume the baseline action; `action_granted` emitted.
- **AC-3.9** Chain graph: for the scripted three-ability chain (miss → `reignition` → use → `SELF_MOS_GE 1` skill), `ChainGraph.build` returns exactly the expected nodes and edges; armed pips track `arming_changed` in order.
- **AC-3.10** Save/restore: learned set (ordered), pending picks, spent stat points, and armed states round-trip identically (golden save test, Chapter 1 §6).
- **AC-3.11** Stat-mod property: for stat 8…23, roll bonus = stat − 10 and defense DC = raw stat; equal-stat invariance (AC-2.16) holds after growth picks.
- **AC-3.12** Harness: build-ladder, point-buy sweep, and crossover cells run headless within the Chapter 2 §12 budget; summary JSON schema-stable; §10 bands asserted.
- **AC-3.13** Valve: all progression mutations flow through `spend_pick` intents; no presentation → sim writes (INV-01 arch test extended to the level-up path).

## 12. Handoff to Chapter 4 (party & companion AI)

Chapter 4 receives: companion stat arrays, starting abilities (D-54), and the `recommended_for` convention (§3), stances and their auto-use exclusions (Chapter 2 §7), the `grant_action`/threat/`kill_credit` events companions' BTs consume, and the 80% XP share. It specifies: companion behavior trees (LimboAI), party management and leader switching, solo mode, follow steering, and the bench/swap flow.

## 13. Revision history

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-11-22 | Initial chapter. XP/level-up flow, 30-point buy + growth schedule, tree model with row gates and crossovers, ability/tree schemas, grant_action semantics, chain inspector, progression harness cells, 13 acceptance criteria. |
| 2 | 2026-11-22 | **User feedback round.** Tier-0 `starts_armed` weaponskill requirement removed (D-49 rev 2): the attack floor is the universal synthetic basic attack from the equipped weapon, no bonuses (D-53); chain-identity kits arrive as data-granted starting abilities outside the pick economy (D-54). v1 tree taxonomy set per D-55: three placeholder trees (Soldier/Scientist/Engineer), ~20 nodes over tiers 0–5, crossover bands at tiers 2–3, all-pairs reachability; topology wireframe `examples/trees/v1_tree_wireframe.json`. AC-3.7 rewritten; §5 gained the synthesis and starting-grant paragraphs. |
| 3 | 2026-11-22 | **R20 consistency pass:** §3's "total 94 stat points at creation" corrected — 94 is the **Generalist**'s total only (Spike 88, Pair 90; the budget is 30 *buy points*, and escalation buys stat points at 2–3× cost past 14); the harness metric re-denominated `actions/round ≤ 2.5` → `actions/tick ≤ 1.25` under D-142's cadence law. |
| 4 | 2026-11-23 | **Solidarity Engine Phase 0 (R21):** §7 THIS_ROUND expiry rule; §5 `sparking_iron` description corrected (data wins: ROUND_START re-arm). |
| 5 | 2026-11-24 | **r22:** §1's KotOR level-up paragraph corrected (F-04 — the player spends the points; Auto Level Up is the shortcut; tables gate *when*, not *what*); §7's on-kill rider reworded as an authored analogue of KotOR's extra-action-on-kill (F-57, D-38 rev 2). |
