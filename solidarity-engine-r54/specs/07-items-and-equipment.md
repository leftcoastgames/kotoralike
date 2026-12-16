# Spec Chapter 7 — Items & Equipment

**Status:** authoritative · **Depends on:** `DECISIONS.md` (D-04, D-06, D-24, D-25, D-33…D-36, D-40, D-46, D-47, D-53, D-54, D-59, D-63, D-73…D-78), `00-feel-bible.md` (FB-CBT-04, FB-CBT-13, FB-CBT-21, FB-INP-07), Chapter 1 (§2 valve, §4 phase machine, §6 determinism, §8 event catalog), Chapter 2 (§4 the check pipeline, §7 queue & action economy, §8 grenades/AoE), Chapter 3 (§5 ability & weapon schemas, §2 grants), Chapter 5 (§7 watch effects, §4 TLK discipline), Chapter 9 (§8 Equip/Inventory tabs, §9 loot & printer UI) · **Consumers:** Chapters 8, 9, 10, 13, 14, 15, 16

## 1. Scope

This chapter delivers the item layer: the `ItemData` schema family and instance model, the 9-slot equipment service with **choose-better two-weapon fighting**, the gear power vocabulary (**effective stats** — bonuses, flat overrides, granted abilities, reaction triggers; never margin bonuses), weapons as the rules engine already knows them, use-items and their queue behavior, the moneyless economy's item side (permanent licenses, unlimited printing, per-item carry caps), crafting and upgrade benches, containers and loot determinism, and the tooltip/text contract. What is not here: interaction prompts and the printer's license check (Chapter 10), widgets (Chapter 9 renders, this chapter owns the data), encounter drop content (Chapter 8), asset import and icon authoring (Chapter 16).

Design intent in three sentences: **items are data, not little programs** — no item carries a script, so every item is diffable, lintable, and safe to serialize (D-04's no-VM posture all the way down), and the only per-instance state in the whole layer is an affixed-upgrade list (D-78 rev 2). **Gear shifts odds through effective stats, never margin bonuses** — items add to effective attack/defense values, override a flat defensive score, grant abilities while equipped, or react automatically in combat; the bought sheet — what dialogue gates and world checks read — stays bought (D-75 rev 2). **The economy has no money to balance**: printing is unlimited once licensed and bounded only by per-item carry caps, crafting costs materials, and scarcity is authored, not priced.

## 2. Position in the machine: two services behind the valve

`InventoryService` and `EquipmentService` are sim-side (`src/sim/items/`), reached only through intents (INV-01) and publishing only events:

- **Intents in**: `equip{actor, item, slot}` · `unequip{actor, slot}` · `use_item{actor, item, target?}` · `transfer{from, to, item, count}` (party ↔ container) · `print{station, item, count?}` · `craft{station, recipe}` · `affix_upgrade{station, item, upgrade}` (Chapter 10's station checks, where any apply, have already passed when these arrive).
- **Events out**: `item_acquired{holder, item, count, source}` · `item_removed{holder, item, count}` · `item_equipped{actor, item, slot}` · `item_unequipped{actor, slot}` · `item_used{actor, item, target}` · `item_printed{station, item, count}` · `item_crafted{station, recipe, item}` · `upgrade_affixed{item, upgrade}`.

Validation is the Chapter 1 §4 valve's day job: slot legality (§4), the out-of-combat lock on equip/unequip/craft/affix/print (D-74/D-78 — in combat → `intent_rejected{IN_COMBAT}`), key-item protections (§10), carry caps (§9), and id resolution against DataDB. **In combat, `use_item` is not immediate**: it enqueues as an action (Chapter 2 §7) and resolves at arbitration under FB-CBT-04's item-use rescale (1500 ms); out of combat it resolves at the next phase 6. Equip changes re-run the weapon selector and item-granted ability lists (§5–§6, D-53/D-74 rev 2).

## 3. The data model (D-73)

Custom typed Resources — the GFF-analog discipline (plan #4: "typed Godot `Resource` classes" as our struct container); gloot was evaluated against this and declined (research shortlist's own note: "a custom system may be simpler for our needs") — inventory here is a deterministic list service with our serialization, not a library's scene graph.

| Schema | Fields beyond the base | Notes |
|---|---|---|
| `ItemData` (base) | `id`, `name_key`, `desc_key`, `flavor_key`, `tags`, `slot_family`, `stack_cap`, `upgradable`, `upgrade_slots`, `stat_bonuses`, `stat_overrides`, `granted_abilities`, `reaction_triggers` | TLK discipline (D-63): text lives in translation keys, never in data files; the §6 power vocabulary and §9–§10 economy fields live on the base — any family may carry them |
| `WeaponData` | `attack_stats`, `defense_stats`, `damage: DamageProfile`, `accuracy` | the Chapter 2/3 citizen verbatim (`examples/items/torchsword.tres`) |
| `ArmorData` | — (wears the base vocabulary) | slot-family armor; per-family conventions are §7 guidance, not engine law |
| `ConsumableData` | `class: MEDICAL \| FRIENDLY_POWER \| MINE \| OTHER`, `heal_profile`, `effect` | the FB-INP-07 use-item classes, §8 |
| `KeyItemData` | `license_prints: item_id?`, `droppable: false` | quest items and printer licenses — permanent, never consumed (D-76 rev 2) |
| `UpgradeData` | `applies: {stat_bonuses?, damage?, effects?}` | an upgradable — affixes into a host item's upgrade slot, stacks additively (D-78 rev 2) |

Materials are ordinary items tagged `material: parts \| chemicals` (placeholder names, O-08) — no separate family; recipes are `RecipeData {inputs: [{item, count}], output}`, data like everything else.

**Instances carry (almost) no state**: an inventory record is `{item_id, count, upgrades: [upgrade_id]}` — stackables stack by id; equipment is equipped by reference; the affixed-upgrade list (D-78 rev 2) is the layer's *only* per-instance state. Armed-ness lives on the actor's ability state (D-25), battery on the actor (D-17). This is what makes the whole layer trivially serializable (D-06 JSON) and replay-safe: an inventory is a list of triples, a save is that list, a diff is a diff. DataDB is the single source of truth; content lint fails on any id that does not resolve.

## 4. Equipment slots & the equip model (D-74)

Nine slots, structure-mirrored from the research baseline (mirror structure, author values — D-04's legal posture), renamed to fit the setting at content time:

| Slot | Legal families | Model hook (Chapter 14, D-123 rev 2) |
|---|---|---|
| RightWeapon / LeftWeapon | `WeaponData` — **both live; the choose-better pair** (D-74 rev 2) | `hook_right_weapon` / `hook_left_weapon` |
| Head / Body / Hands | `ArmorData` | `hook_head` / `hook_body` / `hook_hands` |
| LeftArm / RightArm | `ArmorData` (armband family) | `hook_left_arm` / `hook_right_arm` |
| Implant / Belt | `ArmorData` (effect-carrier families) | `hook_implant` / `hook_belt` |

Every slot has exactly one hook, named after the slot in the KotOR reference language — the vocabulary is closed and linted (D-123 rev 2), and no slot is hookless. **One canonical id per slot (r22, F-55):** the canonical id is the lowercased slot name (`right_weapon`, `left_weapon`, `head`, …); the model hook (`hook_<slot>`) and the item `slot_family` are *derived* from it by one rule each — three names, one source, and the lint enforces the mapping (nothing hand-declares two of the three).

**Two-weapon fighting is choose-better** (D-74 rev 2): both weapon slots are live — no active/stowed split, no swap intent. The attack selector (Chapter 2 §4.3's choose-best step) runs one extra step per attack: compute each equipped weapon's **expected damage per swing** — the exact contest odds (Chapter 2 §4.4/§4.5's math) weighted by the MOS-ladder multipliers (r22, F-53: the metric is named; odds alone can prefer a weapon that deals less) — and roll with the **better weapon** (tie → right slot; deterministic). No extra attacks, no off-hand penalty — two weapons are *coverage* (two sets of stat pairs against different targets), not a damage multiplier. **Defense**: weapons carrying defensive contributions (§6 vocabulary) never stack between the two — per defense stat, the better contribution wins. Unarmed actors carry a natural-weapon `WeaponData` so the D-53 synthesis rule serves everyone (Chapter 8's creatures ride this). Slot-family mismatches reject with `intent_rejected{BAD_SLOT}`; equipping is out-of-combat only.

## 5. Weapons — the rules engine's existing citizens

`WeaponData` is already specified where it is consumed: stat pairs and tag defaults (Chapter 2 §4.3), weapon-attack inheritance (`is_weapon_attack`, Chapter 3 §5), and the universal basic attack synthesized from the equipped weapon with `mods: 0` (D-53). This chapter adds the inventory-side rules: **weapon selection is per-attack choose-better** — the selector evaluates both equipped weapons' full contests (expected damage per swing, the Chapter 2 §4.4/§4.5 math — r22, F-53) and the attack rolls with the better weapon; weapon-attack abilities inherit the *selected* weapon's pairs and damage (AC-7.4); abilities may require weapon **tags** (Chapter 3's authoring lever — `bulkhead_cut` is melee-tagged and rides the Torchsword); and **thrown items are grenades** — `accuracy` feeds the Chapter 2 §8 contest (D-40), damage follows the item's profile, friendly fire on. Weapons may also carry the §6 vocabulary — defensive stat contributions (choose-better between the two, never summed, D-74 rev 2), granted abilities, reaction triggers. The Torchsword remains the canon example, flavor text verbatim in TLK, mechanical text in data: attacks **Physical or Natural** against **Physical or Spatial**.

## 6. Gear power vocabulary (D-75 rev 2)

Items add **no +MOS** — margin bonuses belong to abilities and statuses alone (D-36 rev 3). Gear shifts odds one level lower, on the stats themselves:

- **`stat_bonuses: [{stat, amount, scope: ATTACK | DEFENSE}]`** — adds to the character's **effective attack or defense value** for that intelligence. Bonuses from different items (and from upgradables affixed to them, D-78 rev 2) stack additively.
- **`stat_overrides: [{stat, value}]`** — a **flat defensive score** for that intelligence, used *instead of* adding a bonus: plating that defends at 16 no matter who wears it. Overrides never stack with anything — the defense value is the **best of** {base + bonuses, each override}.
- **`granted_abilities: [ability_id]`** — while equipped, the character *has* the ability: it appears on the quickbar and queues exactly like a learned tree ability (Chapter 9 §5), with type and cost per its data (D-24). Unequip removes it; queued instances cancel cleanly (Chapter 2 §7).
- **`reaction_triggers: [{event, predicate, effect}]`** — conditional effects that fire **automatically** during combat, using the D-25 arming grammar: a jacket that vents smoke when you take a crit, a blade that arms its weaponskill on kill. Reactions are never player-invoked and never occupy hotbar slots — the item acting, not the character choosing.

**Effective vs. bought is the load-bearing line** (D-34 rev 3): Chapter 2's assembly — attack rolls and defense DCs — reads *effective* values (base + contributions per the rules above; the weapon pair choose-better, D-74 rev 2). The character sheet, dialogue gates (D-65 rev 2), and world checks (Chapter 10) read *bought* stats only. A +2-effective-Physical gauntlet makes you hit harder; it does not unlock a 15-Physical dialogue option, and it never touches derived VP (which reads bought Physical, D-43). Identity stays bought; gear shifts odds — and the pre-spend odds in the nameplate (D-72) already tell the player exactly how much.

## 7. The non-weapon families

The engine treats Head/Body/Hands/Arms/Implant/Belt identically — same base vocabulary (§6), different slot tags; what differs is content convention (guidance, not engine law): **Body/Head/Hands** lead with `stat_overrides` and defense-scoped `stat_bonuses` (the armor you wear into fire — flat protection that does not care how strong you are); **Belt** carries utility bonuses and reaction triggers — and the **stealth field generator** (r22, D-148): the belt item that Chapter 2 §4.6's stealth mode requires at entry, a pure equipment check with no stats and no charges (the KotOR generator's shape); **Armbands** are the granted-ability family — powers you wear (D-75 rev 2's third leg); **Implant** carries persistent stat bonuses. Family conventions keep tooltips honest (a body item granting an armband's power would confuse the D-72 contract) and keep the 9-slot screen scannable. Model hooks (`headhook` etc.) are Chapter 14's problem; the slot table is the contract.

## 8. Use-items & consumables (D-77)

The FB-INP-07 classes on keys 4–7: **medical** (VP restore — `heal_profile: {dice, flat}` rolls on the user's stream `"item_heal"`, replay-stable), **friendly-power** items (effects on allies through the same pipeline), **mines** (placement drops a trigger entity; detonation runs the Chapter 2 §8 contest against every actor in radius — friendly fire on, a mine is a commitment), and **other** (the open class). In combat, `use_item` enqueues as a queue action at FB-CBT-04's 1500 ms rescale — items are deliberate actions, not free button presses; out of combat, instant.

**Support-item auto-use conditions (r22, D-147 — the SUPPORT policy's data):** every usable item family declares its auto-use condition in data, and *only the SUPPORT policy reads it* (Ch2 §7; MELEE/RANGED legs never auto-consume, GRENADIER's grenades ride the policy's own targeting rule, mines are never auto-placed — a placement is a commitment):

| Family | Auto-use condition (evaluated by the SUPPORT leg, Ch4 §6) |
|---|---|
| `MEDICAL` | any living party ally below FB-CBT-30 (0.90 VP) — neediest first |
| `FRIENDLY_POWER` (buff/stim) | a party ally without this item's effect active |
| `FRIENDLY_POWER` (revival) | a DOWNED party ally |
| `MINE` / grenades / weapons | never auto-used via conditions (GRENADIER's policy handles grenades; everything else is player-authored) |

Player-authored item intents still outrank the policy (the queue beats the stance, Ch2 §7) — a companion at 1 VP *without* a SUPPORT companion is still the player's decision to make, which is what deliberate combat means (r22: supersedes this section's r20 blanket "AI never auto-consumes" — D-147's ruling narrows it to the non-SUPPORT policies).

## 9. The moneyless economy & printing (D-76 rev 2)

No currency, vendor, price, tag-for-sale, or salvage exists at the data layer — there is no `value` field to populate (Chapter 9's AC-9.10 UI lint extends here to a schema lint). **Licenses are permanent**: holding one means printing that item as much as you want, at any printer, forever — the license is never consumed, and Chapter 10's station interaction merely verifies possession. **Basic items** (no license requirement) print freely from the start. Every item id carries a data-authored `stack_cap` (balanced by item power — O-08), and **the cap's entire jurisdiction is the printer**: while the held count is at cap, the printer refuses ("you cannot carry more of these from a printer") — that refusal is the whole feedback loop. **Items acquired any other way — loot, containers, quest grants, join kits, crafting outputs — stack without bound** (D-76 rev 3); there is no general carry limit anywhere in the engine, and loot pickup never consults `stack_cap`. Printing costs nothing — no materials (that is crafting, §10), no cooldowns. License acquisition: found in the world, quest rewards (`grant_item` watch effects, Chapter 5 §7), join kits (D-54). The scarcity story is authored: what a printer can make is what someone licensed, and how fast you can *print* is what the caps allow.

## 10. Item lifecycle: crafting, upgrades, disposal (D-78 rev 2)

Two separate world benches, both out-of-combat station interactions (Chapter 10 owns the prompts):

- **Crafting bench**: builds items from **materials** — placeholder-named **parts** and **chemicals** (ordinary tagged items; final names are O-08's pass). Recipes are data (`RecipeData {inputs: [{item, count}], output}`); crafting has **no license requirement** — the cost is materials alone, and materials are the only things crafting consumes.
- **Upgrade bench**: affixes **upgradables** (`UpgradeData`) onto items that can receive them — `upgradable: false` items reject with `intent_rejected{NOT_UPGRADABLE}`. Each affix takes one of the host's `upgrade_slots` and **stacks additively onto whatever the item already does** — the same fields (stat bonuses, overrides, damage, effects), summed. The affixed list is an item instance's only state (§3); it saves, replays, and tooltips like any other data.

Disposal is physical: items leave the party by being left in world containers (`transfer`), where Chapter 8's world remembers them and Chapter 13's save keeps them; there is no void to vendor into. Key items are `droppable: false` — every exit path rejects them (`intent_rejected{NOT_DROPPABLE}`), tooltips say so, and quest logic never has to wonder where its McGuffin went. Grants (starting kits, quest rewards) are idempotent on save/load (D-54 discipline); prints and crafts are events like any other.

## 11. Containers & loot (the item side)

A container is Chapter 8's world entity carrying an inventory of the same `{item_id, count, upgrades}` records. Contents are authored data, two legal forms: **fixed lists** (the default — what you see is what was placed) and **weighted tables** (`[{item_id, weight, count}]`), drawn once, on first open, from `stream(container_id, "loot")` — deterministic, replay-stable, and persisted with the container's emptied state (Chapter 13). No container respawns: supply flows from printers and crafting benches now, so a restocking crate would only muddy authored discovery (the same spirit as D-16's chain-pull watch). Discovery events (minimap dots, Chapter 9 §7) belong to Chapter 10's interaction pass; this chapter guarantees the contents underneath it are exact.

## 12. Text, icons & tooltips

Every item carries `name_key`/`desc_key`/`flavor_key` (TLK discipline, D-63 — the Torchsword's flavor is canon in the translation table, structure in the data file). The tooltip's mechanical summary is **generated from data, interpolated with named parameters only** — "+{n} effective {stat} ({scope})", "defends at flat {value} {stat}", "grants {ability}" — never concatenated (the same lint Chapter 5 §4 runs for dialogue). The D-72 contract lands here as data: a tooltip must be constructible for every item from its fields alone, because hover == focus == TTS reads the same string. Icons are imported assets riding the item id (Chapter 16's pipeline owns them); odds in printer previews are requested from Rules, never computed on the UI side (Chapter 9 §9).

## 13. Determinism & saves

Every mutation above is an event with full payload, so a replayed event stream rebuilds every inventory and equip state exactly (AC-1.10 family). Randomness appears at two points, both stream-disciplined: heal rolls (`stream(actor, "item_heal")`) and loot draws (`stream(container, "loot")`) — same seed, same results, restore-included. The save payload is the service dumps: inventory lists (with affix lists), slot assignments, container states, materials spent through crafts (Chapter 13 serializes; this chapter defines the fields). Double-load is idempotent; grants never duplicate.

## 14. Acceptance criteria (headless, gdUnit4 — the chapter's definition of done)

- **AC-7.1** Schemas: every `ItemData` subclass validates; DataDB resolves all cross-ids (license→item, loot→item, ability→weapon-tag, watch `grant_item`→item); lint fails on orphans.
- **AC-7.2** Valve: all §2 intents validate and emit their events; illegal ops reject with specific codes (`IN_COMBAT`, `BAD_SLOT`, `NOT_DROPPABLE`, `UNRESOLVED_ID`).
- **AC-7.3** Slots: exactly 9; the family legality matrix holds both directions (no item equips into an illegal slot, no slot accepts an illegal family); every slot maps to its one closed-vocabulary hook (D-123 rev 2); no swap intent exists in the API (D-74 rev 2 — the selector picks per attack, nothing swaps).
- **AC-7.4** Weapon selection: with two weapons equipped, every weapon attack (basic and weapon-attack abilities) rolls with the **better-odds weapon** — exact contest odds computed per weapon, tie → right slot — and uses that weapon's pairs and damage base (property test across a two-weapon × target-stat grid).
- **AC-7.5** Effective-stat assembly: item bonuses sum into effective attack/defense values; overrides apply as best-of {base + bonuses, each override}; the weapon pair contributes choose-better, never summed — property tests against hand-computed values (D-34 rev 3, D-74/75 rev 2).
- **AC-7.6** Bought-stat purity: effective contributions change combat assembly only — the sheet, dialogue gates (D-65 rev 2), and world-check inputs read bought stats; equipping full gear changes derived VP by 0 (VP reads bought Physical, D-43) — arch + property.
- **AC-7.7** Use-items: in combat, `use_item` enqueues and resolves at FB-CBT-04; out of combat, immediate; heals roll on the user's stream and are replay-stable; BT code never emits item intents (arch).
- **AC-7.8** Moneyless schema: no `value`/`cost`/`price`/`sell` field exists in any schema or content file (lint); acquisition and creation events are exactly the §9–§10 shapes.
- **AC-7.9** Printing: a license is never consumed by printing; prints succeed while inventory count < `stack_cap`; at cap the printer rejects with the cap reason; basic items print with no license at all; acquisition from loot, grants, and crafts ignores `stack_cap` entirely (D-76 rev 3 — stacks are unbounded off the printer).
- **AC-7.10** Loot: fixed lists transfer exactly; weighted tables draw deterministically from the container stream (same seed → same contents); emptied state persists across save/load.
- **AC-7.11** Text: every item resolves `name_key`; generated tooltip strings use named-parameter interpolation, zero concatenation (lint); a tooltip is constructible from data alone for every schema family.
- **AC-7.12** Saves: inventory + equipment + container dumps restore losslessly; double-load idempotent; grants and prints never duplicate on restore.
- **AC-7.13** Lifecycle: key items reject every exit path; disposal only via container `transfer`; the only instance mutation is affix composition through `affix_upgrade` (validated: host upgradable, slot free, upgrade id resolves) — no free-form item-mutation API exists (arch test on `src/sim/items/`).
- **AC-7.14** Crafting & upgrades: recipes consume exactly their inputs and produce exactly their output (`item_crafted`); affixes stack additively onto the host's existing fields and persist save/restore; `NOT_UPGRADABLE` rejects on fixed items; materials are consumed only by crafts.

## 15. Handoff

Chapter 8 receives: containers as world entities, creature kits (natural-weapon items), encounter drop tables, and the area-item authoring surface. Chapter 10 receives: interact prompts for containers, printers, and the two benches (this chapter supplies license/material/affix data and the `print`/`craft`/`affix_upgrade` intents), and environment interactions that consume items (the Torchsword cutting bulkheads). Chapter 9 renders everything here (Equip/Inventory tabs, loot panel, printer preview, bench screens) under its zero-state contract. Chapter 13 saves every field this chapter defines. Chapters 14/15 receive model hooks and item SFX ids; Chapter 16 owns icon/asset authoring and the item content pass.

## 16. Revision history

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-11-22 | Initial chapter. ItemData family + instance model (gloot declined), 9-slot equipment with one active weapon, +MOS-on-pairs gear vocabulary (never stat raises), weapons per Ch2/Ch3, use-items at FB-CBT-04, moneyless economy with license-gated printing and the new `grant_item` watch effect, containers & deterministic loot, tooltip/text contract, determinism & save fields, 13 acceptance criteria. |
| 2 | 2026-11-22 | **User overrides (R11):** D-74/75/76/78 rev 2 — two-weapon fighting locked in as **choose-better** (both slots live, no swap intent, defense takes the better weapon contribution); gear vocabulary rewritten to **effective stats** (bonuses, flat defensive overrides, granted abilities, auto reaction triggers — no item MOS; D-34 rev 3/D-36 rev 3 ripples); printing **unlimited** with permanent licenses + per-item `stack_cap` carry limits; **crafting & upgrade benches** added (materials: placeholder parts/chemicals, O-08). §1–§7, §9–§13 and AC-7.4/7.5/7.6/7.8/7.9/7.13 rewritten; AC-7.14 added. |
| 3 | 2026-11-22 | **R20 consistency pass:** the slot table's model-hook column aligned to the closed D-123 rev 2 vocabulary (one `hook_<slot>` per slot — the informal `rhand`/`lhand`/`headhook` names and two hookless slots are gone; AC-7.3 updated); AC-7.3's stale `swap_weapons` leftover deleted (D-74 rev 2 removed the swap intent — nothing works "out of combat only" that cannot exist at all); `stack_cap` scoped to **printing only** (D-76 rev 3 — §9 and AC-7.9: loot/grants/crafts stack unbounded). |
| 4 | 2026-11-24 | **r22 (D-147/D-148):** §4 one **canonical slot id** per slot, hook and family derived (F-55); the choose-better selector's metric named — **expected damage per swing** (F-53); §7 Belt convention gains the **stealth field generator** (D-148's required equipment); §8 the **support-item auto-use condition table** (D-147's ripple — medical < 0.90 VP, stim unbuffed, revival DOWNED) narrows the r20 blanket 'AI never auto-consumes' to the non-SUPPORT policies. |
