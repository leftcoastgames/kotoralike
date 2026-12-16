# Spec Chapter 2 — Combat Director

**Status:** authoritative · **Depends on:** `DECISIONS.md` (D-09…D-31, D-33…D-45; **D-156 rev r52: E/Q cycles EVERY living creature — hostiles first by distance, then friendly NPCs, then companions; only a HOSTILE becomes the leader's attack target; D-158 rev r53: the cycle also covers every discovered environment interactable — one Q/E loop for the whole area**), `00-feel-bible.md` (FB-CBT-*, FB-CLK-*), Chapter 1 (§4 phase machine, §5 ability model, §6 determinism) · **Consumers:** Chapters 3, 4, 7, 9, 10

## 1. Scope

Chapter 1 delivered the machinery: tick phases, action slots, intent gates, the arming evaluator, the event stream. This chapter delivers the *rules that run on it*: combat lifecycle (entry/exit), initiative, the full 3d6+MOS math with stat and DC assembly from the eight intelligences, vitality/downed/death, threat and target selection, action economy and stances, grenades and area effects, difficulty application, the targeting-UI contract, the combat log, and the balance-simulation harness. Every system here is headless-testable; the UI section is a *contract* (events consumed, intents emitted), not a widget spec — widgets are Chapter 9.

Design intent throughout: combat is **deliberate** (the design notes' word). Fewer, more consequential decisions than KotOR; the binary battery is the tempo layer; arming chains are the expression layer; the MOS ladder is the variance layer — the bell curve concentrates outcomes near the middle, so every +1 of margin is precious and spending battery for +2 is a real decision.

## 2. Combat lifecycle

**Entry.** Combat starts when any of: (a) a hostile actor and a party actor perceive each other (perception phase 3), (b) the player issues an attack intent against a targetable hostile, (c) a script/trigger fires `force_combat` (ambushes, Chapter 8). Entry performs, atomically: snap **all** actors' batteries to FULL (D-16); roll initiative for every combatant (§3); emit `combat_started{participants, reason}`; switch battery recharge to combat rate (D-15). Entry happens between ticks — the first combat tick is the next tick after entry.

**Exit.** Combat ends on exactly three outcomes (D-149, user-ruled 2026-11-24 — supersedes D-45's "cannot disengage mid-fight" framing):

1. **VICTORY** — the last hostile actor dies: `combat_ended{VICTORY}` publishes in that tick's event flush; the battery rate switches back to explore on the following tick; downed party members auto-revive (§5).
2. **WIPE** — all party actors downed: `combat_ended{WIPE}` publishes and the game state shows the defeat screen (load last save / main menu — presentation, Chapter 9).
3. **AREA_TRANSITION** — the party leaves the area through a world transition (Chapter 8 §4): `combat_ended{AREA_TRANSITION}` publishes, the encounter's live state discards, and the next time the party enters the area the enemies are back in their **original state** — spawn positions, full VP, pre-aggro (Chapter 8 §9's reset rule; destroyed hostiles and looted containers persist per the world diff). A transition during combat is legal **only when the entire party is gathered** — every living party member within the transition's activation radius (Chapter 8 §4); companions auto-follow the leader toward it, so walking to the door gathers them.

**Pursuit never gives up (D-149):** once aggro'd, hostiles chase and attack for as long as the combat lasts — there is no leash reset and no morale timeout inside a fight (KotOR behavior, user-ruled). The player's **disengage button** (F, FB-INP-18 — the KotOR "cancel combat" key) **untargets the current enemy only**: combat does not end, the enemy keeps chasing and attacking. The zone transition is the one and only mid-fight escape, and it costs the reset above. Fleeing enemies (authored morale scripts that end their participation) remain Chapter 8 content-space; v1 ships none.

Encounter data — spawn groups, reinforcement waves, boss scripts — is authored content (Chapter 8) consumed here; the combat director knows nothing about where actors came from, only the live roster.

## 3. Initiative

**Initiative score = 3d6 + best of (Interpersonal, Musical) − 10** (D-37), rolled once per actor per combat at entry, from the per-actor RNG stream (`purpose: "initiative"`, Chapter 1 §6). Order is fixed for the whole combat: score descending, ties broken by actor ID (Chapter 1 §4 phase 5). Reinforcements that join mid-combat roll and slot into the existing order by score — nobody re-rolls, keeping the established order cheap to reason about and replay-stable.

The stat pairing is deliberate: initiative is *reading the room* — the intent of its people (Interpersonal) or its rhythm (Musical) — and it hands Musical, otherwise non-combat in v1, a combat role every single round. Initiative matters in exactly one place: **arbitration order within each tick**. A higher-initiative combatant's action resolves first, so mutual kills favor the faster actor and the slower one's intent may arrive at an already-changed world (their gate re-checks at resolution, Chapter 1 §5.3). It grants no extra actions. For scale (computed exactly over all 216 × 216 roll pairs, `scripts/mos_table.py`): best-stat 14 (+4) acts before best-stat 10 (+0) **79.4%** of the time, with **6.1%** of pairs tied to the ID tiebreak; 14 vs 12 (+2) narrows to 63.7% / 8.4%.

## 4. The rules math — 3d6 + MOS internals

### 4.1 The stat scale (D-33)

The eight intelligences live on a **d20-like scale** (D-33): point-buy creation from a base of 8 up to 18 (budget and cost ladder are Chapter 3's), with level growth beyond. Two rules convert a stat to math, and both are one-liners (FB-CBT-26):

- **Roll bonus = stat − 10.** A 14 contributes +4; an 8 contributes −2. No table, no half-points.
- **A stat used as a defense *is* the DC** — the **effective** value (base + item contributions, D-75 rev 2), no base-10 addition, no separate Defense stat (D-34 rev 3).

One property falls out for free and anchors the whole balance model (verified in `scripts/mos_table.py`): when attack stat equals defense stat the shift cancels — `3d6 + (S−10) vs S` — so **every equal-stat contest resolves at identical odds at any tier: 62.5% hit / 25.9% success+1 / 4.6% crit**. Level growth never moves the even-matchup baseline; only stat *differences* matter. Where each intelligence bites in combat, and where it gates content elsewhere:

| Intelligence | In combat (this chapter) | Content gates (owner) |
|---|---|---|
| **Physical** | common melee attack stat (weapon-declared pair); common defense stat; Vitality growth (§5) | physical interaction checks (Ch. 10) |
| **Spatial** | common ranged attack stat; default AoE dodge stat (§8); stealth — mover side (choose-**best** with Interpersonal) *and* observer side (choose-**lower** with Musical), §4.6 | aiming/piloting checks (Ch. 10) |
| **Intrapersonal** | mental/social defense stat | self-knowledge dialogue gates (Ch. 5) |
| **Interpersonal** | mental/social offense stat; **initiative** (choose-best with Musical); stealth mover side (choose-best with Spatial, §4.6) | persuade/deceive dialogue gates (Ch. 5) |
| **Logical** | common attack stat for tech-tagged abilities; item-use checks | terminals, repair, logic gates (Ch. 5, 10) |
| **Natural** | alternate melee attack stat (see the Torchsword, §4.3); toxin resist roll | environment-reading gates (Ch. 5, 10) |
| **Musical** | **initiative** (choose-best with Interpersonal); stealth observer side (choose-**lower** with Spatial, §4.6 — Musical's second combat role, D-148); otherwise non-combat in v1 (sonic abilities are tree design space) | the MAX scene, resonance gates (Ch. 5) |
| **Linguistic** | non-combat | lore, code-breaking, terminal paths (Ch. 5, 10) |

The attack/defense columns are *conventions of the data*, not engine law — every pairing is declared per weapon/ability (§4.3); this table is what content authors reach for by default.

### 4.2 The check pipeline

```gdscript
# pseudocode — the single resolution primitive, used by every roll in the game
func stat_mod(v: int) -> int:
    return v - 10                                           # D-33: d20-like scale, bonus = stat − 10

func best_stat_of(actor: SimActor, stats: Array[StringName], scope := "") -> StringName:
    # choose-best (D-34), returning WHICH stat won — the RNG stream key names
    # the stat by its enum name (r22/F-42: "check:PHYSICAL:actor.player",
    # never "check:14:..."). With a scope, reads EFFECTIVE values: base + item
    # contributions — bonuses add, overrides best-of, weapon pair choose-better
    # (D-74/75 rev 2; applied by EquipmentService, Ch.7 §6). Bought stats are
    # what the sheet, dialogue gates, and world checks read — never these.
    var best := stats[0]
    for s in stats:
        if actor.effective(s, scope) > actor.effective(best, scope):
            best = s
    return best

func attack_check(attacker: SimActor, defender: SimActor,
                  attack_stats: Array, defense_stats: Array,
                  mods := 0) -> CheckResult:
    var atk_stat := best_stat_of(attacker, attack_stats, "ATTACK")   # the stat that won choose-best
    var atk  := attacker.effective(atk_stat, "ATTACK")               # attacker rolls with their best (effective)
    var dc   := best_of(defender, defense_stats, "DEFENSE")          # defender's best (effective) of the pair IS the DC
    var stream := rng.stream(attacker.id, "check:" + String(atk_stat))  # named registry stream (Ch.1 §6, D-143)
    var sum := d6(stream) + d6(stream) + d6(stream)                  # 3d6 — three sequential draws, summed
    var total := sum + stat_mod(atk) + mods                          # mods stack additively, uncapped (D-36)
    var margin := total - dc
    var tier := (FAIL if margin < 0
                 else SUCCESS if margin <= 2
                 else SUCCESS_PLUS if margin <= 5
                 else CRITICAL)                                      # ladder FB-CBT-13, D-31
    return CheckResult.new(total, dc, margin, tier)
```

**No auto-hit, no auto-miss** (D-35). The uniform d20 needed natural-20/1 because a flat curve makes edge outcomes unreachable; the 3d6 bell curve doesn't need the patch. The drama lives entirely in the ladder — and because margins are bounded and common, +1 MOS is always meaningful. Open flavor question **O-06**: triple-six could escalate one tier and snake-eyes de-escalate one (1/216 each ≈ 0.46%) — a dice-ritual nicety, not a balance concern; undecided, off by default.

### 4.3 Stat pairs and DC assembly (D-34)

**There is no Defense stat.** Every attack and effect contests one of the *target's* intelligences, and the stat itself is the DC. Each weapon and ability declares two data fields:

- `attack_stats` — the attacker rolls `3d6 + (best of these − 10)`;
- `defense_stats` — the defender's **best** of these, as an **effective** value, **is the DC** (base + item contributions — D-75 rev 2; gear never touches the bought stat).

Both sides are **choose-best**. The canonical example, verbatim from the design notes:

> **Torchsword** — *An old Family-issued torchsword, useful for cutting into bulkheads. And fascists.* — Attacks with **Physical or Natural** against an enemy's **Physical or Spatial**.

A Witch with Natural 16 and Physical 10 swings this thing at +6; a Commissar with Physical 16 swings the same sword at +6 through the other side of the pair. And the raider it's pointed at defends with the *better* of its Physical and Spatial — weapon choice decides which of the enemy's stats you're testing, never just your own. The full contest table:

| Contest | Attacker rolls | Defender DC |
|---|---|---|
| Weapon attack (basic or ability riding the weapon) | 3d6 + (best of weapon's `attack_stats` − 10) + mods | best of the target's `defense_stats` (effective value) |
| Ability attack (battery/weaponskill with own pairs) | 3d6 + (best of ability's `attack_stats` − 10) + mods | best of the ability's `defense_stats` on the target |
| Mental/social effect | 3d6 + (Interpersonal − 10) | target's Intrapersonal |
| Toxin/disease | effect/item fixed DC | target rolls 3d6 + (Natural − 10) — the one target-rolls case |
| AoE (grenades, §8) | thrower: 3d6 + (Spatial − 10) + item accuracy | each target's best dodge stat (default Spatial) |
| **Stealth (opposed, §4.6, D-148)** | mover: 3d6 + (best of Interpersonal, Spatial − 10) | observer's **lower** of Spatial, Musical — the system's one choose-**lower** DC (user-designed: a hider exploits whichever of the watcher's attention stats is weaker) |

Weapons carry the pairs; weapon-attack abilities inherit the equipped weapon's pairs unless they declare their own (`is_weapon_attack: true`, Chapter 3 schema). Omitted `attack_stats` fill from tags (melee-tagged → `[Physical]`, ranged-tagged → `[Spatial]`, tech-tagged → `[Logical]`, mental-tagged → `[Interpersonal]` — R21 fill; an authored pair always overrides); an omitted `defense_stats` defaults to `[Physical, Spatial]` — the "can you land it on this body" pair the Torchsword declares explicitly. **Two weapons, choose-better** (D-74 rev 2): with both weapon slots filled, the selector computes each weapon's full contest odds (exact, §4.4/§4.5's math — R21 citation fix) and rolls with the better one (tie → right slot, deterministic); weapon defensive contributions likewise take the better of the two, never summed — Chapter 7 §4–§5 owns the inventory side. Battery abilities ride the same pipeline — the +2 MOS on `overload_sheath` (see `examples/abilities/`) is just `mods`, which is why the binary battery purchase is legible: you can compute your crit chance before you commit.

### 4.4 Stacking +MOS and the push-your-luck math (D-36)

All margin bonuses (ability mods, statuses — **gear adds no MOS**, D-75 rev 2) stack **additively with no cap** (FB-CBT-17). Buff-stacking is a real build lane, not a bug to fence: the point-buy ceiling bounds how much stat advantage a character can field, the bell curve's tapering tails make every stacked +1 worth less than the last, and the balance harness (§12) tracks stacked-roll tier distributions as a first-class cell — that is the whole safety story. Gear's lever moved one level down (effective stats, D-75 rev 2), and the harness follows it there (§12's effective-stat delta cell). The canonical worked example — the Witch above, Torchsword in hand (Natural 16 → +6), computed exactly (3d6, 216 permutations; reference table §4.5, `scripts/mos_table.py`):

| Torchsword Witch (Natural 16, +6) | vs mook DC 12: hit / +1 tier / crit | vs elite DC 16: hit / +1 tier / crit |
|---|---|---|
| Basic swing | 95.4% / 74.1% / 37.5% | 62.5% / 25.9% / 4.6% |
| Overload Sheath (+2 MOS, **spends battery**) | 99.5% / 90.7% / 62.5% | 83.8% / 50.0% / 16.2% |

Two lessons in one table. First, the choose-best lesson: the *same* Witch forced onto her Physical 10 (+0) against that mook hits only **37.5%** with 0.5% crits — the pair system means a weapon that speaks your best stat is worth more than any buff. Second, the battery lesson: on the elite, +2 MOS is the difference between a coin-flip and reliability, and **3.5×** the crit rate (16.2% vs 4.6% — r22/F-56: the number is 3.5, not "nearly four") — the moment the 18-second silence buys, visible in the numbers before you commit (a Chapter 9 nameplate requirement). And because stacking is uncapped, the ceiling is authored content: a late-game build stacking +6 stat, +2 battery, +2 an ally's buff reaches +10 vs that elite and crits **37.5%** of the time — exactly the degenerate case the harness exists to catch if content drifts there unintentionally.

### 4.5 Damage arithmetic

Ladder multipliers are stored as ×2/×3/×4 **over 2** and computed in half-units so damage stays integer (Chapter 1 §6): `damage = (base × num) / 2`, floor. AoE fail-tier uses ×1/2 with **minimum 1** (FB-CBT-23) — a grenade in the radius always singes. The 3d6 cumulative reference table (computed, `scripts/mos_table.py` in the spec repo; CI tolerance tests cite it):

| sum ≥ | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 | 14 | 15 | 16 | 17 | 18 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| P % | 100 | 99.5 | 98.1 | 95.4 | 90.7 | 83.8 | 74.1 | 62.5 | 50.0 | 37.5 | 25.9 | 16.2 | 9.3 | 4.6 | 1.9 | 0.5 |

### 4.6 Stealth (D-148, r22 — full system, user-ruled 2026-11-24)

KotOR's stealth is a skill check, a generator item, and a mode that combat cancels (manual, Skills and Stealth Mode: "Enemies must make an Awareness check versus the character's Stealth skill to see them"; "Combat cancels Stealth mode"). Ours keeps the shape and swaps the math for the user-designed contest: **the mover rolls the better of their Interpersonal or Spatial against the observer's lower of Spatial or Musical** (§4.3's table row — the system's only choose-**lower** DC, ruling quoted in DECISIONS.md D-148).

**Mode.** Stealth is a toggle intent (FB-INP-10; KotOR classic G) on the *player character only* in v1. Requirements to enter: not IN_COMBAT, and a **stealth field generator** equipped (belt-slot item, Chapter 7 §4's slot table and §7's Belt convention — the item is data, no charges). Entering stealth **auto-switches to solo mode** (Chapter 4 §4 — companions cannot stealth, so KotOR drops them from the active roster; manual: stealth puts you alone). Mode state: `HIDDEN` ↔ `VISIBLE`, persisted in the actor's save section, narrated on both edges (`stealth_changed{actor, from, to}`).

**Movement.** A hider moves at **walk speed only** (FB-MOV-01): running while HIDDEN breaks the mode immediately (`stealth_broken{cause: RUNNING}`). Walk-speed movement while hidden is otherwise normal movement through the D-150 authority — the movement record marks `mode: "stealth"`.

**Detection (D-148 rev 2 — one roll, long cadence, user-ruled 2026-11-24).** The per-physics-step perception sweep (Chapter 1 §6.1, Chapter 8 §6) skips HIDDEN actors entirely *unless* an opposed check succeeds. **A detection check is ONE roll — the hider's** (a roll of the stealther against the stat of the spotter, per the ruling): while a hider is inside any observer's perception radius with LOS, the hider draws `3d6 + (best of effective (Interpersonal, Spatial) − 10)` from their stream (`purpose: "check:STEALTH"` — the synthetic pair name, the D-143 vocabulary's one non-stat key), and that **single total is compared against every observing hostile's DC** — each observer's effective **lower** of (Spatial, Musical). `MOS ≥ 0` against an observer means that observer spots the hider; any spotter's success publishes `stealth_detected{hider, observer, margin}` and flips the hider to VISIBLE (`stealth_broken{cause: DETECTED}`) — the observer's AI may then target normally from the next tick. **The ambient cadence is one check per 6 ticks (18 s ≙ 3 rounds — FB-CLK-11, the battery-recharge length, user-ruled):** a per-tick cadence would guarantee spotting a committed hider in short order no matter their stats, because even a 99.5% hider fails inside a hundred ticks. One roll per window keeps stealth a *prowl*, not a countdown. **Off-cadence triggers:** a noise event (Ch10 §7's noise-ping — a bash, a run, a loud interaction) forces an immediate extra check that window; entering a *new* observer's radius+LOS mid-window does not (they wait for the next window — the check is time-boxed, not proximity-boxed).

**Breaking.** HIDDEN ends on: detection (above); **entering IN_COMBAT** (manual: "Combat cancels Stealth mode" — combat entry flips every hider to VISIBLE); issuing any attack, ability, item-use, or interaction intent (the intent is accepted; the mode breaks first, `stealth_broken{cause: ACTION}`); or running (above). Attacking from stealth carries **no bonus damage in v1** — the opening position is the advantage; a Sneak-Attack-style rider is open tree design space (noted in research §2's deviations).

**While HIDDEN:** excluded from hostile perception results (no `perception_changed{SEEN}` fires), untargetable by hostile AI and hostile auto-policies (Ch2 §7's stances simply never select a HIDDEN actor), and still fully visible to friendly perception (party bars, the player's own selection). Bash noise (FB-INT-05) and the Ch10 §7 noise-ping contest interplay unchanged — noise is heard regardless of hiding.

Narration: `stealth_changed`, `stealth_detected`, `stealth_broken` carry terse/verbose templates (Chapter 10 §12); the narration *queue policy* (Chapter 10 §12) puts them in the state-change priority class.

## 5. Vitality, damage, death & downed (D-41, D-43, D-44)

**Party VP** = `20 + 5 × (level − 1) + 2 × Physical` (FB-CBT-21, default-tunable; Chapter 3 owns growth pacing). Enemy VP comes from creature data (Chapter 8). A **single Vitality pool** (D-44) — matching KotOR itself, whose health layer is one vitality bar; the battery already plays the "second resource" role, and one pool keeps the HUD legible for the 3-second read.

Damage application order: ladder multiply → damage-type resistances (item/effect data, Chapter 7) → **difficulty scale** (FB-CBT-09) *only on enemy→party damage* (D-23: numbers, never rules) → apply, floor at 0. Every application emits `damage_applied` (or `action_resolved` for direct actions) with post-VP.

**Downed, not dead** (D-41): a party actor at 0 VP enters DOWNED — untargetable, slots cleared, dropped from arbitration and threat tables; enemies retarget via threat decay (§6). Revivable mid-combat by items/abilities (Chapter 7 data); auto-revives at 25% VP (FB-CBT-22) when `combat_ended{VICTORY}` publishes. An **enemy** at 0 VP is dead: removal sweep next tick (Chapter 1 phase 1), loot flags, `kill_credit{killer, victim}`.

**Kill credit is one rule (r22, F-32):** the killer is **the actor whose action resolved the kill** — the ability or item-use whose `action_resolved`/`aoe_resolved` carried `killed: true`. A death with no resolving action (environment damage, a DoT ticking, a status the victim applied to itself) falls back to **top cumulative damage** this combat, ties broken by actor ID (deterministic; a self-inflicted death with no other contributor is `SELF_KILL`). On-kill riders (Ch3 `grant_action` triggers, on-kill arming triggers, achievement seen-sets) key on this killer — KotOR grants its extra action on a kill to the actor that made it, and so do we. The engine grants nothing for the kill itself — **there is no kill-bonus** (D-38); an on-kill extra attack exists only as authored ability data (`grant_action` riding an on-kill trigger, Chapter 3). All three party members downed → `combat_ended{WIPE}`. Executing downed characters (`executes_downed` ability flag) and story deaths are content-space, not engine defaults — normal combat never perma-kills companions.

## 6. Threat & target selection (D-42)

Every combatant keeps a **threat table** over its enemies. Entries change: damage received **+1 per point**; an enemy who heals a target this combatant is attacking gains **+0.5 per point healed**; an un-engaged enemy within 10 m gains **+1 per tick** (proximity baseline — walking past a guard should make you its problem). Decay: every entry ×0.90 per tick in bookkeeping (phase 0, FB-CBT-19). On perception-entry, the perceived party actor (usually whoever walked in) takes the baseline lead.

AI target selection: **highest threat → nearest → actor ID** (stable, deterministic). Player-issued targets persist until invalid; revalidation on dead/downed/gone retargets per stance (§7). The threat table is queryable — "you have its attention" is a Chapter 9 nameplate element and a TTS cue (D-21). Taunt-style effects are `set_threat`/`mod_threat` effect types (Chapter 3 ability authoring), not engine specials.

## 7. Action economy, queue & stances (D-38, D-39)

**Baseline: one attack per tick — two per round** (FB-CBT-11, D-142; D-09's half-round attack ticks). Every combatant attacks on each of their arbitration ticks; durations and rates may be denominated in ticks or rounds under the fixed conversion **2 ticks = 1 round** (FB-CLK-02), and round-keyed rules (per-round effects, saves, FB-CBT-29's grant_action rate limit) align to the **combat-local** round boundary (Chapter 1 §4 phase 6). Actions **above** the baseline come **only from data** — ability `grant_action` effects (Chapter 3) — **never from stat thresholds and never from the engine itself** (D-38). There is no BAB-style automatic attack scaling and no engine kill-bonus (§5); in a classless system the tree carries progression, and "deliberate combat" means attack-count inflation must be *built*, not accrued. Granted actions are rate-limited by data semantics (at most once per source ability per round, Chapter 3) and resolve at the actor's next arbitration opportunity, visible in the queue like any intent.

**The 4-slot queue** (FB-CBT-01) is the player-facing intent buffer, one per party member: pending intents append; overflow replaces the oldest (FIFO); any slot can be cleared individually or all at once; the head slot fires at the actor's next arbitration opportunity; commands issued while paused flush at phase 2 (Chapter 1). Every change mirrors to `queue_changed`, which Chapter 9 renders both as the HUD queue *and* as the signature above-target icons (§9).

**Stances — the four policies (D-147, user-ruled 2026-11-24; replaces D-39's Aggressive/Ranged/Hold set outright).** A stance is the companion's *whole* combat behavior: target selection, movement, which armed abilities fire, and which items get used — not just the basic. The four:

| Stance | Policy (auto-action) | Movement |
|---|---|---|
| **MELEE** | close with the opponent the **player is targeting** (no player target → highest-threat hostile in perception) and **use melee abilities whenever they arm** (armed melee weaponskills queue themselves); otherwise the basic strike | moves to engage (FB-CBT-12) |
| **RANGED** | **plant feet and shoot at targets in range**: the player's target if within the equipped weapon's range and LOS, else the nearest hostile in range; **no ranged attack available** (out of range/LOS/no ranged weapon) → basic attack with the equipped weapon if the target closes, else hold fire | holds an ~8 m band (FB-CBT-28); backs off if the target closes; never chases |
| **GRENADIER** | from the enemies in combat, **pick the best target for a grenade** — the hostile maximizing radius-covered enemies with **zero allies in the blast radius** (never throw at a cluster an ally stands in; friendly fire is ON, FB-CBT-25) — then **use grenades until the stack is empty**; **otherwise defaults to RANGED** policy behavior | RANGED movement while grenades remain |
| **SUPPORT** | **spam support abilities** (support-tagged battery abilities and armed support weaponskills — battery gates still apply) and **use support items under item-type-specific conditions** (each usable item family declares its auto-use condition in data, Ch7 §8: *medical* → any ally below FB-CBT-30 (0.90 VP); *stim* → an ally without that stim's buff; *revival* → a DOWNED ally; Ch7 §8 owns the full table); **only attack enemies if no qualifying support ability or item usage is available** that tick — the basic strike is the last resort, never skipped while an ally is bleeding | follows the party's combat formation; moves to deliver touch-range support items |

Policy mechanics, shared:

- **Auto-use is per-policy (supersedes D-24's "never auto" and D-59's no-scripts stance — the KOTOR ruling, D-147):** KotOR's default script "will use feats, Force powers and occasionally medpacs" (manual, Scripts); our four policies are the same affordance with our ability model — MELEE auto-queues armed *melee* weaponskills; SUPPORT auto-uses *support* battery abilities and support items; RANGED/GRENADIER never auto-spend battery and never auto-fire weaponskills (their leg is the basic and the grenade). Player-issued intents **always override** the policy for that tick (queue beats policy; the policy fills empty slots only).
- **Default stance:** on companion join and on leader switch-away, the default is **weapon-appropriate** — a ranged weapon equipped → RANGED, else MELEE (KotOR's Default Attack uses whatever is equipped); GRENADIER and SUPPORT are always explicit player choices. A switched-away **ex-leader** takes the same default.
- **The leader** has no stance while directly controlled — but an idle leader in combat auto-fills the **basic attack** against their current target (KotOR's Default Attack behavior applies to the player character too; highest-threat if no target — r22, F-11: the leader is never a statue).
- **Out of combat** the policies idle (stances are combat behavior): companions follow via Chapter 4 §8; SUPPORT does *not* burn medpacs outside fights — out-of-combat VP regen (FB-CLK-05) is the rest mechanic, matching KotOR (no auto-heal between fights).
- Solo mode (follow-off; companions hold position) rides these stances and is specified in Chapter 4 §4. Stance changes come from the pause/party UI (Chapter 9 §3), emit `stance_changed{actor, from, to}`, and are replay-logged intents.

## 8. Grenades & area effects (D-40)

Throwing is an attack intent carrying a grenade item, targeted at a point or actor within targeting range (FB-CBT-15); the throw itself always lands at the aimed location — **the contest is per-target**, not the throw. The thrower contests every actor inside the item's radius (default 3.0 m, FB-CBT-24; per-item data): `3d6 + (Spatial − 10) + item accuracy` against **DC = that target's best dodge stat** (the item's `defense_stats`, default `[Spatial]`; FB-CBT-27) — the same attack math as everything else, one roll per target from the thrower's stream (`purpose: "aoe:<target_id>"`). The ladder maps to item damage: FAIL = 50% (minimum 1, FB-CBT-23) — the scramble-clear graze · SUCCESS = 100% · SUCCESS_PLUS = 150% · CRITICAL = 200%. *(Rev 2 fixes an inversion in rev 1, which had the target rolling a "dodge" that made damage worse the better it rolled; the corrected orientation — thrower rolls, target's stat is the DC — points every stat the right way.)* **Friendly fire is ON** (FB-CBT-25): deliberate combat means a grenade is a commitment, and the presentation must show the ally-harm warning ring before release (Chapter 9). Line-of-sight on the navmesh blocks radius expansion — grenades do not bend around walls; mines (Chapter 7 items) detonate through this same pipeline; battery/AoE ability variants reuse it with their declared pairs. Ground telegraph rings during targeting are presentation-only.

## 9. Targeting & combat UI contract (presentation-side; consumes events, emits intents)

The **signature element** — queued-action icons floating above the target — is a pure event consumer: it mirrors `queue_changed` for the *selected* party member's intents against the current target (up to 4, matching the queue) and clears icons as `action_resolved` events arrive, staged per FB-CBT-06.

- **Selection:** click/tap on an actor within 16 m (FB-CBT-15) emits `select_target`; attack-click on a hostile emits `attack_target`. Hover shows the nameplate: name, VP bar, status icons, battery pips **for elites/bosses only** (the telegraph language of D-32), threat-attention marker (§6).
- **Cycling:** **Q / E** (next / previous hostile — the KotOR PC default, user-verified; FB-INP-14), plus D-pad left/right, mouse-wheel, and click, cycling from the current target by threat desc → distance → ID; touch taps directly. Tab remains *leader switch* (FB-INP-04 — Chapter 4 §3). Pre-spend odds (§4.4) display in the nameplate for the selected party member's head-of-queue ability.
- **Disengage:** **F** (FB-INP-18 — KotOR's "cancel combat") clears the current target selection and emits `untarget` — nothing else. Combat persists; pursuit continues (D-149); the next hostile action lands as normal. The one escape is a zone transition with the party gathered (§2).
- **Telegraphs:** `telegraph_started{actor, ability, resolve_tick}` renders a windup bar. Enemy battery abilities and any ability flagged `telegraphed: true` always telegraph from the round boundary they queue on and resolve ≥ 1 tick later — this is the counterplay that makes *holding* your battery correct play (the R3 design intent, now an engine guarantee).
- **Damage numbers:** floating, tier-colored (colorblind-safe palette, D-21), staged per FB-CBT-06.
- All targeting state is presentation-local; the sim knows only intents (INV-01).

## 10. Event catalog additions (extends Chapter 1 §8)

`combat_started{participants, reason: PERCEPTION | PLAYER_ATTACK | SCRIPT}` · `combat_ended{outcome: VICTORY | WIPE | AREA_TRANSITION}` (r22: the third exit, D-149) · `initiative_rolled{actor, score, position}` · `damage_applied{target, source, amount, tier, after_vp}` (non-action damage: DoTs, AoE ticks) · `aoe_resolved{thrower, item, center, radius, hits: [{target, attack_margin, tier, damage}]}` · `threat_lead_changed{enemy, new_leader}` · `stance_changed{actor, from, to}` · `downed{actor, cause}` · `revived{actor, vp_frac}` · `kill_credit{killer, victim}` (killer = the actor whose action resolved the kill, §5 — r22/F-32) · `action_granted{actor, source_ability, count}` · `telegraph_started{actor, ability, resolve_tick}` · `queue_changed{actor, slots}` · `stealth_changed{actor, from, to}` · `stealth_detected{hider, observer, margin}` · `stealth_broken{actor, cause: DETECTED | RUNNING | ACTION | COMBAT_ENTRY}` (r22/D-148) · `untargeted{actor}` (the disengage's feedback event, D-149). Every payload is narratable (D-21/D-29).

## 11. Combat log & narration

Log lines are written in journal sync (Chapter 1 phase 9): tick-stamped, translation-keyed with parameters (text lives outside content files — TLK discipline). Line format: `[t042 r21] vex.overload_sheath → raider_2 :: MOS 4, SUCCESS_PLUS, 12 dmg (downed)`. TTS phrasing examples — "Vitality hit, margin three, bonus damage." · "Reignition armed." · "Battery ready." · "Bruiser winding up: area smash, two ticks." — with terse/verbose modes as accessibility options (Chapter 10).

## 12. Balance simulation harness

The golden-replay machinery (Chapter 1 §6) doubles as the balance loop: scripted reference builds (ability sets + stats + gear) fight scripted encounter sets headlessly, 10,000 runs per cell, emitting a summary JSON — win rate, TTK distribution in ticks, battery spends per actor per fight, arming-chain coverage (did each weaponskill arm at least once per N fights), damage-tier distribution, **stacked +MOS roll distributions** (uncapped stacking, D-36 — the early-warning cell for buff-stacking drift; §4.4's +10-stacked build is the reference point), and **effective-stat deltas** per build — the gear watch since D-75 rev 2 moved items off MOS onto effective stats. CI asserts distributional stability (±2% across seeds at 10k) and, against the shipped reference encounter set (`examples/encounters/reference_ladder.json`, D-86), win-rate bands per difficulty (e.g. 85–95% for competent builds on standard). Chapter 3's ability-tree balance runs through this same harness — it is the project's regression ratchet for feel.

## 13. Acceptance criteria (headless, gdUnit4 — the chapter's definition of done)

- **AC-2.1** Initiative: rolled once per combat per actor from the purposed stream; order stable all combat; ID tiebreak; reinforcement slots by score without re-rolling others.
- **AC-2.2** Pair assembly: an attack rolls `3d6 + (best of attack_stats − 10) + mods` against the defender's best `defense_stats` as DC; weapon attacks inherit the equipped weapon's pairs; ability-declared pairs override; tag defaults fill omissions (melee→Physical, ranged→Spatial, tech→Logical; defense default `[Physical, Spatial]`).
- **AC-2.3** Ladder boundaries exact at margins 0/3/6; 10k-roll tier frequencies within ±1.5 pp of the §4.5 reference table.
- **AC-2.4** +MOS stacks additively with **no cap**: +2 and +3 from three sources resolves at +5 (property test across source combinations; distribution reported to the harness cell).
- **AC-2.5** No auto-hit/miss: an extreme-stat attacker vs minimum DC still rolls, and results are math-only.
- **AC-2.6** Kill handling: a kill emits `kill_credit{killer, victim}` with the killer = the resolving action's actor (environment deaths fall back to top cumulative damage, ID tiebreak, SELF_KILL when alone); a kill grants nothing by itself; an ability with `grant_action` on an on-kill trigger grants exactly once per source ability per round (`action_granted` emitted).
- **AC-2.7** Stances (D-147's four): MELEE closes with the player's target and auto-queues an armed melee weaponskill the tick it arms; RANGED holds the 8 m band and never chases (no in-range target → hold fire); GRENADIER throws at the best cluster (max covered enemies, zero allies in radius) until the stack is empty, then behaves as RANGED; SUPPORT uses a medpack on an ally at < 0.90 VP and only basics when nothing qualifies. Player intents override the policy for that tick.
- **AC-2.8** Threat: damage +1/point, heal +0.5/point to the healer, proximity +1/tick within 10 m, decay ×0.90/tick — asserted numerically over 10 ticks; lead change emits `threat_lead_changed`.
- **AC-2.9** Grenade: thrower contests each target in radius (`3d6 + (Spatial−10) + item accuracy` vs the target's best dodge stat); FAIL damage = `max(1, floor(base/2))`; friendly fire damages an ally in radius; radius from item data; navmesh LOS blocks through-wall hits.
- **AC-2.10** Downed: party actor at 0 VP → DOWNED, untargetable, slots cleared; auto-revive at 25% VP on VICTORY; enemy at 0 → dead, swept next tick.
- **AC-2.11** Difficulty: identical seed and script across the three difficulties produce event streams differing *only* in enemy→party damage by 0.5/1.0/1.5.
- **AC-2.12** Combat exit: last hostile death publishes `combat_ended{VICTORY}` in the same tick's flush; battery switches to explore rate the next tick.
- **AC-2.13** Telegraphs: every enemy battery ability and `telegraphed: true` ability emits `telegraph_started` with `resolve_tick ≥ tick + 1`.
- **AC-2.14** Harness: a 10k-fight cell completes headless in < 5 CI minutes; summary JSON is schema-stable; win-rate ±2% across seeds; stacked-MOS distribution cell present.
- **AC-2.15** Queue: 4 slots, append with FIFO overflow, per-slot and full clear; `queue_changed` mirrors every mutation; head slot fires at the actor's next arbitration.
- **AC-2.16** Equal-stat invariance: property test — for S in 8…18, stat S attacking defense S yields identical tier frequencies (62.5% / 25.9% / 4.6% within ±1.5 pp at 10k rolls per S).
- **AC-2.17** Stealth (D-148 rev 2): the detection check rolls **once per 6-tick window (18 s, FB-CLK-11)** — `3d6 + (best of (Interpersonal, Spatial) − 10)` from the hider's stream, that single total compared against **each** observing hostile's lower-of (Spatial, Musical) DC — property test over the edge stats (mover best 13 vs observer lower 8 stays hidden ~99.5% per check; both 14/14 → ~50%); a noise event forces an immediate off-cadence check; detection flips VISIBLE and publishes `stealth_detected` then `stealth_broken{DETECTED}`; combat entry, any action intent, and running each break the mode; walk-speed movement does not; **per-window roll count is exactly one** regardless of observer count (replay-stable draw count).
- **AC-2.18** Combat persistence (D-149): the disengage intent (`untarget`) clears targeting and emits `untargeted` — `combat_ended` is NOT emitted, and the hostile's next arbitration still resolves an attack; combat only ends on VICTORY / WIPE / AREA_TRANSITION (transition gated on party-gathered, Ch8 AC).
- **AC-2.19** Leader auto-basic (F-11): a directly-controlled leader with an empty queue and a live target auto-fills the basic strike; a switched-away ex-leader takes the weapon-appropriate default stance (ranged weapon → RANGED, else MELEE).

## 14. Handoff to Chapter 3 (progression & trees)

Chapter 3 receives: the stat scale (D-33: d20-like, bonus = stat − 10, stat-as-DC), weapon/ability stat-pair declaration (D-34), the `grant_action` effect type and its once-per-source rate limit, arming-chain queryability (Chapter 1 §5.2), damage arithmetic, and the balance harness. It specifies: point-buy budget and level growth, tree data schema (`.tres`), crossovers, the chain inspector UI, and ability-authoring conventions.

## 15. Revision history

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-11-22 | Initial chapter. Combat lifecycle, initiative, 3d6+MOS internals, DC assembly, vitality/downed, threat, economy/stances, AoE, targeting contract, log, balance harness. |
| 2 | 2026-11-22 | **User override round.** Stats moved to a d20-like scale: bonus = stat − 10, stat-as-DC (D-33/34 rev 2); attacks/abilities declare choose-best attack/defense stat pairs (Torchsword example); initiative = best of Interpersonal/Musical (D-37 rev 2); +MOS stacking uncapped (D-36 rev 2); engine kill-bonus removed — extra actions from `grant_action` data only (D-38 rev 2); grenade contest reoriented to thrower-rolls vs dodge-stat DC, fixing rev 1's inverted dodge (D-40 rev 2); single-pool rationale corrected to match KotOR (D-44 rev 2). All worked examples recomputed via `scripts/mos_table.py`; equal-stat invariance documented (AC-2.16). |
| 3 | 2026-11-22 | Forward-reference and input fixes: solo mode now points at Chapter 4 §4 (was mis-cited to Chapter 9); hostile cycling moved off Tab (D-pad / mouse-wheel / click — Tab is leader switch, FB-INP-04, Chapter 4 §3). No rule changes. |
| 4 | 2026-11-22 | **User override (R8):** hostile cycling bound to **Q/E** (next/previous), the KotOR PC default (D-61, FB-INP-14); D-pad / wheel / click remain secondary bindings. |
| 5 | 2026-11-22 | **User override ripple (R11, items rev):** assembly now reads **effective** stats — `best_of` takes a scope, DC = best of pair's effective value (D-34 rev 3, D-75 rev 2); gear removed from +MOS sources (D-36 rev 3); two-weapon choose-better selector documented (D-74 rev 2); harness adds the effective-stat delta cell. No worked example changed — reference builds in §4.4 are gear-less. |
| 6 | 2026-11-22 | **R20 consistency pass:** §7's baseline rewritten to **one attack per tick, two per round** (D-142, FB-CBT-11 — aligning downstream text with locked D-09); the denomination law (2 ticks = 1 round) and combat-local round alignment stated here; §4.2's dice pseudocode fixed to three separate summed draws (`3 * d6(stream)` was uniform 3×d6, not 3d6); `aoe_resolved`'s `dodge_margin` renamed `attack_margin` (D-40 rev 2's orientation); §12 cites the now-shipped reference ladder. |
| 7 | 2026-11-23 | **Solidarity Engine Phase 0 (R21):** §4.3 mental-tag fill `[Interpersonal]`; §4.3's choose-better citation fixed to §4.4/§4.5. |
| 8 | 2026-11-24 | **r22 (user rulings D-147/D-148/D-149):** §2 exits rewritten — VICTORY / WIPE / **AREA_TRANSITION** (party-gathered gate, reset-on-re-entry), the **disengage button** (F — untarget only, combat persists), in-combat pursuit unbounded; §4.1/§4.3 the stealth contest rows — **D-148's formula** (mover better-of Interpersonal/Spatial vs observer lower-of Spatial/Musical, the system's one choose-lower DC), the Environmental-check row deleted (D-90 rev 2/3, F-54); §4.2's pseudocode names the winning stat in the stream key (F-42); §4.6 **the stealth system** (mode, generator, walk-only, per-tick detection cadence, break conditions, auto-solo — D-148); §5 kill credit = the resolving action's actor (F-32); §7 **the four stances** MELEE/RANGED/GRENADIER/SUPPORT replace Aggressive/Ranged/Hold (D-147, F-06 — KotOR auto-use proceeds); §9 disengage binding; §10 events: `AREA_TRANSITION`, the stealth family, `untargeted`; §4.4's crit multiple fixed to 3.5× (F-56); AC-2.6/2.7 rewritten, AC-2.17–2.19 added. |
