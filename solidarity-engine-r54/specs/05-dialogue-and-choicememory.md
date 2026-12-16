# Spec Chapter 5 — Dialogue & ChoiceMemory

**Status:** authoritative · **Depends on:** `DECISIONS.md` (D-03, D-04, D-21, D-29, D-30, D-33, D-62…D-67; D-65 rev 2; D-130 rev 2; **D-154 rev r51: every node appends the generic exit "I'll be going now." (dlg.generic_exit) when it authors no options — a no-option node can never be advanced and hangs the world frozen; choosing it ends the conversation (ESCAPED); authored options are never replaced**), `00-feel-bible.md` (FB-DLG-01…06 rev 12, FB-CAM-05…08, FB-INP-08), Chapter 1 (§4 phase machine incl. phase 7, §6 determinism, §7 states, §8 event catalog, §9 layout), Chapter 2 (§4.1 the stat-gate map), Chapter 3 (§2 XP events), Chapter 4 (§2 party service, §13 handoff) · **Consumers:** Chapters 8, 9, 10, 11, 12, 13, 14, 15, 16

## 1. Scope

This chapter delivers the conversation layer: the Dialogue Manager integration and the bridge that keeps it inside the one-way valve, the Dialog game state's freeze semantics, the authoring conventions that inherit KotOR's DLG field vocabulary, ChoiceMemory — the no-meter morality engine (D-30) — with declarative watches, stat-thresholded options (no dice — the character sheet is the entire predictor), presence-driven companion interjections and barks, the presentation contract (subtitle bar, numbered full-sentence options, shot cycling), and two canonical worked examples: the mutiny cold open and the MAX scene. Widgets are Chapter 9; camera rigs are Chapter 11; the cutscene sequencer is Chapter 12.

Design intent in three sentences: **conversation is the second half of the RPG** — combat got its own director, and dialogue gets the same rigor: data-authored, headless-testable, deterministic. **Consequences are flags, not meters** (D-30): no alignment score exists anywhere in the engine; what exists is a typed key-value store that every later scene, script, and watch can read. **The logic is free, the presentation is ours**: Dialogue Manager natively handles conditional links and mutations (exactly KotOR's DLG pattern); what it does not give — and what we build — is the KotOR-aesthetic conversation screen.

## 2. Position in the machine: the Dialog state (D-67)

Dialog is a `WORLD` sub-state (Chapter 1 §7) with **SimClock frozen**: ticks stop between tick boundaries (a tick always completes), so AI, following, battery recharge, and threat decay all stand down with it (Chapter 4 §13). Entry: an interact intent on a dialog-capable NPC (Chapter 10 routes prompts; FB-INP-08), or a script calling `start_dialogue{convo, npc}` (ambush conversations, Chapter 8). Entry is rejected in combat (`intent_rejected{IN_COMBAT}`); while Dialog is active, **perception-based combat entry is suppressed** — nobody wanders into a fight mid-sentence. The one exception is deliberate: `force_combat` (scripted ambush) interrupts the conversation — `dialog_ended{convo, outcome: INTERRUPTED}` publishes first, then combat entry with reason `SCRIPT` (Chapter 2 §2). Exit: normal completion returns to Exploration and the follow camera; the dialogue's last mutations have already landed in ChoiceMemory (§6).

What runs during Dialog: the dialogue runtime itself (pull-based, presentation-side pacing per FB-DLG), camera shot logic (Chapter 11), animation/lipsync bridges (Chapter 14), and TTS narration of every shown line (D-29 — dialogue stays fully TTS-able regardless of VO budget). What does not: the simulation — nothing in a conversation needs the tick machine anymore. Gates are pure functions of the character sheet and data (§8, D-65 rev 2), so a conversation is deterministic by construction: same sheet, same data, same conversation, no stream draws anywhere in the dialogue path except bark variants (§9).

## 3. Dialogue Manager integration (D-62)

Division of labor — DM owns the graph, we own everything around it:

| Concern | Owner | Notes |
|---|---|---|
| Node graph, conditions on links, mutations on nodes | **DM** | `.dialogue` files; KotOR's DLG conditional-link pattern, natively |
| Choice-list UI (numbered full-sentence options) | **us** | DM's runtime is pull-based: it hands us the current options; our balloon scene renders them (Chapter 9) |
| Variable store | **mirrored** | at dialog entry the bridge pushes a read-only snapshot (presence, relevant flags) into DM variables; mutations call back into real systems |
| Mutations → real writes | **bridge** | `ChoiceMemory` writes, journal updates, quest awards, companion recruitment — never DM-local state as source of truth |
| Conditions → real reads | **bridge** | flags/counters (§6), presence (§9), gate thresholds (§8) |
| Translation | **DM export** (§4) | lines localize in DM's pipeline |
| Line pacing, shot cuts, letterbox | **us** | §10, Chapters 9/11 |

The bridge is the entire integration surface: `dialogue_bridge.gd` (in-repo home `src/sim/dialogue/`) maps DM callbacks to IntentBus/EventBus — the dialogue UI is presentation like any other; it emits intents (`dialog_advance`, `dialog_skip_line`) and consumes events (`line_shown`). DM is pinned at the repo-kickoff version like every third-party (D-02) and is never forked; upgrading DM is a dependency bump the bridge absorbs.

**The pin is Dialogue Manager v4.2.0 (r22, D-03 rev 2 — vendor the real addons):** the v4 line targets Godot 4.6+, verified on the 4.7.2 toolchain (repo tags, Oct 2026; MIT). The hand-rolled dialogue runtime was a placeholder and is replaced by the vendored addon (Phase D engine work). **v4 syntax, verified against the v4.2.0 docs (F-21, r22):** response conditions append to a `-` line in self-closing brackets — `- This one [if SomeGlobal.some_property == 0 /]` — with the goto *last*; mutation lines start `$>` (`$> SomeGlobal.flag = true`; `set`/`do` are deprecated spellings); inline conditions splice `[if …]…[/if]` and `[else]` inside a spoken line; `{{expression}}` interpolates; `if/elif/else`, `match/when`, and `while` blocks exist; `using SomeGlobal` scopes a file's state shortcut; the runtime receives `extra_game_states` (instantiated objects/dicts — the bridge's ChoiceMemory view rides this) whose methods/properties mutations may call directly. The worked examples below abbreviate (`!` = mutation, `~` = condition) for readability — the lint gate checks real `.dialogue` files against the v4 grammar, not the abbreviation.

**Why DM and not KotOR's DLG format**: locked pre-R1 (plan decision #6) — DLG compatibility buys nothing for original content and costs a format toolchain. What we *do* inherit from DLG is the field vocabulary (§5).

## 4. Text & localization boundary (D-63)

Dialogue lines are authored as source text in DM resources and localize through DM's translation export — **the dialogue file is the localization unit for spoken lines**. Everything player-facing that is not a spoken line — names, UI strings, item/ability text, journal entry titles, bark text keys — stays in TLK translation keys (repo-wide convention). Speaker names render from TLK; a conversation's `speaker` field is an id, never display text. CI lints: (a) DM export covers 100% of lines in every target locale or the build fails; (b) no player-facing string is built by concatenation — interpolation with named parameters only. Rationale: one localization pipeline per text *kind*, instead of force-fitting conversational prose into a key-value store or scattering UI strings across dialogue files.

## 5. Authoring conventions: inheriting the DLG vocabulary

KotOR's DLG format carried per-node presentation and quest data. We inherit the vocabulary as **node tags** inside DM content — a lint-checked convention table (`tools/dialogue_lint`, content CI):

| KotOR DLG field | Our convention (DM node tag) | Consumed by |
|---|---|---|
| `Active` (conditional) | DM condition, bridge-mirrored (§3) | bridge |
| `Script` (action) | DM mutation → bridge call | bridge |
| `Delay` | `# delay: <s>` (DM native field) | pacing (§10) |
| `CameraAngle` / `CameraID` | `# cam: CLOSE \| FAR \| BOTH \| <camera_id>` | Chapter 11 (FB-CAM-05…08; `<camera_id>` picks the area's static camera list, Chapter 8) |
| `Animation` / `AnimList` | `# anim: <choreo_id>` | Chapter 14 stunt hooks |
| `Quest` / `QuestEntry` | `# quest: <quest_id>/<entry>` mutation | journal (§7) |
| `WaitFlags` / skippable | `# wait` (hold for input) · default skippable | pacing (§10) |
| — (ours) | `# gate: {stat, min}` on reply lines | §8 |
| — (ours) | `# if-present: <companion_id>` | §9 |
| — (ours) | `# cutscene: <id>` | Chapter 12 sequencer handoff |

The two "ours" rows are additions KotOR expressed elsewhere (skill-gated replies existed in DLG via conditions; presence checks via scripts) — surfaced as first-class tags because they are this engine's signature moves: every gate is a stat threshold, and casting is party-driven.

## 6. ChoiceMemory — the no-meter morality engine (D-64, D-30)

`ChoiceMemory` is an autoload (Chapter 1 §9): a typed key-value store with two scopes — **global** and **per-NPC** — and three entry kinds — **enum choices** (D-64 rev 3: each choice key declares its option set at authoring; values are readable tokens `CHOICE.<CHOICE>.<OPTION>`, compared by token equality), **bool flags** (world/quest state), and **int counters** (tallies).

```gdscript
# choice_memory.gd — autoload seed (this spec: examples/dialogue/choice_memory.gd)
# Game-repo home: autoload/choice_memory.gd; saves dump/restore the whole
# store (Chapter 13). This block is the API contract; the seed file matches it.
var _store := {}        # scope -> { id -> value(CHOICE.* token | bool | int) }
                        # choice enums are declared content: { id -> [options] },
                        # linted closed — an undeclared token fails the build.

func set_choice(scope: StringName, id: StringName, token: StringName) -> void:
    # token must be a declared option of id's enum (content lint); the readable
    # form is CHOICE.<CHOICE>.<OPTION> — e.g. CHOICE.MUTINY.LOYALIST
    _scope(scope)[id] = token
    EventBus.emit(ChoiceFlagSet.new(scope, id, token))  # choice_flag_set{scope,id,value}

func set_flag(scope: StringName, id: StringName, v: bool) -> void:
    _scope(scope)[id] = v
    EventBus.emit(ChoiceFlagSet.new(scope, id, v))      # choice_flag_set{scope,id,value}

func counter(scope: StringName, id: StringName, delta: int) -> int:  # returns new value
    var v: int = get_value(scope, id, 0) + delta
    _scope(scope)[id] = v
    EventBus.emit(ChoiceFlagSet.new(scope, id, v))
    return v

func get_value(scope: StringName, id: StringName, default: Variant = null) -> Variant
func has(scope: StringName, id: StringName) -> bool
func dump() -> Dictionary                           # save payload
func restore(state: Dictionary) -> void             # idempotent (fresh-spawn vs restore, D-06 era)
```

The enum ruling is about **legibility** (D-64 rev 3): `mutiny.stance = CHOICE.MUTINY.LOYALIST` reads in saves, replays, and diff tools; `= 0` never did. Booleans stay for binary world facts (`bulkhead.sliced`) and counters for tallies (`mutiny.supporters`) — neither is a *choice*.

Write paths: dialogue mutations (the bridge), world/interaction events (Chapter 10), combat events (e.g. a `kill_credit` feeding a "how you win" counter via a watch, §7). Read paths: dialogue conditions, NPC reaction scripts (Chapter 8), and watches. Every write emits `choice_flag_set` — one event, four consumers (HUD toast, TTS, replay, save-diff). The store is pure data: no scripts attach to it (no VM — D-04), which is what keeps it deterministic, serializable, and diffable across a save.

The design note that matters: KotOR had global booleans *plus* a light/dark meter. We keep the booleans and refuse the meter — "no morality, only consequences" is enforced by there being no place in the engine to put a score.

## 7. Watches — consequences as data

A **watch** is a declarative rule resource (never a script): `{id, once: bool, when: <condition over ChoiceMemory and world state>, effects: [...]}`. Effect vocabulary: `xp_award{amount, reason_key}` (flows through `xp_gained{actor, amount, source: WATCH}` — Chapter 3 §2 already cites this), `journal_set{quest, entry}` (emits `journal_updated`), `flag_set{...}`, `companion_recruit{id}` (emits `companion_joined`, Chapter 4 §9), `unlock_content{id}`, `grant_item{item, count}` (emits `item_acquired{source: WATCH}` — Chapter 7 §9's quest-reward path), and **`open_door{target}`** (D-145: writes the target door/interactable's open state to the area diff, Chapter 8 §6, and emits `object_opened{target}`, Chapter 10 §7 — world objects open through the one grammar, never a second interaction-only effect system). Watches evaluate at **Chapter 1 phase 7** — the trigger/script pass, against the settled post-resolution world — and never during Dialog: dialogue **mutations apply immediately** (a `# quest:` tag updates the journal mid-conversation), but a watch whose condition a mutation satisfies fires on the **first tick after Dialog exits**. `once: true` watches consume themselves and persist as consumed in saves; `watch_fired{watch}` is narratable. This is the whole quest-award machinery: Chapter 3's "quest/flag awards from ChoiceMemory watches" lands here.

## 8. Stat-gated options — thresholds, not dice (D-65 rev 2)

Any reply option may declare a gate: `# gate: {stat, min}` — **one declared stat** from the eight intelligences, one content threshold. **No roll, no DC, no randomness**: the option is available if and only if the leader's stat is at or above the threshold; below it, the option renders **locked and dimmed with the requirement visible** ("Interpersonal 16"). Gates stay visible in KotOR's [Persuade] discipline, but the character sheet is the entire predictor — no surprise successes, no near-miss heartbreak, nothing hidden behind a roll the player can't see. This is the deliberate trade (user override): the roll version imported combat's variance into a place the player can't cheaply retry; thresholds make *who you are* — the build — the whole answer, and make gate outcomes legible before selection. Any of the eight can gate: Interpersonal for persuade/deceive, Intrapersonal for self-knowledge confrontations, Logical for terminal fast-paths, Linguistic for lore and code-breaking, Natural for reading a room's physical tells, Musical for the MAX scene's resonance paths, Spatial/Physical for the rare embodied option (Chapter 2 §4.1's gate table is the content default map).

```gdscript
# dialogue_gate.gd — gate availability (this spec: examples/dialogue/dialogue_gate.gd)
# D-65 rev 2: a gate is a pure threshold — no dice, no stream draw, nothing to log.
static func available(stats: Dictionary, gate: Dictionary) -> bool:
    return stats[gate.stat] >= gate.min        # the ONE declared stat, at-or-above
```

Availability is a pure function of stats and data, recomputed at every conversation entry; it cannot change mid-conversation (stats move only at level-up, D-47 — never during Dialog). There is nothing to log and no replay surface beyond the pick itself: `choice_made{convo, node, option}` records the choice; the gate state is derivable from any save. **Fail-forward is unchanged and still a lint rule**: every gated option has an ungated sibling path to a next node — a threshold the player doesn't meet must never dead-end a conversation.

Authoring bands, on the D-46/D-47 scale (creation 8–18 by point buy, +1 at levels 4/8/12/16/20): **12** — anyone who leaned the stat at creation; **14** — a creation specialist or mid-game growth; **16** — a dedicated build, late-mid game; **18** — an endgame specialist; above 18 — trophy content that expects almost nobody. The lint warns on thresholds above 18 and on gates no reachable build can ever meet.

## 9. Presence, interjections & barks (D-66)

**Casting is party-driven.** A conversation's participants are the NPC, the **leader as default PC speaker** (Chapter 4 §3), and the two present actives (PartyService, Chapter 4 §2). Interjections are authored nodes tagged `# if-present: <companion_id>` and usually flag-conditioned — the Commissar comments on a mutiny choice only if recruited, present, and only in the mode `mutiny.stance` set (§11). Benched companions are silent; solo mode (Chapter 4 §4) means the NPC gets the leader alone. This makes "who you brought" a narrative variable with zero engine novelty — it is the same presence read every other system uses.

**Barks** are one-liner, non-blocking lines (floating bubbles out of dialog, subtitle text in dialog): event-driven projections of the simulation — `kill_credit`, `downed`, `battery_changed` to FULL, `arming_changed` — plus interjection barks inside conversations. Rules: per-speaker cooldown (FB-DLG-06 — **6.0 s wall-clock**: the presentation clock, which keeps running while Dialog freezes the sim ticks, so the cooldown actually elapses mid-conversation; ≡ 2 combat ticks when combat is live); the variant is chosen from `stream(speaker_id, "bark")` (the D-143 registry); barks are **presentation-only** — they read events and never write sim state (AC-5.11's arch test covers `src/presentation/dialogue_ui/`); every bark emits `bark_shown{speaker, key}` and is TTS-narrated (D-29). Bark text lives in TLK (it is UI-adjacent, not conversational prose — §4's boundary).

## 10. The presentation contract (consumes events, emits intents)

- **Subtitle bar**: speaker name (TLK) + current line; VO plays under it if a ref exists and the profile permits (strictly optional — D-130 rev 2); lipsync rides the animation bridge (Chapter 14). Text paces at FB-DLG-04 chars/sec — the **default posture assumes the player is reading**.
- **Numbered full-sentence options** (FB-DLG-03): the player's replies are complete sentences, numbered 1–9, never paraphrases — the KotOR contract; D-pad/click navigate, number keys select.
- **Node pacing** (FB-DLG-02, locked behavior, reading-first per D-130 rev 2): duration = max(reading estimate at FB-DLG-04 chars/sec, node `delay`, played audio length when VO/TTS is the source, FB-DLG-01 floor 10 s); auto-advance at duration unless the node is `# wait`; **click/confirm always advances early** — the game assumes a reader; the accessibility setting flips auto-advance to press-to-continue globally (D-21).
- **Shots**: per-node `# cam:` tags select the families (over-shoulder CLOSE, FAR wide, BOTH two-shot — FB-CAM-05…08); **hard cut on speaker change** (FB-CAM-08); Chapter 11 renders.
- **Letterbox** on entry, off at exit; **terminal variant**: computer terminals reuse the same runtime with a screen-skin UI (Chapter 9) — a presentation mode, not a second dialogue system.
- **Intents out**: `dialog_advance{option_index}`, `dialog_skip_line` — through the IntentBus like every input (INV-01); the sim-side bridge resolves them and returns the next node's events.

## 11. Worked example A — the mutiny cold open (canonical ChoiceMemory test)

The game's opening conversation (rides the COLD_OPEN state, Chapter 1 §7; content in Chapter 16's scope, structure fixed here): the crew is at knifepoint over the Captain's orders, and the player — pre-chargen, stats not yet bought — picks one of three stances. Illustrative structure (DM syntax abbreviated; `!` = mutation, `~` = condition):

```
mutiny_cold_open
├─ NPC: "Orders are orders. Or they're not. Pick."
├─ 1: "I'm with the Captain."      ! mutiny.stance = CHOICE.MUTINY.LOYALIST   ; ! mutiny.supporters += 1   → closer_A
├─ 2: "The crew is right."         ! mutiny.stance = CHOICE.MUTINY.REBEL      ; ! mutiny.supporters += 1   → closer_B
└─ 3: "You're all idiots. Stand down."  ! mutiny.stance = CHOICE.MUTINY.STAND_DOWN                       → closer_C
     closers → ! quest: mutiny/1   · watch "mutiny_resolved" fires (journal + XP)
```

Downstream reads (the point of the example): the Commissar's callback scenes run apologist mode `~ mutiny.stance == CHOICE.MUTINY.LOYALIST`; the Doctor's "that's bullshit" mode reads `~ mutiny.stance == CHOICE.MUTINY.STAND_DOWN`; either can be conditioned on `~ if-present:` for casting (§9). The `mutiny.stance` enum is declared content — options `{LOYALIST, REBEL, STAND_DOWN}` — so the lint catches a typo'd token at build time, and the save file says what it means. Nothing here needs a meter — one enum, one flag family, and a counter carry the entire moral weight, and every later scene that cares reads the same keys. The watch awards the opening quest beat; a second once-watch counts the *manner* of later victories (`kill_credit` counter feeding "how you win" reputations) demonstrates the combat-side write path (§6).

## 12. Worked example B — the MAX scene (hub mechanics)

The second canonical pattern: a question hub with **collapsible groups** and **mutually exclusive closers**. Structure: group 1 is a list of questions in Anya order, each mutating a `max.asked_<k>` flag; a "Breaking down?" node's condition is **all group-1 flags set** — while any is unset, the hub shows the remaining questions; when the condition holds, group 1 collapses (its options' condition inverts) and group 2 unlocks (deeper questions gated on the same condition). The closers are three mutually exclusive options, each setting `max.close = A|B|C` — taking one locks the others (condition `~ max.close == UNSET`), and three different reactions read the value. The recipe generalizes: *question groups + a collapse condition + exclusive closers* covers interrogations, shop talk, and debriefs, entirely in DM conditions/mutations — zero custom machinery, which is exactly why DM was chosen (D-62). A Musical resonance gate on one group-2 option (`# gate: {stat: MUSICAL, min: 16}`) demonstrates §8 in situ.

## 13. Event catalog additions (extends Chapters 1–4)

`dialog_started{convo, npc, participants}` · `dialog_ended{convo, outcome: COMPLETED | INTERRUPTED}` · `line_shown{speaker, text_key, duration}` (Chapter 1 §8's name, payload now settled) · `choice_made{convo, node, option}` (gated and ungated alike — gate state is a pure function of the sheet and data, §8, so it needs no payload) · `choice_flag_set{scope, id, value}` (Chapter 1's name, `scope` added) · `watch_fired{watch}` · `journal_updated{quest, entry}` (Chapter 1's name) · `bark_shown{speaker, key}`. Every payload is narratable (D-21/D-29): `line_shown` *is* the TTS script of the conversation.

## 14. Acceptance criteria (headless, gdUnit4 — the chapter's definition of done)

- **AC-5.1** Dialog state: entry freezes SimClock between ticks (AI/following/battery static across the conversation); entry rejected in combat; perception entry suppressed during Dialog; `force_combat` mid-dialog yields `dialog_ended{INTERRUPTED}` followed by `combat_started{reason: SCRIPT}`.
- **AC-5.2** Content CI: every `.dialogue` compiles headless; the lint validates tag vocabulary (`cam/anim/quest/gate/if-present/cutscene/wait`), gate shape, and camera ids against the area's static camera list.
- **AC-5.3** ChoiceMemory: set_choice/set_flag/counter round-trip; choice tokens must be declared options (an undeclared token is a lint failure, not a runtime surprise); scopes isolated (same id in global and an NPC scope are distinct entries); full dump → restore is lossless and idempotent.
- **AC-5.4** Every write emits `choice_flag_set{scope,id,value}`; a scripted conversation replayed under the same seed reproduces an identical flag-event sequence.
- **AC-5.5** Watches: evaluate at phase 7 against settled state; `once` consumes and persists; effects emit `xp_gained{source: WATCH}` / `journal_updated` / `companion_joined` exactly once each.
- **AC-5.6** Gate availability: pure threshold — property test over the full stat × threshold grid: available iff stat ≥ min; locked options render dimmed with the visible requirement and reject selection; the dialogue path performs no stream draws except bark variants (§9) — verified by replay identity with bark streams pinned.
- **AC-5.7** Gate availability recomputes at every conversation entry: a stat raised at level-up (D-47) applies to the next conversation, never retroactively mid-conversation; the requirement shown matches data exactly (snapshot test over the example content).
- **AC-5.8** Fail-forward lint: every gated option has an ungated sibling path to a following node — no reachable dead end in any content graph (graph walk).
- **AC-5.9** Presence fuzz: interjections fire only for present companions across all 3-active compositions; the leader is default speaker in every PC node.
- **AC-5.10** Barks: event-driven, per-speaker cooldown respected (no second bark inside FB-DLG-06), variant chosen from `stream(speaker, "bark")` — byte-identical across replays; bark code performs zero sim writes (property + arch).
- **AC-5.11** Pacing: duration = max(reading estimate, delay, played audio when sourced, FB-DLG-01 floor) per FB-DLG-02 (reading-first, D-130 rev 2); click advances early; hotkeys 1–9 select; the dialogue UI imports nothing from sim and emits only intents (arch extends AC-1.10 to `src/presentation/dialogue_ui/`).
- **AC-5.12** Localization: DM export covers 100% of lines per locale (CI gate); TLK covers names/UI/barks; zero concatenated player-facing strings (lint).
- **AC-5.13** Worked examples run headless: the mutiny beat drives `mutiny.stance` to each of the 3 declared tokens with downstream modes readable by token equality; the MAX hub collapses group 1 exactly when all `max.asked_*` are set, unlocks group 2, and exclusive closers lock each other — asserted by scripted conversation harnesses.

## 15. Handoff

Chapter 9 renders: the conversation screen (subtitle bar, numbered option list, letterbox), the terminal skin, bark bubbles, journal UI. Chapter 11 renders the shot families and cuts (FB-CAM-05…08). Chapter 12 receives the `# cutscene:` tag — a dialog node may hand the stage to the sequencer and return; the boundary is: dialog is interactive, cutscene is sequencer-owned. Chapter 13 saves: ChoiceMemory dump, consumed once-watches, journal state, current conversation id + node (resume-at-node, D-67). Chapter 8's NPC reaction scripts read ChoiceMemory through the same autoload; Chapter 10's environment gates joined the no-dice path (D-90 rev 2 — thresholds everywhere outside combat; dialogue and world now share one discipline) and share the fail-forward discipline on required paths (D-91 rev 2); Chapters 14/15 receive anim hooks, lipsync, and the VO pipeline; Chapter 16 owns authoring workflow.

## 16. Revision history

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-11-22 | Initial chapter. DM integration and bridge, Dialog state semantics, localization boundary, DLG-vocabulary tag conventions, ChoiceMemory with declarative watches, stat-gated options on the Chapter 2 pipeline, presence casting with interjections and barks, presentation contract, mutiny cold-open and MAX-scene worked examples, 8 new events, 13 acceptance criteria. |
| 2 | 2026-11-22 | **User override (R9):** D-65 rev 2 — gates re-scoped from roll-vs-DC to **pure stat thresholds** (at-or-above `min`); no dice, no stream draws, no tier variants; locked options render dimmed with the visible requirement; fail-forward and visibility unchanged. §1/§2/§3/§5/§8/§12/§13 and AC-5.6/5.7 rewritten; `dialogue_check.gd` seed replaced by `dialogue_gate.gd`. |
| 3 | 2026-11-22 | Chapter 7 ripple: watch effect vocabulary extended with `grant_item{item, count}` (emits `item_acquired{source: WATCH}`). No other change. |
| 4 | 2026-11-22 | Chapter 10 rev 2 ripple: §15's handoff promise updated — environment gates are thresholds too (D-90 rev 2); fail-forward shared on required paths (D-91 rev 2). No other change. |
| 5 | 2026-11-22 | **User override (R19, D-130 rev 2):** the launch posture is no VO — pacing rewritten reading-first (§10's subtitle bar and node-pacing bullets, AC-5.11); FB-DLG-04's chars/sec is the default law, click always advances early, audio length binds pacing only when VO/TTS actually plays. bible rev 15. |
| 6 | 2026-11-22 | **R20 consistency pass:** choice entries become **readable enums** (D-64 rev 3) — §6's API gains `set_choice` with `CHOICE.<CHOICE>.<OPTION>` tokens, the mutiny example's `stance = 0/1/2` became tokens (§11, AC-5.3/5.13), and the enum declarations are linted closed; §7's effect vocabulary gains `open_door{target}` (D-145 — the bulkhead's slice-gate effect was grammar-illegal since Ch10 shipped); §9's bark cooldown re-denominated to **6 s wall-clock** (FB-DLG-06 — sim ticks freeze in Dialog, so a tick-denominated cooldown never elapsed mid-conversation). |
| 7 | 2026-11-23 | **Solidarity Engine Phase 0 (R21):** §2 `start_dialogue` spelling unified corpus-wide (lint key `routing_effect_spelling`). |
| 8 | 2026-11-24 | **r22 (D-03 rev 2 — F-21):** §3 pins **Dialogue Manager v4.2.0** (Godot 4.6+, verified on 4.7.2) and states the v4 syntax rules verified against the docs (conditions `- Text [if … /]`, mutations `$>`, `{{…}}`, `using`, `extra_game_states`) — the vendored addon replaces the hand-rolled placeholder (Phase D port). |
