# Spec Chapter 1 — Architecture & Game Loop

**Status:** authoritative · **Depends on:** `DECISIONS.md` (D-01…D-31), `00-feel-bible.md` (all FB- constants) · **Consumers:** every later chapter

## 1. Scope

This chapter specifies the engine's skeleton: the layer architecture, the simulation clocks, the tick phase machine, the ability model (Basic / Battery / Weaponskill + arming), determinism & replay, the top-level game states, the event catalog, and the project layout. Combat *rules* (MOS math detail, targeting UI, threat) are Chapter 2; this chapter defines only the machinery they run on. Everything here is implementable headless — a design constraint, not an afterthought (see §11).

## 2. Layered architecture and the one-way valve

Five layers, strict dependency direction:

```
┌────────────────────────────────────────────────────────┐
│ PLATFORM      window, input devices, save I/O, TTS     │
├────────────────────────────────────────────────────────┤
│ PRESENTATION  HUD, menus, camera rig, animation        │
│               bridge, audio bridge, dialogue UI        │
├────────────── ▲ events ───────────────────────────────┤
│               │ (sim → presentation, one-way)          │
│ SIMULATION    tick executor, combat, abilities,        │
│               arming, effects, perception, AI          │
├────────────── ▼ intents ──────────────────────────────┤
│               │ (presentation → sim, one-way)          │
│ DATA          ability/item/stat resources, content     │
│               packs, feel constants, translations      │
├────────────────────────────────────────────────────────┤
│ PERSISTENCE   save files, replay logs, choice flags    │
└────────────────────────────────────────────────────────┘
```

**INV-01 (the one-way valve):** the simulation emits *events* upward and receives *intents* downward. Presentation never reads sim state directly, never calls sim methods, and the sim never touches nodes below it except through the intent bus. The event stream is simultaneously the HUD feed, the audio cue feed, the TTS narration feed, and the replay log — one bus, four consumers (D-21's "accessibility bus" is this same stream). The intent bus is device-agnostic: keyboard, mouse/pad, touch, and (v1.5) voice are all just intent emitters (D-11, D-22).

**Presentation-projection family (R21):** a closed set of events is emitted by presentation-only code — `bark_shown` (Chapter 5 §9) and `credit_shown` (R19's credits consumer, Chapter 16 §12) — as join-points for *other presentation* (the narration/TTS feed, the credits queue). They are projections, not sim-state transitions: no watch, trigger, gate, or save field may read them, and they are excluded from the replay hash (Chapter 1 §6). The family is closed; a new member is a spec revision to this sentence.

Enforcement is structural: sim code lives in `src/sim/` and may not `preload`/import from `src/presentation/`; a CI arch-test walks the dependency graph and fails violations. Presentation code may only observe typed event payloads.

## 3. The three clocks

| Clock | Duration | What it governs |
|---|---|---|
| **Tick** | 3.0 s (FB-CLK-01) | the atomic simulation quantum — all rules, AI decisions, resource economy |
| **Round** | 6 s = 2 ticks (FB-CLK-02/03) | the action economy — **one attack per tick** (FB-CBT-11, D-142), round-boundary effects/saves, tactical auto-pause |
| **Battery** | 18 s = 6 ticks = 3 rounds (FB-CLK-04) | the strategic resource — binary, per-actor, snap-full at combat entry |

Principles:

- **Locomotion is continuous; the sim owns the positions (D-150, r22).** The movement layer advances actors every physics step toward their nav targets; the sim's authoritative position for each actor is the tick-boundary snapshot (§6.1). Only *actions* are tick-quantized — this is KotOR's model: you move freely while rounds resolve, and your position at any attack's resolution is the tick snapshot.
- **Frame-rate territory never enters a tick:** camera, animation sampling/blending, audio, UI, particles. Physics runs at a **fixed 60 Hz step** (FB-CLK-10) and is the input/perception sampling clock, so a 30 fps phone and a 144 fps desktop run identical simulations — same physics steps, same sampled inputs, same ticks (proven by the §6.1 replay matrix; r22 closes F-01/F-24's open promise).
- **Command latency** (FB-CLK-08) is the gap between intent acceptance and the action's **sim resolution** (R21 re-scope: the visible action start is immediate — animation begins the frame the intent is accepted; only resolution waits). KotOR's pre-swing shuffle is ~1–1.5 s to half-round; the default is **0.5 tick**, `0` = modern snappy. Input itself is never tick-quantized: intents are sampled and accepted the physics step they're issued (D-150) and resolve at the arbitration stage following the latency window. Impact staging (FB-CBT-06) aligns animation contact frames to already-resolved results.

## 4. The tick phase machine

`SimClock` accumulates physics-frame delta; when the accumulator crosses FB-CLK-01 and the clock is running (§7), one tick executes. Phases run in fixed order — this ordering is a spec invariant (rationales inline):

| # | Phase | Responsibilities |
|---|---|---|
| 0 | **Bookkeeping** | battery segments +1 (or +3 out of combat; flip to FULL at 6, D-15); status-effect and arming duration counters −1 tick; out-of-combat regen; threat decay; heartbeat callbacks. *First, so decisions see fresh economy.* |
| 1 | **Removal sweep** | finalize deaths from the previous tick; loot flags; corpses stop participating. |
| 2 | **Intent ingest** | buffered intents (player, companions, AI) become validated action-slot claims. Gates run here: battery (binary — must be FULL), armed (weaponskills must be ARMED), lockouts. Rejections emit `intent_rejected` events with reason codes — feedback is immediate for presentation, no silent drops. Paused-issued commands flush here. |
| 3 | **Perception fold** | the physics-step perception sweep's accumulated discoveries (SEEN/HEARD/VANISHED/INAUDIBLE — §6.1) fold into the world snapshot: aggro lists, stealth detection results, target invalidations. Every AI reads the same consistent world; the *sweep itself* runs every physics step as an event source, decisions stay on-tick (D-150, r22 — F-30). |
| 4 | **AI step** | LimboAI BTs tick for every non-player combatant — **`update_mode = MANUAL`, exactly one `update(delta)` per tick fired from this phase** (D-03 rev 2; BTPlayer's default PHYSICS ticking is wrong for us, F-23); empty slots default per the **stance policy** (D-147's four — MELEE/RANGED/GRENADIER/SUPPORT, Chapter 2 §7). Companions are AI unless directly commanded (KotOR model). |
| 5 | **Arbitration** | in initiative order (initiative score desc, tiebreak actor ID): each combatant's claimed slot resolves. Empty slots + engaged resolve the **stance policy's default action** (every policy's attack leg ends in the basic strike; D-24's aggressive/hold vocabulary is superseded by D-147). Attack intents on out-of-range targets become approach intents (resolve when within FB-CBT-12). Rolls: 3d6 + mods vs DC → MOS (D-31). Battery abilities consume the battery at resolution. Movement claims commit nav targets. |
| 6 | **Effects pass** | new statuses apply; DoTs tick; per-round effects and saves roll on the combat's round-boundary ticks — `(tick_index − combat_start_tick) % 2 == 0`, **combat-local parity** (D-142), never global parity; **arming evaluation** runs here (§5.4) over the collected resolution events, in stable actor order. |
| 7 | **Trigger/script pass** | area triggers, quest watches, ChoiceMemory hooks evaluate against the post-resolution world. |
| 8 | **Event flush** | the tick's ordered event list publishes to presentation/TTS/audio/replay consumers. Events carry `tick_index`; consumers may stage their reveal (FB-CBT-06). |
| 9 | **Journal sync** | combat log lines stamped with tick index; HUD lerp targets set; tactical auto-pause check (FB-CLK-09) fires *between* ticks, never mid-tick. |

Ordering rationale in one line each: economy before decisions (0), deaths before spawning logic reads the roster (1), validation before commitment (2), shared world view before AI (3–4), resolution before consequences (5–6), world reactions to a settled state (7), one publish point (8–9).

## 5. Ability model

Three ability types, three acquisition *currencies* — this trichotomy is the combat design's spine (D-24):

| | Basic Attack | Battery Ability | Weaponskill |
|---|---|---|---|
| Cost | free | the full binary battery (D-14) | none — but must be ARMED |
| Gating | engaged target | battery == FULL | armed state == ARMED |
| Default behavior | the fallback of every stance policy's attack leg (D-147; the MELEE/RANGED/GRENADIER/SUPPORT policies all bottom out in the basic — Ch2 §7) | auto-used by the **SUPPORT policy** when FULL and a qualifying target exists (D-147, r22 — supersedes D-24's never-auto); never auto in the other three | auto-used when armed **if the stance policy covers its family** — MELEE uses armed melee weaponskills ("whenever they arm", D-147), SUPPORT uses armed support weaponskills, RANGED/GRENADIER only via the player's explicit queue |
| Frequency ceiling | every tick (2 per round, D-142) | ~1–2 per fight (18 s silence each) | once per arming |
| Design role | the floor; KotOR's default attack | hero moments / tempo (D-16) | the build-craft layer — "a state machine on your character" |

### 5.1 (battery, per D-14…D-17)

Per-actor. States: `FULL` / `CHARGING(n segments)`. Spend → `CHARGING(0)`; +1 segment/combat tick, +3/explore tick; 6 segments → `FULL`. Combat entry snaps to `FULL` (D-16). Pause freezes the clock, therefore recharge (D-15). HUD: 6-segment ring/bar with fill pulse at FULL and a TTS-speakable "ready in N" readout (D-21, D-29).

### 5.2 (weaponskills and the arming system, per D-25)

Each weaponskill instance (per actor) has state `DISARMED → ARMED → (used) → DISARMED`. Arming triggers are **data on the ability** (see `examples/abilities/reignition.tres`): an event type + optional predicate/threshold (e.g. `SELF_MISS`, `SELF_MOS_GE 3`, `SELF_CRIT`, `SELF_KILL`, `ALLY_MISS`, `COMBAT_START`, `ROUND_START`). Multiple triggers OR-combine. `starts_armed` covers one-free-use designs.

Arming evaluation (phase 6) consumes this tick's resolution events in stable order (initiative, then actor ID, then ability ID). A trigger firing while already ARMED is a no-op. Using an ARMED weaponskill claims an action slot like any intent; on resolution the state returns to DISARMED and the ability's effect lands (its own roll goes through the same MOS pipeline, possibly arming *other* abilities — chains, D-25).

Build-craft consequence: inter-ability arming chains must be queryable at runtime (Chapter 3 ships a chain inspector for the player-facing UI and for tests).

### 5.3 Resolution pipeline (one action)

```gdscript
# pseudocode — arbitration phase, per combatant in initiative order
func resolve_action(actor: SimActor, slot: ActionSlot) -> void:
    var ability := slot.ability
    match ability.type:
        BASIC:      pass                                  # no gate; auto or manual
        BATTERY:
            if not actor.battery.is_full():               # gate re-checked at resolution
                return reject(slot, BATTERY_NOT_READY)    # an event, never a crash
        WEAPONSKILL:
            if not slot.armed_at_ingest:
                return reject(slot, NOT_ARMED)            # spent or re-queued since ingest
    var target := revalidate_target(slot.target)          # dead/fled target retargets per stance
    if ability.is_attack and not actor.in_range(target, FB.CBT_12):
        actor.set_nav_target(target.stand_position)       # KotOR: click attack = approach + strike
        return requeue(slot)                              # resolves the tick it's in range
    var check := Rules.attack_check(actor, target, ability.mods)   # 3d6+mods vs DC → MOS (D-31)
    var damage := Rules.damage(ability, check.margin)     # ladder FB-CBT-13: 1.0× / 1.5× / 2.0×
    target.apply_damage(damage, actor)
    events.emit(ActionResolved.new(actor, target, ability, check, damage, target.is_dead))
    if ability.type == BATTERY: actor.battery.spend()     # D-14: full battery, binary
    if ability.type == WEAPONSKILL: actor.arming.spend(ability)   # → DISARMED, awaits re-arm
```

### 5.4 Arming evaluation (effects phase)

```gdscript
# pseudocode — after all arbitration, stable order
func evaluate_arming(resolutions: Array[ActionResolved]) -> void:
    for actor in sim.actors_in_order():                   # initiative, then actor ID
        for ws in actor.weaponskills_stable_order():      # ability ID tiebreak
            if actor.arming.state(ws) != DISARMED: continue
            for trig in ws.arming_triggers:
                if trig.matches(resolutions, actor, sim.this_tick_events):
                    actor.arming.set_state(ws, ARMED)
                    events.emit(ArmingChanged.new(actor, ws, DISARMED, ARMED))
                    break                                  # OR-combine: first match wins
```

## 6. Determinism & replay

Conventions (all CI-enforced):

1. **The tick counter is the clock.** `sim.tick_index` monotonically increases; every event, log line, and save references it. Wall-clock time appears nowhere in simulation logic.
2. **Durations in data are ticks** (recharge: `6`, not `18.0`).
3. **Named RNG stream registry** (D-143): every randomness consumer draws from a named stream — `rng.stream(owner_id, purpose)` derives an independent generator from `(run_seed, purpose, owner_id)`, so streams never share draws and **adding a stream cannot perturb any existing one**. The purpose vocabulary is closed and enumerated here: `initiative` · `check:<STAT>` (the stat's **enum name**, e.g. `check:PHYSICAL:actor.player` — never its numeric value, r22/F-42) · `check:STEALTH` (the one synthetic pair key — stealth's mover roll, Ch2 §4.6/D-148) · `aoe:<target>` · `ai` · `bark` · `item_heal` · `loot` · `bash`. A new purpose is a spec revision to this list (the D-133 lint discipline). Dice, AI coin-flips, heal rolls, and loot never share a stream; saves key `rng_counters` by full stream name (`<purpose>:<owner>`, e.g. `bark:npc.crew`).
4. **Stable iteration everywhere**: initiative desc → actor ID → ability ID. No iteration over unordered containers in sim code (lint rule).
5. **No float-equality branching** in sim code (lint rule); damage/economy are ints; position comparisons use the engine's epsilon discipline (E-116 — a precision boundary must never decide gameplay timing or targeting).

### 6.1 The movement & input authority (D-150, r22 — the determinism envelope)

Movement is the one system that is *continuous* yet must replay byte-identically. The envelope, ruled 2026-11-24 (closes F-01 High, and folds F-24 and F-30):

1. **The sim owns positions, quantized at tick boundaries.** At each tick's event flush, every actor's authoritative position is the movement layer's current live position — that snapshot *is* sim state (range checks, LOS, AoE origin, threat proximity all read it). Between ticks the live position advances continuously; presentation interpolates between snapshots for rendering but **never writes positions back**.
2. **Input is sampled every physics step** (60 Hz fixed, FB-CLK-10). Movement input takes effect immediately at the presentation/movement edge — the actor starts moving the step the input arrives, never at the next tick (F-02's ingest half). Action intents are stamped with the physics-step index at which they were accepted; the sim consumes them at the next tick's intent ingest.
3. **Movement resolves per physics step**: the movement layer advances each actor toward its nav target on the area's navigation data (Chapter 8 §3, Godot-native) at the actor's speed, capped by the sim's movement mode (walk/run/stealth-walk). Nav targets are committed by tick phases (player input immediately, arbitration's movement claims at phase 5); the *walk* between targets is continuous.
4. **The per-tick movement record joins the replay log**: `{actor, from, to, mode}` for every actor that moved that tick, written at the event flush. The golden replay (below) covers it — a replay that reproduced events but not positions is not a replay.
5. **The perception sweep runs every physics step** as an event source (sight cones, hearing radii — Ch8 §6): discoveries accumulate and fold at the next tick's phase 3. Decisions stay on-tick; the *sweep* is per-step, while stealth's detection check is cadence-boxed (one hider roll per 6-tick window, FB-CLK-11 — Ch2 §4.6, D-148 rev 2).
6. **Declared non-deterministic (never sim inputs):** camera, animation blending/sampling, particle systems, audio timing, UI. Physics and navigation *queries made by the sim* (LOS raycasts, path queries) are issued only inside tick phases or the movement layer's fixed-step update, against static authored geometry and the live positions — deterministic because the step sequence, inputs, and geometry are identical under replay.
7. **Proof obligation (CI):** one seed + one input script (inputs stamped by physics step) replayed at simulated 30, 60, and 144 fps must produce byte-identical event streams **and identical per-tick movement records** (AC-1.15). Framerate changes how many rendered frames pass between physics steps; it never changes the physics-step sequence itself.

**Golden replay:** the replay log records (run seed, initial world state hash, ordered input stream with physics-step stamps, per-tick movement records, ordered intent stream with tick stamps). Replaying the log through a headless build must reproduce the event stream byte-identically. This is the master bug-reproduction tool, the balance-simulation harness (Chapter 2), and the foundation for save-format verification (Chapter 13).

## 7. Game states & pause semantics

Top-level FSM (LimboHSM, D-03): `BOOT → FRONTEND → (NEW GAME) COLD_OPEN → CHAR_GEN → WORLD` and `FRONTEND → (LOAD) WORLD`. The cold open (mutiny) and bathroom-mirror char gen are *content* riding these states (Chapters 5, 12, 15); the states themselves are engine.

`WORLD` sub-states own one property that matters here — **does `SimClock` run?**

| Sub-state | SimClock | Notes |
|---|---|---|
| Exploration | running (rounds idle) | battery charges at explore rate |
| Combat | running (rounds active) | battery at combat rate; entry snap (D-16) |
| Dialog | frozen | KotOR freezes the world for conversations |
| Cutscene | frozen | sequencer owns the stage (Chapter 12) |
| Menu pause | frozen | any menu open |
| Tactical pause | frozen | auto-engaged on round boundary (D-23) and once at perception combat entry (D-153, r50); intents ingest through the paused path (no clock) — releases on SPACE only |

Pause engages **only between ticks**; a tick always completes. Transitions emit `sim_state_changed` events so presentation/TTS can react.

## 8. Event catalog v1 (first draft — Chapter 2 extends)

All events carry `tick_index`, `round_index`. Payload sketches:

`tick_started{tick,round}` · `tick_completed{tick}` · `combat_started{participants}` · `combat_ended{outcome}` · `round_started{round}` · `sim_state_changed{from,to}` · `battery_changed{actor,from,to,segments}` · `intent_rejected{source,ability,reason_code}` · `action_resolved{actor,target,ability,check{total,dc,margin,tier},damage,killed}` · `arming_changed{actor,ability,from,to}` · `status_applied/expired{actor,status}` · `actor_died{actor,killer}` · `perception_changed{actor,event:SEEN/HEARD/VANISHED/INAUDIBLE}` (KotOR taxonomy, D-04) · `trigger_fired{trigger}` · `dialog_started/ended{convo}` · `line_shown{speaker,text_key,duration}` · `journal_updated{quest,entry}` · `choice_flag_set{flag,value}`

**The reason-code vocabulary is closed** (D-144) — the complete enum, grouped by domain; a chapter may not invent a code, and additions are spec revisions to this list (r22: `ON_COOLDOWN` removed — the engine has no cooldown system, the battery and arming are the timing economy (F-28); save refusals extended (E-122/F-51); printer codes adopted (E-104/F-51)):

- *combat gates*: `BATTERY_NOT_READY` · `NOT_ARMED` · `TARGET_INVALID` · `OUT_OF_RANGE` (*requeued*) — Chapter 1 §4/§5;
- *valve & lifecycle*: `IN_COMBAT` (equip/craft/print/swap/save — D-74/D-78, Ch7 §2; also the *save* refusal while a fight runs, F-51) · `NOT_LEADER` (D-89) · `BAD_SLOT` (Ch7 §4) · `NOT_DROPPABLE` (Ch7 §10) · `NOT_UPGRADABLE` (Ch7 §10) · `UNRESOLVED_ID` (DataDB, Ch7 §2) · `CARRY_CAP` · `LICENSE_REQUIRED` (printer refusals, Ch9's printing flow — E-104 adopted r22);
- *world interaction*: `ALREADY_OPEN` · `STAT_TOO_LOW` (D-90 rev 2 gates) · `SERVICE_GATE` (D-94);
- *save refusals* (`save_refused{slot, reason}`, Ch13): `CORRUPT` · `MISSING_PACK` · `NEWER_FORMAT` · `PACK_TOO_OLD` (E-122 — the older-pack half of D-114's named refusals) · `IN_COMBAT` (Ch13 §9's combat lock surfaced in the refusal payload — the enum and Ch13 §4 now agree, F-51).

Narration (TTS) subscribes to this stream — e.g. `action_resolved` → "Vitality hit, margin three, bonus damage"; `battery_changed` → "Battery ready." Every event must be narratable (D-21/D-29).

**Catalog closure (r22, F-43 — E-113 adopted):** the sketch above is the design surface; the chapters extend it (`vp_changed`, `object_unlocked{method}`, `xp_gained`, `level_up`, `loot_dropped`, `combat_ended{outcome:…}`, the Ch5/Ch12 event families, the projection family of §2). The machine-checked closure is **derived**: CI derives the live catalog from the emit sites in `src/` (`events_emit`/`SimEvent.new` scan) and fails on any event without narration templates or any template without an event — a hand-maintained list cannot be trusted to not drift (the engine's E-113 discipline; the corpus's spec_check lane cross-checks every chapter's emitted names against the sketch's extension set).

## 9. Project layout (game repo, created at kickoff)

```
game/
├── project.godot          # Godot 4.4+ (D-02), autoloads registered
├── autoload/              # FeelConstants, EventBus, IntentBus, SimClock, Rules,
│                          # DataDB, PartyService, ChoiceMemory, SaveService,
│                          # TTSService, InputRouter        # process-lifetime (R21)
├── src/services/          # WorldService, InventoryService, EquipmentService,
│                          # InteractionService — scene-scoped per area (R21: their
│                          # state reaches saves via the world diff and service dumps,
│                          # not via process lifetime)
├── src/sim/               # tick_executor, combat/, abilities/, arming/, effects/,
│                          # perception/, actors/            (no presentation imports)
├── src/presentation/      # hud/, menus/, camera/, anim_bridge/, audio/, dialogue_ui/
├── src/data/              # ability.gd, arming_trigger.gd, damage_profile.gd, ...
├── content/
│   ├── core/              # shared abilities, items, styles (always loaded)
│   └── chapters/<id>/     # planet packs (PCK, D-07): areas, dialogues, encounters
├── tests/                 # gdUnit4: sim/, rules/, replay/  (headless, CI)
├── tools/                 # replay runner, feel-dump helpers
└── /reference/            # git-ignored measurement workspace (D-05)
```

Seeds for `src/data/` live in this spec's `examples/` folder — `ability.gd`, `arming_trigger.gd`, and the three example `.tres` instances (`basic_strike`, `overload_sheath`, `reignition`) demonstrate the data model, including a two-trigger OR and `starts_armed` handling.

## 10. Interaction with Chapter 2 (handoff contract)

Chapter 2 (combat director) receives from this chapter: the tick machine, slot model, intent gates, arming evaluator, and event stream — and specifies: initiative scoring, MOS math internals (stat/DC assembly from the 8 intelligences), threat & target selection, extra-attack sources, grenades/AoE, stance system, difficulty application (FB-CBT-09), and the targeting UI (click-to-target with ability icons above the target — our signature KotOR UI element).

## 11. Acceptance criteria (headless, gdUnit4 — the chapter's definition of done)

- **AC-1.1** `FeelConstants` loads `feel_constants.json`; every FB- ID in the bible exists, non-empty, schema-versioned. Missing ID fails boot.
- **AC-1.2** `SimClock` produces exactly N ticks for simulated T seconds (T = N × 3.0), independent of frame rate (test at 30/60/144 simulated fps).
- **AC-1.3** Phase order is static: an instrumented run of M ticks records the exact sequence §4 defines, every tick.
- **AC-1.4** Determinism: identical seed + intent script → byte-identical event streams (3-actor fuzz, 1000 ticks).
- **AC-1.5** Battery: spend at tick *t* → FULL at *t+6* (combat) / *t+2* (explore); snap-to-FULL on combat entry; pause freezes recharge (elapsed ticks unchanged across pause).
- **AC-1.6** Binary gate: battery intent while not FULL → `intent_rejected{BATTERY_NOT_READY}`; no partial spends exist in the API.
- **AC-1.7** Weaponskill lifecycle: DISARMED → (trigger) → ARMED → (use) → DISARMED → (trigger) → ARMED; use while DISARMED → `intent_rejected{NOT_ARMED}`.
- **AC-1.8** Arming chains: scripted scenario (miss → `reignition` arms → use with +1 MOS → second skill with `SELF_MOS_GE 1` arms) asserts the full state sequence and event order.
- **AC-1.9** Basic auto-fill: empty slot + engaged + MELEE or RANGED policy → basic attack resolves; SUPPORT with no qualifying support action → basic attack (the fallback leg); GRENADIER with grenades in inventory → grenade use resolves (Ch2 §7's policies are the reference).
- **AC-1.10** One-way valve: arch-test — no `src/sim/**` import resolves into `src/presentation/**`; no presentation node appears in sim scene trees.
- **AC-1.11** MOS ladder property test: 10k rolled checks — tier frequencies within tolerance of the 3d6 distribution; margin→tier mapping exact at boundaries (0/2/3/5/6).
- **AC-1.12** Tactical auto-pause engages only on combat-local round boundaries (`(tick_index − combat_start_tick) % 2 == 0`, D-142), never mid-tick.
- **AC-1.13** Out-of-range attack: requeues with approach intent; resolves on the first tick the actor is within FB-CBT-12 of the target (mocked range).
- **AC-1.14** Replay: a recorded 500-tick session replayed in CI reproduces the original event stream and final world-state hash.
- **AC-1.15** Movement determinism (D-150, r22): the same seed and physics-step-stamped input script replayed at simulated 30/60/144 fps produce byte-identical event streams **and identical per-tick movement records**; a session with movement (walk, run, chase, follow) but zero actions still round-trips its positions.
- **AC-1.16** Perception cadence (D-150): an actor entering another's sight cone is discovered on the *physics step* boundary (discovery event stamped with the step), folded into AI behavior at the next tick — never delayed to the next full tick.

## 12. Revision history

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-11-22 | Initial chapter. Locks layering, clocks, phase machine, ability model, determinism, states. |
| 2 | 2026-11-22 | Section renumbering fix: closed the §5→§7 gap left over from rev 1's subsection renumbering (§7–§13 → §6–§12; no content changes). Example-file citation corrected (`reignition.tres`). |
| 3 | 2026-11-22 | Autoload list extended with ChoiceMemory (specified in Chapter 5, D-64). No rule changes. |
| 4 | 2026-11-22 | **R20 consistency pass:** cadence consolidated to **one attack per tick** (clock table §3, ability-model §5, D-142/FB-CBT-11 — downstream text had drifted from locked D-09's half-round attack ticks); round alignment defined **combat-local** (§4 phase 6, AC-1.12 — mid-round engagements no longer shorten a first round); §5.3's resolution-gate `assert`s replaced with `intent_rejected` events (crashes are not a rules surface); §6 convention 3 rewritten as the **named stream registry** (D-143) with the closed purpose vocabulary; §8's reason codes promoted to the full closed enum (D-144). |
| 5 | 2026-11-23 | **Solidarity Engine Phase 0 (R21):** §2 gains the closed presentation-projection family (`bark_shown`, `credit_shown`); §9 registry finalized — the four world/item services are scene-scoped per area, the eleven autoloads process-lifetime. |
| 6 | 2026-11-24 | **r22 (D-150 — F-01/F-24/F-30 closed):** §6.1 **the movement & input authority** added — the sim owns quantized per-tick positions, input samples every physics step, movement records join the replay, perception sweeps per physics step, camera/animation/audio declared non-deterministic, CI matrix 30/60/144 fps; §3's locomotion/latency principles rewritten (FB-CLK-08's R21 semantics finally stated here, F-02's ingest half closed); §4 phases 0/3/4/5 updated (perception *fold*, LimboAI `update_mode = MANUAL` — D-03 rev 2/F-23, the four-stance policy defaults D-147); §5's ability table: auto-use is per-policy (D-147 supersedes D-24's never-auto); §6 stream registry: enum-name keys (F-42) + `check:STEALTH` (D-148) + E-116 epsilon; §8 reason enum: `ON_COOLDOWN` removed (F-28), save refusals + printer codes added (F-51 — E-122/E-104); catalog-closure rule adopted from E-113 (F-43); AC-1.9 updated, AC-1.15/1.16 added. |
