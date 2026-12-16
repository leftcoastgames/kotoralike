# Spec Chapter 10 — Interaction & Accessibility

**Status:** authoritative (rev 2) · **Depends on:** `DECISIONS.md` (D-04, D-11…D-13, D-21…D-23, D-29, D-33/34, D-38, D-45, D-53…D-57, D-62…D-67, D-70…D-78, D-79…D-96 with D-90/91/92 rev 2), `00-feel-bible.md` (FB-CLK-08/09, FB-CBT-04/25, FB-INP-08/10/12/13, FB-INT-01/02/05/06/07, FB-UI-05), Chapter 1 (§2 valve, §4 phase machine, §6 determinism, §7 states, §8 event catalog), Chapter 2 (§2 entry reasons, §4 the check pipeline, §8 AoE & mines, §9 targeting), Chapter 4 (§3 leader model, §4 solo mode), Chapter 5 (§7 watch grammar, §8 gates, §10 presentation contract), Chapter 7 (§2 intents, §11 containers, §12 licenses & printing), Chapter 8 (§3 instance list, §4 transitions, §6 world diff, §7 perception) · **Consumers:** Chapters 11, 12, 13, 14, 15, 16

## 1. Scope

This chapter delivers the two surfaces the player touches the world through. **Interaction:** the Interactable contract, prompts and discovery, environment gates (pure stat thresholds — **dice live in combat only**, D-90 rev 2), locks/bashing/mine recovery, station service gates, and routing into dialogue, cutscenes, and combat. **Accessibility:** the narration contract over the whole event catalog, the settings profile, remap, and the voice annex. What is not here: widget rendering (Chapter 9 draws the prompt and panels; this chapter owns their data and rules), camera framing of interactions (Chapter 11), cutscene staging (Chapter 12), serialization (Chapter 13 — this chapter defines the fields), interaction animations (Chapter 14), prompt/TTS audio content (Chapter 15), and authoring workflow (Chapter 16 — the lints defined here are its acceptance surface).

Design intent in three sentences: **the whole interaction surface is read, not rolled** — dice live in combat only; the world answers to your sheet, not your luck, and what your sheet cannot open, force can (at a price). **Interaction is the leader's hands** — exactly one character touches the world (KotOR discipline), so who leads decides which doors the party opens cleanly. **Accessibility is machinery, not a menu bolted on late** — the event stream *is* the narration script, every catalog event must speak, and CI enforces it (D-21 set the policy; this chapter builds the enforcement).

## 2. Position in the machine: InteractionService on the event bus

`InteractionService` (`src/sim/world/`) owns the per-area interactable registry, the discovery sweep, and gate/bash resolution. It obeys Chapter 1's valve: `interact{leader, target}` arrives at phase 2 (intent ingest) and is validated for leadership, range, object state — and gate thresholds, which are pure sheet reads evaluated with the intent (D-90 rev 2: gates have no resolution pass; like dialogue availability, they are a query). Gate effects and bashes land at phases 5–6 as actions, flowing through the same watch-grammar evaluator triggers use (D-81: one effects grammar in the engine). The **discovery sweep rides the per-physics-step perception sweep** (Chapter 1 §6.1 — r22/D-150: proximity + facing against unconcealed objects, passive thresholds against concealed ones (§4), folding into the next tick's flush with `discovered{object}`). In combat, `interact` and bash become queue actions at FB-CBT-04's item-use rescale (1500 ms) — opening a door mid-fight is a commitment, not a pause button. Stealth (FB-INP-10) never blocks interaction, but noise pings (§7) pull perception both directions (Chapter 8 §7) and resolve the stealth contest (**D-148's formula, Chapter 2 §4.6** — r22: the r20 text cited D-34's since-superseded contest row) against hearing observers.

## 3. The Interactable contract (D-88)

Every interactive object in an area's instance list (Chapter 8 §3) carries the same data component — `examples/interaction/interactable.gd` is the seed:

| Field | Notes |
|---|---|
| `kind` | DOOR · CONTAINER · PLACEABLE · TERMINAL · STATION · NPC · TRANSITION · MINE |
| `usepoint` | {position, facing} — where the leader stands and looks; transitions place per Chapter 8 §4 |
| `prompt_key` | TLK (D-63): the verb, not the object name ("Open", "Slice", "Print", "Talk") |
| `lock` → WorldGate | optional (§5) — doors, containers, terminals, mines |
| `service_gate` → WorldGate | optional station enable (§8) |
| `effects` | watch-grammar rules (Chapter 5 §7) keyed on interaction outcomes |
| `concealed` | {threshold, pair} — passive spot (§4); absent = discoverable by proximity |
| `flags` | `bashable`, `once`, `transition: {linked_to}` (Chapter 8 §4) |

There are no per-type systems: a terminal is an interactable whose effects route `start_dialogue` (the terminal skin, Chapter 9 §11); a TRANSITION is an interactable whose effect is Chapter 8 §4's contract; an NPC is an interactable whose effect is `start_dialogue` (Chapter 5). An interaction the grammar cannot express does not exist in v1, and the lint says so — D-81's rule, applied to the last system that might have grown a second one.

## 4. Prompts, discovery & the leader rule (D-89)

**Only the leader interacts** (Chapter 4 §3's control model; KotOR's discipline — companions never use world objects). `interact` from a non-leader is `intent_rejected{NOT_LEADER}`; a leader switch (Tab, FB-INP-04) moves interaction eligibility between ticks — "walk the Doctor to the terminal" is deliberate play, not a party-max function. World gates read the leader's **bought** stats (D-75 rev 2 — gear shifts combat odds, never identity); an authored gate may widen to `pool: PARTY` (best stat among present actives — the lean-over-your-shoulder assist; solo mode, Chapter 4 §4, narrows it back to the leader; benched actives never contribute). The lint warns when content defaults to PARTY: broad pools erase the leader choice the rule exists to create.

**Prompts** are a read-only projection, not state: the nearest eligible interactable within FB-INT-01 (3.0 m target, M-11 pending) and the ±60° facing cone (FB-INT-06), fading in over FB-INT-02; prompt code performs zero sim writes (Chapter 9 §3's focus/tooltip standards render it — hover == focus == tooltip, and prompts are TTS-read on change, D-21). **Discovery** is a sim fact: the phase-3 sweep emits `discovered{object, kind}` exactly once per object — unconcealed by proximity, concealed by passive threshold (best of the concealed pair ≥ threshold: a pure sheet read, never dice — and since D-90 rev 2, the uniform rule of this whole surface, §5). Discovered objects persist in the area diff (§11) and feed Chapter 9 §7's map dots: the same event, one datasource, two views that cannot disagree.

## 5. Environment gates: the sheet, not the dice (D-90 rev 2, D-91 rev 2)

Chapter 5 §15 pointed here for the world's dice — **rev 2 closes that door: there are none. Dice live in combat only** (outside combat, the randomness anywhere is D-90 rev 3's complete enumeration — loot draws, bash breakage, and medical heal rolls (`item_heal`), all stream-drawn loot-or-item moments, never checks). An environment gate is dialogue's D-65 discipline pointed at the world: a pure threshold on the bought sheet — pass iff best of the declared pair ≥ threshold. No roll, no stream draw, no DC, nothing to log: gate availability is derivable from any save exactly like dialogue availability, and recomputes at every prompt (stats move only at level-up, D-47).

```gdscript
# mirrors examples/dialogue/dialogue_gate.gd — the same discipline, world-side
static func passes(sheet: Dictionary, gate: WorldGate) -> bool:
    return maxi(sheet[gate.stat_pair[0]], sheet[gate.stat_pair[1]]) >= gate.threshold
    # bought stats (D-75 rev 2); PARTY gates widen to best-of-present-actives first (D-89);
    # at-or-above, never dice — and never gear: effective stats are combat-only
```

**Worked example — the sealed bulkhead** (canonical; seeded as `bulkhead_door.tres`): pair [Spatial, Logical], threshold 14 — on Chapter 5 §8's authoring bands, a creation specialist or mid-game growth. A leader with Spatial 14 / Logical 12 passes on Spatial; Spatial 12 / Logical 13 does not — *today*: the +1 growth picks (levels 4/8/12/16/20) re-open it later, so a locked optional armory is a reason to come back at level 8, not a wall. The prompt shows the requirement, not odds ("Spatial or Logical 14 — locked"), exactly like Chapter 9's locked-gate display — D-72's honesty rule, world-side.

**Nothing to re-roll** (D-91 rev 2): retries do not exist because there is nothing to retry — rev 1's tick-cost attempt economy is deleted along with the dice (FB-INT-03/04 removed from the feel bible). What survives is the invariant, **scoped**: **fail-forward holds for required paths only** — the lint walks the critical-path graph and requires an alternative route (another door, a gate a different leader meets, a story path) behind every lock on a required path. **Optional content is exempt and may hard-gate with no alternative** — side rooms, optional environmental chests, secrets: identity stays bought, and leaning a stat earns rooms other builds never see. Bashing (§7) is the force-valve on containers, but it pays in broken loot and noise — the threshold earns the *clean* open.

Traps, rev 2 note: with tier effects gone, a trapped container is not a "fail result" — traps are open-triggered effects on the interactable (any opening method fires them), authored like any other watch.

## 6. The skill correspondence (D-93)

There is no skill subsystem: gates declare stat pairs, and the authoring convention that replaces KotOR's eight skills (the symmetry the plan spotted) is a table, not code:

| KotOR skill | Our convention | Typical use |
|---|---|---|
| Security | [Spatial, Logical] | locks on doors and containers (§7) |
| Computer Use | [Logical] | terminals, restricted systems |
| Repair | [Logical, Intrapersonal] | station `service_gate`s, disabled machinery |
| Demolitions | [Spatial, Logical] | mine recovery (§7) |
| Treat Injury | [Natural, Intrapersonal] | field-medicine gates on wounded NPCs |
| Awareness | [Natural, Spatial] | concealed-object thresholds (§4), spot tells |
| Stealth | mover Spatial vs observer Natural | already engine (D-34); interaction never breaks it silently |
| Persuade | Interpersonal | already thresholds (D-65) — as is everything, since D-90 rev 2 |

Two rows are already engine behavior (Stealth, Persuade); the other six are authoring defaults over one gate pipeline. Pairs are data, so a chapter can sharpen its Computer Use to [Logical, Linguistic] without an engine change — the table is convention, tunable per content (D-93's `default` status).

## 7. Locks, bashing & mines (D-92 rev 2)

**Locks** are WorldGates (§5) on doors, containers, and terminals — the prompt shows the requirement; meeting it opens cleanly and quietly. **Bashing is instant success**: the bash intent opens any `bashable` object — no roll, always. The price is KotOR 2's, and *only* that mechanic: **random items break in the bash itself** — every `bash_breaks: true` item in the container breaks at the default chance (FB-INT-07, 0.50; per-item override), drawn once from `stream(container, "bash")` and persisted with the container state. Key items (`droppable: false`, Chapter 7 §11) never break — quest integrity outranks physics. We do **not** adopt KotOR 2's loot tables: contents stay authored exactly as Chapter 7 §11 defines them. Bash stays **loud** — the FB-INT-05 ping (12.0 m, both directions, Chapter 8 §7) is retained from rev 1, and with instant success, noise plus breakage is force's entire price: the threshold earns the intact, quiet open; force wakes the room and the shards. In combat a bash is a queue action (FB-CBT-04). Bash grants no XP (objects are not creatures — D-38's spirit) and writes `unlocked{method: BASH}` to the diff. It is the universal force-valve: wherever a container is bashable, no stat is a hard wall — the gate is how you keep the loot.

**Mines** (D-77 items, Chapter 2 §8 contests, D-92 rev 3): a placed mine is an interactable whose disarm is a WorldGate ([Spatial, Logical], threshold from item data). Meet it → the mine disarms into inventory (re-placeable). Below it → the mine cannot be disarmed (prompt shows the requirement): route around it, or trigger it deliberately by walking into its radius — proximity detonation runs the Chapter 2 §8 pipeline (friendly fire applies, FB-CBT-25). **Placed mines are not valid attack targets** (D-92 rev 3): the targeting contract (Chapter 2 §9) excludes them, so there is no attack-a-mine path; remote detonation at a distance is future *ability* design space (O-09), not v1 engine behavior. Noise resolves stealth as ever: any ping on a stealthed leader runs the D-34 contest against hearing observers.

## 8. Stations: printers & benches (D-94)

Printers, crafting benches, and upgrade benches (D-76/D-78 rev 2) are STATION interactables. A station may carry a `service_gate` (the Repair row): a dead printer stays dark until someone whose sheet meets it fixes it — the pass writes `station_enabled` to the diff, once, permanently (the world remembers; restore is idempotent). Inside, **nothing gates and nothing rolls**: `print` checks a held license (never consumed — D-76 rev 2) against the item's `stack_cap`; `craft` pays materials; `affix_upgrade` stacks onto the host item — all Chapter 7 intents, previewed by Chapter 9 §9, which consumes this chapter's definitions exactly. The line D-94 draws: **gates guard access to stations, never the transactions inside.** Licenses enter the world as authored rewards — and the gate-locked container is their natural home: the license sits inside the thing a specialist build could open, which is the check-gated reward system the plan named. The license economy's scarcity is authored discovery, never currency.

## 9. Terminals, NPCs & routing effects

Gate-pass effects and interactable `effects` share the Chapter 5 §7 vocabulary, including the three routing effects triggers use (D-81): `start_dialogue` — an NPC interactable, or a terminal whose admin flag a gate-pass effect set (the dialogue's conditions then read the flag and offer nodes the slow path never sees); `start_cutscene` — Chapter 12 owns the stage from the handoff; `force_combat` — the trapped-container ambush (open-triggered effects, entry reason SCRIPT, D-67). TRANSITION interactables hand off to Chapter 8 §4's contract wholesale: interaction is the front door; loading, diff application, and the enter-once discipline are already specified there and are not restated here.

## 10. Events & intents (catalog additions)

Intents: `interact{leader, target}` (phase 2; FB-INP-08's key/button is the emitter). *(R21: `object_unlocked{object, method}`'s `method` enum is `KEY \| GATE | BASH` — the KEY method is a watch/routing-effect unlock (`unlock_content`, Ch5 §7), GATE is a WorldGate threshold pass, BASH is a breakage; no spec chapter previously named it.)* Events — all narratable (§12): `discovered{object, kind}` · `object_unlocked{object, method: GATE | BASH | KEY}` · `object_opened{object}` (contents are Chapter 7 §11's) · `contents_broken{object, items[]}` · `mine_recovered{mine, item}` · `mine_detonated{mine, hits}` (Chapter 2 §8's `aoe_resolved` shape) · `station_enabled{station}`. Gate passes and refusals need no event of their own — availability is derivable (like dialogue), the effects speak, and refusals arrive as `intent_rejected` with reason codes `NOT_LEADER`, `OUT_OF_RANGE`, `ALREADY_OPEN`, `STAT_TOO_LOW`, `SERVICE_GATE`. Prompt visibility is presentation-local (a position/facing query, not an event) — the sim event is discovery, not "a prompt appeared".

## 11. Determinism & save fields

No world-check stream exists (rev 2) — gate availability is derivable from any save (sheet + data), like dialogue. Two draws live in the interaction family, both stream-disciplined: loot (Chapter 7 §11) and bash breakage (`stream(container, "bash")`, drawn once on bash-open, persisted with the container state). The discovery sweep iterates instance-id order — stable by construction. The area diff (Chapter 8 §6) grows three fields this chapter defines: `discovered[]`, `unlocked{object, method}`, `stations_enabled[]`. Golden replays are byte-identical with interactions included (AC-1.14 family); a restored save re-applies the diff exactly, and Chapter 8 §4's enter-skip keeps double-fires impossible — grant idempotence (D-54 discipline) is the backstop on gate-pass rewards.

## 12. The narration contract (D-95)

The event stream is the TTS script — Chapter 1 §2's fourth consumer, now with teeth. **Every event in the combined catalog (Chapters 1, 2, 3, 4, 5, 7, 8, 10) maps to narration templates in two profiles, terse and verbose** (`object_unlocked` terse: "Door open." / verbose: "Sealed bulkhead sliced — Spatial 16, clean and quiet."). Templates are TLK-keyed with event-parameter slots (D-63 discipline); a CI lint walks the catalog and fails any event lacking both profiles — an unnarratable event is a spec violation at authoring time, not a VO problem for later (D-21's policy, enforceable at last; D-29 keeps dialogue in scope regardless of VO budget). Screen-reader mode adds prompt reads on change, intent confirmations ("Spatial or Logical 14 — locked", Chapter 9 §12), and spoken gate requirements (the locked-with-requirement line, voiced). The narration consumer performs zero sim writes (INV-01) and stages nothing — it hears exactly what the HUD hears, on the same flush.

**The narration queue policy (r22, F-19 — the speech side now has law).** One TTS voice, so utterances queue; a tick can emit dozens of events and reading them all aloud would drown the player. The consumer's queue discipline, stated:

- **Priority classes (high → low):** (1) *combat outcomes* — damage, downed, kills, refusals the player must react to; (2) *state changes* — stealth flips, arming, battery readiness, stance and target changes, discovery; (3) *telemetry* — queue mutations, follow teleports, bookkeeping. Same-class events speak in event order (the flush is ordered); a class-N+1 utterance never pre-empts a queued class-N one.
- **One utterance per tick per actor-group:** at most one line per combatant per tick (its highest-class event); coalesced when several qualify — "Two hits, nine total" not "Hit for five. Hit for four." The player's own actions always speak (the controlled actor is never coalesced away).
- **Pre-emption:** a new *class-1* event pre-empts the currently speaking class-2/3 line mid-utterance (the interruption is the priority signal); class-1 never pre-empts class-1 (queued). Dialogue lines and prompt reads bypass the queue entirely (Dialog owns the voice while it runs).
- **Suppression:** `intent_rejected` telemetry for repeats (the same reason code within one tick) collapses to one; the profile's terse mode drops class-3 by default (the accessibility default is signal-rich, not chatty).
- The policy is presentation-local (zero sim writes, INV-01) and profile-tunable; CI asserts the *classes exist for every template* (each template declares its class) — coverage without law was the r20 gap.

## 13. The settings profile (D-96)

One versioned resource (`examples/profile/settings_profile.gd` is the schema seed), persisted in saves (Chapter 13 serializes), **hot-applied — no setting waits for a restart**: input remaps per device (D-11 parity; hold-vs-toggle per binding, FB-INP-13) · TTS (enable, terse/verbose profile, rate) · subtitles (size, background opacity, speaker-color toggle; dialogue auto-advance vs press-to-continue, D-21 — **the default is reading-paced auto-advance with click-to-advance always available**, D-130 rev 2) · vision (UI scale 75–150% FB-UI-05, high-contrast theme swap, colorblind-safe palettes as data, reduced flash) · gameplay (difficulty D-23, tactical auto-pause config FB-CLK-09, command latency FB-CLK-08). Defaults ship accessible, not accessible-optional: 44 px touch minimums (FB-INP-12), every control focusable with an authored focus order (Chapter 9 §3 renders, Chapter 16 authors), narration templates complete (§12). Changing any field emits a profile event (narrated — the settings screen obeys its own contract).

## 14. Voice as the fourth emitter (D-22, v1.5 — annex)

Voice is an intent emitter, nothing more: a phrase grammar maps spoken commands onto the **existing** intent set (`interact`, `select_target`, quickbar invokes, menu opens) through the same IntentBus (INV-01) — voice creates no new intents, and no voice-only path exists (parity lint, D-11's "never forced" made structural). Offline engines only (Vosk, Apache-2.0, or whisper.cpp, MIT — D-22); the engine choice is configuration, not code. Recognition confidence below threshold emits nothing (no misfire intents); wake-word vs push-to-talk follows FB-INP-13's per-binding hold/toggle option. The annex ships at v1.5; the IntentBus shape it plugs into is final now, which is why it is specified here and not deferred into a footnote.

## 15. Acceptance criteria (headless, gdUnit4 — the chapter's definition of done)

- **AC-10.1** Contract validation: every instance flagged interactive carries the Interactable component; prompt keys resolve in TLK; gates reference valid stat pairs; effects parse in the watch grammar or the content lint rejects them.
- **AC-10.2** Leader-only: `interact` from a non-leader → `intent_rejected{NOT_LEADER}`; a leader switch between ticks moves eligibility; companion BTs never emit `interact` (D-59 boundary holds).
- **AC-10.3** Prompts are a pure query: prompt code holds zero state, performs zero sim writes (arch extends AC-1.10 to `src/presentation/prompts/`); selection is FB-INT-01 radius + FB-INT-06 cone, nearest wins, instance-id tiebreak — deterministic.
- **AC-10.4** Discovery: `discovered{object}` fires exactly once per object (unconcealed: proximity; concealed: passive threshold), persists in the diff, and the map-dot set equals the discovered set exactly (property test against Chapter 9 §7's datasource).
- **AC-10.5** Gates: availability is a pure function — best of the declared pair ≥ threshold, pool rules per D-89 — with zero stream draws (replay identity with every stream pinned proves it); property tests: effective-stat gear never changes availability (D-75 rev 2), and results are identical across reloads (derivable, like dialogue).
- **AC-10.6** No retry path exists: no attempt counter, no tick cost, no re-roll intent anywhere in the surface (rev 1's economy deleted; FB-INT-03/04 removed); re-evaluation happens exactly at stat growth (level-up).
- **AC-10.7** Fail-forward, scoped: the lint walks required paths only — every lock on a required path has an alternative route; optional content may hard-gate with none (negative test: an optional chest behind a threshold-18 gate passes the lint; the same chest on a required path fails it).
- **AC-10.8** Pool: LEADER reads the leader's sheet; PARTY takes the best stat among present actives; solo mode narrows PARTY to the leader; benched actives never contribute.
- **AC-10.9** Bashing: instant success — the bash intent opens any `bashable` object with no roll; breakage is a per-fragile-item draw from `stream(container, "bash")` (once, persisted, replay-stable); key items (`droppable: false`) never break; the noise ping pulls perception within FB-INT-05 both directions; no XP; in combat it is a queue action (FB-CBT-04).
- **AC-10.10** Mines: gate met → disarm to inventory (re-placeable); below → cannot disarm; deliberate detonation is by walking into the radius (proximity trigger runs the Chapter 2 §8 contest — radius from item data, friendly fire FB-CBT-25); placed mines are excluded from the targeting contract (no attack path exists — D-92 rev 3).
- **AC-10.11** Stations: `service_gate` pass enables once (diff-persisted, idempotent on restore); `print`/`craft`/`affix_upgrade` perform zero stream draws (replay identity with all streams pinned proves no hidden randomness); licenses inside gate-locked containers are authored contents — nothing to duplicate (D-54/D-76 discipline).
- **AC-10.12** Narration: the lint walks the combined catalog — every event resolves terse + verbose TLK templates (a probe event without templates fails CI); narration performs zero sim writes; profile flips apply mid-session.
- **AC-10.13** Settings profile: every setting hot-applies (TTS rate, subtitle size, UI scale, remap — no restart); the profile persists save/restore; remaps are per-device; defaults satisfy the D-21 baseline (44 px targets, all controls focusable).
- **AC-10.14** Voice (v1.5 gate): the phrase grammar emits only existing intents; no reachable game action is voice-only (parity property); sub-threshold confidence emits no intent; engines are offline and swappable by configuration.

## 16. Handoff

Chapter 11 receives: usepoints as camera-agnostic anchors (v1: interaction never hijacks the camera; usepoints serve AI positioning and dialogue framing). Chapter 12 receives: `start_cutscene` effects from gates and interactables. Chapter 13 receives: the settings profile schema, the three new diff fields, narration-profile selection. Chapter 14 receives: usepoint-facing interaction animations (bash, slice, repair, mine recovery). Chapter 15 receives: prompt and narration audio-cue hooks. Chapter 16 receives: interactable/gate/narration authoring — the lint set defined here (scoped fail-forward, watch-grammar-only, narration coverage, PARTY-pool warnings) is its acceptance surface.

## 17. Revision history

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-11-22 | Initial chapter. The Interactable contract (one grammar, no per-type systems), leader-only interaction with bought stats, prompts & discovery (threshold to see, dice to act), environment checks on the Chapter 2 pipeline with tier effects and tick-cost retries, the skill-correspondence table, locks/bashing/mine recovery, station service checks (no rolls inside), routing effects, event additions, narration contract with CI lint, settings profile, voice annex, 14 acceptance criteria. |
| 2 | 2026-11-22 | User overrides (R13): **D-90 rev 2** — environment gates are pure thresholds (dialogue's discipline, world-side); dice live in combat only; tier effects deleted (traps become open-triggered watches). **D-91 rev 2** — nothing to re-roll; the retry economy is deleted (FB-INT-03/04 removed); fail-forward holds for required paths only — optional content may hard-gate with no alternative. **D-92 rev 2** — bashing is instant success with KotOR 2-style random breakage (`stream(container, "bash")`, FB-INT-07; key items immune; K2 loot tables declined — loot stays authored); noise ping retained. WorldCheck → WorldGate; mine disarm is a gate. |
| 3 | 2026-11-22 | **User override (R19, D-130 rev 2):** the dialogue-advance default is explicit — reading-paced auto-advance (FB-DLG-04, bible rev 15) with click-to-advance always available; press-to-continue remains the accessibility option (D-21). §13's profile wording + seed comment updated. |
| 4 | 2026-11-22 | **R20 consistency pass:** mines are **not attack-targetable** (D-92 rev 3) — §7's "attacking a placed mine detonates it" contradicted the targeting contract and is deleted; deliberate detonation is by proximity, and remote detonation is logged as open design space (O-09); AC-10.10 updated to match. |
| 5 | 2026-11-23 | **Solidarity Engine Phase 0 (R21):** §10 `object_unlocked` method enum named (KEY/GATE/BASH). |
| 6 | 2026-11-24 | **r22:** §2 the discovery sweep rides the per-physics-step perception sweep and the noise-ping contest cites D-148 (F-30 + F-07 ripple); §12 the **narration queue policy** — priority classes, one utterance per actor-group per tick with coalescing, class-1 pre-emption, terse-mode class-3 drop (F-19); stealth events join the narrated catalog. |
