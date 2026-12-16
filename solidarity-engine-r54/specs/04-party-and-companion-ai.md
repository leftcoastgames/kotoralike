# Spec Chapter 4 — Party & Companion AI

**Status:** authoritative · **Depends on:** `DECISIONS.md` (D-03, D-11, D-22, D-24…D-28, D-39, D-41, D-49 rev 2, D-53…D-60; D-56 rev 2, D-58 rev 2; **D-155 rev r51: collision is hard — no actor ever passes through another; the leader's bump ORDERS the companion aside (the dodge) and that is the only automatic relief; a companion that can't clear holds the leader blocked until the player switches characters and moves it by hand; E-188's phase-through window is deleted**), `00-feel-bible.md` (FB-CBT-01/10/12/28, FB-INP-04/05/14, FB-MOV-05/09/10/11, FB-PROG-03/04/09), Chapter 1 (§2 valve, §3 clocks, §4 phase machine, §6 determinism, §7 states), Chapter 2 (§2 lifecycle, §5 downed, §6 threat, §7 stances & queue, §9 targeting), Chapter 3 (§2 picks, §3 companions & `recommended_for`, §4 trees, D-53/54 grants) · **Consumers:** Chapters 5, 8, 9, 10, 12, 13

## 1. Scope

Chapters 1–3 delivered the machine, the rules, and the growth. This chapter delivers the *company*: the party service (active trio, roster, bench), the control model (one leader, hot-switching, downed-leader handoff), solo mode, the companion AI stack on LimboAI, follow steering and formation, the swap flow, and companion auto-leveling. Everything here is headless-testable: the AI is data and code that runs inside the simulation, emitting intents exactly like a keyboard.

Design intent, three sentences: **companions are actors first, pets never** — the same behavior-tree machinery drives enemies (Chapter 8 authors their trees), so nothing here is a companion-only special. **The AI is the fifth intent emitter**: keyboard, mouse/pad, touch, voice (D-22) — and AI — all speak the same intent vocabulary through the same bus (INV-01), which makes authority unambiguous: whoever's intent is in the slot wins. **Command is sacred**: the 4-slot queue (FB-CBT-01) is the player's authored will for that character; the BT never writes it, only fills the silence when the player hasn't (D-59).

## 2. Party service & composition (D-28, D-60)

`PartyService` (autoload, Chapter 1 §9) owns membership state and nothing else — no combat logic, no AI:

- **Active party: up to 3** — a **ceiling**, not a fixed trio (FB-CBT-10, D-28 rev 2): the cold open runs **solo** (the Captain alone, pre-chargen — D-70 rev 2's sequencing), and composition is 1–3 during play, growing by companion recruitment (Chapter 5's `companion_recruit` watches) and never exceeding 3. Of the actives, one is the **leader** (§3). **Roster: Captain + 4 companions** (Witch, Commissar, Doctor, Engineer — D-28), designed to allow growth. Everyone not active is **benched**.
- Membership is data: roster entries carry creature data (stats, fixed starting abilities — D-54, `recommended_for` tree paths, `stat_growth_order` for §10), joined-at flags, and ChoiceMemory-facing ids (Chapter 5). Seed: `examples/party/companion_roster.json` — the five-entry roster in exactly this schema (the Captain plus the four companions, `joined_at: false` until story flags fire).
- **Swap rules (D-60):** swaps happen out of combat via the party menu; an in-combat swap intent is rejected with reason `IN_COMBAT`. Benching clears the actor's action queue; **armed states and battery persist** (armed weaponskills survive benching and combat exit — Chapter 3 §2's save contract persists armed state, and combat end never disarms; r22: "cooldowns" deleted — there is no cooldown system, F-28). Bench members keep earning `floor(0.8 × award)` XP (FB-PROG-03).
- All membership mutations emit `party_changed{active, bench, swapped_out, swapped_in, reason}`; composition, leader, and every per-companion flag persist in saves (Chapter 13).

The bench is where companions still grow (XP share) and where `recommended_for` markings wait to matter — swapping someone in mid-run is how the player tries a recommended build without committing to it.

## 3. The control model: one leader (D-57)

**Exactly one party member is directly controlled — the leader.** The other two actives are AI-directed companions (KotOR model, reaffirmed by Chapter 1 §4: "companions are AI unless directly commanded"). The leader has no stance (Chapter 2 §7) — stance is the AI's steering wheel, and the leader is steered by the player.

**Leader switch** (Tab / D-pad up, FB-INP-04; hostile cycling is Q/E — FB-INP-14, Chapter 2 §9; R21 citation fix: the leader-only transition rule is Chapter 8 §4's, cited here once for the reader): the switch is presentation-cheap and sim-explicit — control, camera focus, and intent routing move to the new leader *between ticks*; stances, queued intents, selected targets, and everything each actor owns **persist unchanged**. Switching is disallowed onto a downed member (`intent_rejected{TARGET_INVALID}` presentation-side). Every switch emits `leader_switched{from, to, auto: false}`.

**Downed-leader handoff**: the moment the leader enters DOWNED (Chapter 2 §5), leadership auto-switches to the living member with the **highest current VP**, tiebreak party order — deterministic, no dice, no player input required. The player can switch onward manually at any time. The handoff emits `leader_switched{from, to, auto: true}`. Design note: this is the KotOR lifeline — losing the controlled character never seizes the game, and auto-switch picks the *sturdiest* survivor, not the loudest.

## 4. Solo mode (D-58)

Solo mode (V / D-pad down, FB-INP-05) is **follow-off, and nothing else** (D-58 rev 2): toggling it releases companions from the follow formation — they pin in place and stop following. It never touches combat AI: a companion in a fight plays out their stance and BT exactly as §6 and Chapter 2 §7 define, solo mode on or off. The toggle is accepted **any time, mid-combat included**; re-toggling re-anchors the formation (§8) on the current leader — immediately out of combat, at combat end if toggled mid-fight (following is suspended during combat anyway, §8).

- Out of combat, pinned companions simply idle — there is no combat AI to suppress outside combat; their first act on `PERCEPTION` entry is to fight per stance.
- **Combat entry around pinned companions follows Chapter 2 §2 exactly**: a `PLAYER_ATTACK` or `SCRIPT` entry makes the leader (and any companion the hostiles perceive) a participant — pinned companions out of perception simply aren't in the fight; a `PERCEPTION` entry pulls in exactly who perceived whom. Pinned companions that later come under perception join mid-combat like reinforcements (initiative rolled on join, Chapter 2 §3) and fight per stance with solo mode still on.
- Solo mode is the scouting tool: send one character ahead past a hazard, leave the medic out of the grenade's postcode (friendly fire is ON, D-40).
- Emits `solo_mode_toggled{on}`; state persists in saves.

## 5. The AI stack: LimboAI on the tick machine (D-03, D-59)

LimboAI behavior trees run **inside the simulation layer** (Chapter 1 §2 — no presentation imports; enforced by the arch test extended in AC-4.12) and run once per simulation tick, **at phase 4** (Chapter 1 §4), on the perception snapshot folded at phase 3 — every AI reads the same consistent world. One behavior tree per non-player combatant per combat context. **Ticking discipline (D-03 rev 2, r22 — F-23):** every `BTPlayer` runs with **`update_mode = MANUAL`** — the phase-4 driver calls `update(delta)` exactly once per tick per active tree (the engine default is PHYSICS, i.e. once per *physics frame* — silently wrong for a tick-quantized sim; the property is asserted in CI). `active = false` suspends a tree without teardown (frozen-clock Dialog/Cutscene stand-down); `restart()` re-plans without clearing the blackboard. One behavior tree per non-player combatant per combat context:

- **Companions** run the default policy tree (§6) unless creature data names a custom tree (content can ship per-companion variants; the default is a complete, shippable baseline).
- **Enemies** run authored trees (Chapter 8) on the *same* machinery — same task vocabulary, same blackboard contract, same determinism rules. There is no second AI system.
- **Blackboard contract**: the BT reads a read-only view (stance, queue occupancy, perception snapshot, threat tables, ranges against FB constants, battery/arming state, inventory's support-item condition table) and writes exactly one thing — **intents** (empty-slot claims and movement claims) through the same IntentBus the player uses. The AI is the fifth intent emitter (D-11/D-22's list, extended).
- **Cadence and precedence are phase-structural** (§7): player intents ingest at phase 2, AI ticks at phase 4, arbitration resolves at phase 5 — so a player command always *precedes* the AI's view of the world, and the BT's first job each tick is to notice what the player already claimed.
- **Determinism (Chapter 1 §6, binding on BT code)**: no wall-clock anywhere; any randomization draws from `stream(actor_id, "ai")`; iteration in stable order (initiative, then actor ID); LimboAI's own unseeded randomness utilities are banned in sim-linked tasks (lint rule alongside the existing ones). Identical seed + identical intent script ⇒ byte-identical event stream *including* AI-issued claims.

## 6. The default companion behavior tree — the four-policy tree (D-147, r22)

The default tree implements Chapter 2 §7's four policies — it is the phase-4 machinery behind "empty slots default per stance." One parameterized tree; the companion's stance selects the branch (LimboAI priority selector — first branch that acts wins the tick):

```
CompanionDefaultBT                      # examples/ai/ — task seeds ship with the spec
└─ PrioritySelector
   1. PlayerOwnsThisTick   (condition)  # queue non-empty OR an intent already claimed this tick
        → SUCCESS (yield — the player commanded; fill nothing)          # D-59
   2. CombatActive?        (condition)  # else → exploration follow BT (§8) / idle
   3. SupportLeg           (sequence)   # stance == SUPPORT
        → FindSupportAction (action)    # qualifying support battery ability (gate: FULL, valid
                                        #   target) or ARMED support weaponskill; else a support
                                        #   item whose family condition holds (Ch7 §6's table:
                                        #   medical → ally < FB-CBT-30, stim → unbuffed ally,
                                        #   revival → DOWNED ally) — neediest target first
        → ClaimAction      (action)     # claim the empty slot with that intent
        # no qualifying support action → fall through to the attack legs (the policy's
        # "only attack if no qualifying support action is available")
   4. GrenadierLeg         (sequence)   # stance == GRENADIER
        → GrenadesLeft?    (condition)  # grenade stack count > 0 (else → RangedLeg — "until empty,
                                        #   otherwise default to ranged")
        → PickGrenadeTarget (action)    # hostile maximizing enemies-in-radius with ZERO allies in
                                        #   the blast radius (never a cluster an ally stands in);
        → ClaimAction      (action)     # item-use attack intent carrying one grenade
   5. RangedLeg            (sequence)   # stance == RANGED (or GRENADIER's empty-stack fallback)
        → PickTarget       (action)     # player's target if within weapon range + LOS, else
                                        #   nearest hostile in range; none → hold fire (no claim)
        → MaintainBand     (action)     # plant feet; hold ~8 m band (FB-CBT-28); back off if closed on
        → ClaimAction      (action)     # claim empty slot: synthetic basic attack (D-53) with the
                                        #   equipped ranged weapon
   6. MeleeLeg             (sequence)   # stance == MELEE (or no ranged weapon exists)
        → PickTarget       (action)     # the player's target (no player target → highest threat)
        → CloseToEngage    (action)     # approach until within FB-CBT-12
        → UseIfArmed       (action)     # claim an ARMED *melee* weaponskill if any — D-147's
                                        #   "use melee abilities whenever they arm"
        → ClaimAction      (action)     # else the synthetic basic attack, equipped weapon
```

Task seeds (the engine's re-derived set, r22 citation fix): `examples/ai/bt_pick_target.gd`, `examples/ai/bt_claim_empty_slot.gd`, `examples/ai/bt_follow_leader.gd` — the task-vocabulary reference; the four policy legs are Phase D engine work against these. Three properties worth stating as spec:

- **Claims, never queues**: every leg claims the *empty action slot for this tick's arbitration* (phase 5); it does not append to the 4-slot player queue and vanishes if the player claims the slot first (§7). The synthetic basic resolves via D-53; the BT cannot inflate action economy or grant extra slots.
- **Auto-use is policy-scoped (D-147 — supersedes D-24/D-39/D-59's capability ban, r22):** a leg may claim *only the ability/item families its policy names* — MELEE: armed melee weaponskills + the basic; RANGED: the basic; GRENADIER: grenade item-use (+ ranged basic when empty); SUPPORT: support-tagged battery abilities, armed support weaponskills, and condition-qualifying support items (+ the basic as last resort). A leg that reaches outside its whitelist is a lint failure (AC-4.5). The player's queue always outranks the policy (branch 1).
- **No auto-revive beyond the policy**: SUPPORT's revival items fire on their family condition (a DOWNED ally) — that *is* the policy; nothing auto-revives outside SUPPORT, and no leg ever touches another actor's queue.

## 7. Precedence & arbitration (D-59)

Who wins when player and AI want the same actor in the same tick? The phase machine already answers it; this section is the contract, stated once:

1. **Phase 2 — player intents ingest** (buffered from the live tick and from pause): queued intents become validated slot claims. Paused-issued commands flush here (Chapter 1 §4).
2. **Phase 4 — the BT ticks** and sees queue occupancy and already-claimed slots; `PlayerOwnsThisTick` yields to any player claim. Empty slots get stance-default claims.
3. **Phase 5 — arbitration** resolves each combatant's claimed slot once, in initiative order; a granted action (Chapter 3 §7) resolves at the actor's next arbitration opportunity as an *extra* (FB-CBT-29), never displacing either the player's or the AI's claim.

Consequences, made explicit: the player's queue is authoritative for *future* ticks (it's a standing order) and the BT's silence respects it — a companion with `[Heal, Basic, Basic, Basic]` queued fights the player's fight until the queue drains; a companion with an empty queue fights their stance's fight. Mid-tick races cannot occur (claims happen in phases, never concurrently). And because the BT yields rather than overrides, **there is no "AI overwrote my command" bug class** — the failure mode this design cannot have (AC-4.5).

## 8. Follow steering & formation (FB-MOV-05/09/10/11)

Out of combat, the two non-leaders follow the leader in a **trail formation**: follower *i*'s anchor = leader position − leader forward × follow distance (FB-MOV-05, 5.0 m) + lateral offset (FB-MOV-11, +1.2 m left-trail for follower 1, −1.2 m right-trail for follower 2). **Following is continuous (r22, F-10 — reone's model: the follow target re-aims every physics step, `followleader.cpp:32-34`, path kept ~1 s):** anchors recompute per tick, but each follower's nav target tracks the leader's live position every physics step through the D-150 movement layer — no follower waits a 3 s tick to notice the leader turned a corner. Each follower paths via NavigationAgent3D (Godot-native, D-151) with **RVO avoidance disabled** — avoidance's neighbor sampling is physics-frame-order-sensitive and would break the replay envelope (declared deviation, research §2; the rubber-band and pass-through rules below cover the congestion avoidance would have) — and **party-internal collision disabled** — companions pass through each other, the KotOR solution to corridor congestion.

- **Rubber-band catch-up (FB-MOV-09/10)**: a follower farther than 12 m from its anchor teleports behind the leader (out of camera, standard party-game catch-up) and emits `follow_teleported{actor}`. A follower making no nav progress for **1.5 s** repaths (FB-MOV-10, r22: was "3 ticks" = 9 s, an eternity the reference never approaches — reone re-plans continuously and keeps paths ~1 s); persistent no-progress past 3 s teleports. Cheap, invisible, and it kills the straggler-forever failure mode without pathfinding heroics.
- **Leader switch re-anchors instantly** (§3): the formation re-computes on the new leader at the next tick; the old leader becomes follower 1.
- **Followers never**: trigger area transitions (leader-only — transitions wait for the leader's position, Chapter 9), interact with world prompts (Chapter 10 routes interaction to the leader), or start dialogue (Chapter 5 stages conversations from the party service). They *do* trigger perception-based combat entry if hostiles see *them* (§4).
- **Combat suspends following**: on `combat_started`, stance movement (§6) replaces formation following; on `combat_ended`, the formation re-anchors on the leader. Solo mode pins persist through both (§4). The **zone-transition gather** during combat (D-149) is this system's one combat-time job: companions auto-follow the leader to the transition radius so the party-gathered gate can open.

## 9. Bench, swap & roster flow (D-60)

The swap flow is a party-menu interaction (Chapter 9 renders it): pick active → pick bench → confirm. Sim-side it is one atomic mutation: `party_changed` with both ids, queue clear on the benched actor, persistence of everything else (§2). Companions **join** the roster via story flags (Chapter 5's ChoiceMemory watches → `companion_joined{companion}`); joining grants their fixed stat array and starting abilities (D-54) at their authored arrival level, with XP owed to date computed from the level formula (Chapter 3 §2) — no catch-up grind, no over-level arrival. A joined companion enters benched; the player swaps them in at the next out-of-combat moment.

Downed companions can be swapped out post-combat normally (auto-revive at VICTORY already fired, Chapter 2 §5); during combat nobody moves benches (D-60).

## 10. Companion growth: auto-level (D-56, FB-PROG-09)

Companions earn XP at 80% while benched or active (Chapter 3 §2) — and unlike the Captain, they accumulate **pending picks** the player may never want to micro-manage. Auto-level (per companion, **default OFF**, FB-PROG-09 — opt-in convenience, D-56 rev 2):

- **Ability picks** auto-spend along the companion's `recommended_for` path: deepest-eligible recommended node first (row gates evaluated normally, D-48); if no recommended node is eligible, the *shallowest* eligible node in the signature tree defers — auto-level **banks** the pick rather than spending off-path (the player can always spend manually later; banking is visible in the level-up UI, Chapter 9).
- **Stat points** (levels 4/8/12/16/20) auto-spend along the creature-data `stat_growth_order` list, first stat below the growth ceiling.
- Auto-level spends **through the same `spend_pick` valve** as the player (INV-01, AC-3.13) — there is no second mutation path; events emit as normal, tagged `source: AUTO_LEVEL`. The Captain is always manual (the Captain *is* the player's build).
- Toggle any time via the character sheet; disabling leaves pending picks banked for manual spend.

Toggled on, this is the KotOR "companions just handle it" feel with one improvement: the recommendation is *visible* (the chain inspector and tree UI mark `recommended_for` nodes, Chapter 3 §3/§8), so auto-level is auditable, not opaque. Off by default, the mode respects the opposite instinct: a companion's build is the player's to shape, and the game never spends a pick uninvited.

## 11. Event catalog additions (extends Chapters 1–3)

`party_changed{active, bench, swapped_out, swapped_in, reason: SWAP | JOIN | STORY}` · `leader_switched{from, to, auto}` · `solo_mode_toggled{on}` · `companion_joined{companion, level}` · `companion_auto_level{actor, enabled}` · `follow_teleported{actor}`. Plus the auto-level tags on Chapter 3's `pick_spent`/`stat_raised` (`source: AUTO_LEVEL`). Every payload is narratable (D-21/D-29) — "Leadership passed to the Commissar" and "The Witch has caught up" are one-liners the TTS layer gets for free.

## 12. Acceptance criteria (headless, gdUnit4 — the chapter's definition of done)

- **AC-4.1** Party invariants: exactly one leader at all times; active size ≤ 3 (FB-CBT-10); intents route to the controlled actor only; membership mutations all emit `party_changed` and round-trip in saves.
- **AC-4.2** Leader switch: control/camera/intent-routing move between ticks; stances, queues, and selected targets persist byte-identically; switch onto a downed member rejected.
- **AC-4.3** Downed-leader handoff: auto-switch to highest-current-VP living member, party-order tiebreak, `leader_switched{auto: true}`; deterministic across 1000 seeded runs.
- **AC-4.4** Solo mode: toggled followers stop following (out of combat they idle — no auto-actions over 100 ticks, nothing to act on); `PERCEPTION` entry excludes non-perceived pinned companions; a pinned companion under later perception joins mid-combat with a fresh initiative roll **and fights per stance with solo mode still on**; the toggle is accepted mid-combat (no `intent_rejected{IN_COMBAT}` on the solo channel); toggling off mid-combat re-anchors the formation only at combat end.
- **AC-4.5** BT authority (property test, 1000-tick fuzz with randomized player intents): queue contents are always exactly player-authored; a BT-claimed slot carries only ability/item families inside its **policy whitelist** (MELEE: melee weaponskills + basic; RANGED: basic; GRENADIER: grenades + basic; SUPPORT: support abilities/items + basic) — a leg reaching outside its whitelist is a lint failure, and no BT claim ever displaces a player intent.
- **AC-4.6** Policy parity: the default tree reproduces AC-2.7's four policies — MELEE closes with the player's target and claims an armed melee weaponskill the tick it arms; RANGED holds the 8 m band and never chases; GRENADIER empties the stack then runs RANGED behavior; SUPPORT heals an ally below FB-CBT-30 and only basics when nothing qualifies.
- **AC-4.7** AI determinism: identical seed + intent script + trees ⇒ byte-identical event streams including AI claims; no wall-clock or unseeded randomness in `src/sim/ai/` (lint, extends Chapter 1 §6 rules); **every BTPlayer asserts `update_mode == MANUAL` at setup** (F-23).
- **AC-4.8** Follow: scripted leader spline walk — follower distance to anchor stays ≤ 2 × follow distance (FB-MOV-05) for ≥ 95% of ticks; **nav targets re-aim within one physics step of a leader course change** (continuous following, F-10); leader switch re-anchors within 1 tick; followers never trigger transitions or interactions (mocked probes assert no intents from followers on those channels).
- **AC-4.9** Rubber-band: follower pushed > 12 m from anchor teleports behind leader (`follow_teleported`); 1.5 s no-progress ⇒ repath; 3 s ⇒ teleport.
- **AC-4.10** Swap: out-of-combat swap is atomic (`party_changed`, queue cleared on the benched actor, armed states and battery identical before/after); in-combat swap rejected with `IN_COMBAT`; bench XP share per AC-3.3 continues unbroken across swaps.
- **AC-4.11** Auto-level: pending ability picks spend along `recommended_for` (deepest eligible first), banked when none eligible; stat points follow `stat_growth_order`; all spends flow through `spend_pick` tagged `source: AUTO_LEVEL`; toggle off banks pending picks; the Captain has no auto-level path (API absence asserted).
- **AC-4.12** Valve: `src/sim/ai/**` (LimboAI tasks included) imports nothing from presentation (arch test extending AC-1.10); AI writes are intents only.
- **AC-4.13** Save/restore: composition, leader, stances, solo mode, auto-level flags, and pending-banked picks round-trip identically; the save contains **no BT-internal state** — trees re-derive from world state on load (asserted by save-diff: two saves taken one tick apart with identical world state differ in no AI fields).

## 13. Handoff to Chapter 5 (dialogue & cinematics)

Chapter 5 receives: the party service (who is present — staged conversations address the active trio), the leader as default speaker with presence-driven companion interjections (barks), `companion_joined` as a story-flag consumer, and the freeze semantics of Dialog state (Chapter 1 §7 — AI and following stand down while `SimClock` is frozen). Chapter 8 receives the BT machinery for enemy trees; Chapter 9 receives the party bar, switch, stance, and swap-surface rendering contracts; Chapter 12 receives party placement for staging cutscenes; Chapter 13 receives the save fields enumerated in AC-4.13.

## 14. Revision history

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-11-22 | Initial chapter. Party service & swap rules, one-leader control model with downed handoff, solo mode, LimboAI stack on the phase machine, default companion BT with task seeds, precedence contract, follow steering & formation with rubber-band catch-up, companion auto-level, 6 new events, 13 acceptance criteria. |
| 2 | 2026-11-22 | **User overrides (R8):** solo mode re-scoped to *follow-off only* — toggleable any time including mid-combat, never suppresses combat AI (D-58 rev 2; §4 and AC-4.4 rewritten, the in-combat lock removed); auto-level default flipped ON → OFF (D-56 rev 2, FB-PROG-09); hostile-cycling cross-reference updated to Q/E (D-61, FB-INP-14). |
| 3 | 2026-11-22 | **R20 consistency pass:** "exactly 3" → **ceiling 3** (D-28 rev 2) — the cold open runs solo and the party grows to at most 3 by recruitment; §2 gains the roster **seed** (`examples/party/companion_roster.json`), the schema's executable instance. |
| 4 | 2026-11-23 | **Solidarity Engine Phase 0 (R21):** §3 leader-switch citation clarified (Ch8 §4 owns the transition rule). |
| 5 | 2026-11-24 | **r22 (D-147/D-03 rev 2/D-150):** §5 LimboAI **`update_mode = MANUAL`** — one `update(delta)` per tick from phase 4, asserted in CI (F-23); §6 the default tree rewritten as the **four-policy tree** (SupportLeg/GrenadierLeg/RangedLeg/MeleeLeg with per-policy family whitelists — D-147; auto-use is policy-scoped, superseding D-24/D-39's capability ban); §8 following is **continuous** (re-aim every physics step, reone's model — F-10), RVO avoidance disabled (D-151 determinism), stuck window 1.5 s (FB-MOV-10), the zone-transition gather named; §2's 'cooldowns' deleted (F-28); seed citations point at the engine's actual `examples/ai/` set; AC-4.5/4.6/4.7/4.8/4.9 updated. |
