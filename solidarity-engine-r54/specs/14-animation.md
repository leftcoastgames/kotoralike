# Spec Chapter 14 — Animation & the Bridge

**Status:** authoritative · **Depends on:** `DECISIONS.md` (D-04, D-11, D-16, D-21, D-23, D-29, D-32, D-63, D-70 rev 2, D-75 rev 2, D-88…D-96, D-97…D-110, D-111…D-117, D-118…D-124), `00-feel-bible.md` rev 15 (FB-CLK, FB-CBT-05/06/07 timing, FB-MOV-01…11, FB-DLG, FB-CUT, and the new FB-ANM block), Chapter 1 (§2 valve, §4 phases, §6 determinism, §8 event catalog), Chapter 2 (§6 round scheduler, §9 telegraphs, §12 events), Chapter 3 (§5 ability schema, chain inspector), Chapter 4 (§8 follow steering, §10 auto-level), Chapter 5 (§4 tag table incl. `# anim:`, §9 barks, §10 presentation contract), Chapter 7 (§6 slot table and model hooks), Chapter 8 (§8 idle/active regimes, §9 CreatureData), Chapter 9 (§5 quickbar, §11 creator), Chapter 10 (§5 usepoints, §7 bash, §13 profile), Chapter 11 (§3 layers, §10 transition rules), Chapter 12 (§6 `anim` steps, §7 staging & travel-to-mark, §15 handoff), Chapter 13 (§5 sources rule, AC-13.3's absence rule, §15 handoff) · **Consumers:** Chapters 15, 16

## 1. Scope

This chapter delivers the animation layer: **the bridge** — the one-way mapping from the event bus to animation responses — locomotion as one AnimationTree system, combat animation on the round scheduler, ability sequences as data (the signature plasma-torch draw/reignition included), the choreography registry both dialogue and cutscenes fire, procedural lipsync, the model-hook vocabulary for equipment and the creator, usepoint-facing interaction animations, and the mid-contact guard the camera obeys. What is not here: animation *content* (rigs, clips, retarget sets — Chapter 16's import pipeline), VO/music/SFX assets and the audio buses lipsync taps (Chapter 15), camera framing itself (Chapter 11 — this chapter answers "may I cut now?"), and any persistence — **animation state is the purest presentation state in the machine; nothing here crosses a save** (Chapter 13's absence rule, asserted).

Design intent in three sentences: **the bus is the only animator** — every shrug, strike, and stumble is a response to an event that already happened; animation adds *presence*, never *facts* (the comfort-suite rule, now for skeletons). **The simulation never waits for an animation** — ticks resolve on their own clock, telegraphs and impact stagings already own the timing constants (FB-CBT-05/06/07), and animation *targets* those windows rather than commanding them. **One vocabulary end to end** — a `choreo_id` fired from a dialogue tag and one fired from a cutscene step resolve the same registry; a hook named for a head is the same hook for a helmet, a bark's jaw, and a creator preview.

## 2. Position in the machine: the valve's third proof (D-118)

Animation sits with camera and HUD in pure presentation (Chapter 1 §2): it reads the event stream and world-state reads (positions, facing — the same snapshot the camera may read), and it writes **nothing** — no intents, no sim calls, no catalog entries (§13). Golden replays stay byte-identical with animation entirely disabled or perturbed (D-97's property test, animation case — the third proof after camera and HUD). Nothing persists: no field in Chapter 13's payload table names an animation (AC-13.3's absence rule, re-asserted as AC-14.12) — a loaded game re-derives every pose from world state: actors stand where the world says, weapons out when `combat_started` says, downed when the VP record says. The settings profile gates intensity, never information: **reduced-flash** (Chapter 10 §13) swaps hit reactions and impacts to dimmed, shake-free variants of the *same* response — same event, same narration, calmer skeleton (§11).

## 3. The bridge: one mapping table (D-118)

The bridge is a data table from event families to response *kinds* — code owns the four response mechanics (§4–§9); data owns which fires:

| Event family | Response kind | Source |
|---|---|---|
| movement (world-state reads, per frame) | locomotion blend (§4) | FB-MOV |
| `action_resolved` | ability sequence on the actor (§5) | registry by `ability_id` |
| `telegraph_started` | windup overlay spanning to `resolve_tick` (§5) | Ch2 §9 |
| `damage_applied` / `action_resolved.tier` | hit reaction (variant by tier; reduced-flash swaps intensity) | FB-ANM-03 |
| `downed` / `revived` / `actor_died` | downed pose / get-up | §5 |
| `status_applied/expired` | overlay channels (stack-independence: overlays never cancel each other) | §5 |
| `combat_started/ended` | weapon draw/stow sequences | registry (`draw_id` per weapon family) |
| `stance_changed` | idle-set swap (the stance is the mood) | §4 |
| `line_shown` | talk gesture + lipsync (§7) | any speaker |
| `choice_flag_set`, journal, meta events | **none — deliberately** | §13 |
| `save_*`, UI focus, options | **none** | §13 |

Unknown `ability_id` in the registry at authoring time is a lint failure; at runtime the bridge falls back to the family default (a generic strike) and logs — an un-animated ability still plays, because the sim never depended on the animation in the first place.

## 4. Locomotion: one AnimationTree (D-119)

Every actor that moves — leader, followers on their trail anchors (Chapter 4 §8), creatures under the idle/active regimes (Chapter 8 §8), NPCs walking authored patrol points, actors traveling to cutscene marks (§6) — feeds **one locomotion system**: an AnimationTree state machine over a 1D BlendSpace driven by the **speed ratio** `current / runSpeed`, with the walk/run crossover at **FB-MOV-04** (`animSpeed > 0.75`, the KotOR rule) and state-machine crossfades at **FB-ANM-01**. The ratio comes from the same nav-target velocities the movement systems already compute; no per-character locomotion code exists anywhere (arch test). Idles breathe: an idle-variation timer (FB-ANM-02) cycles authored idle additives — weight shifts, tool fidgets — per rig, never mid-motion. Head tracking (FB-MOV-07 limits) turns gazes toward the current speaker during Dialog and the leader during formation follow — a presentation read, zero sim writes. Animation culling rides FB-MOV-06's distance; **combat idles are the stance made visible** — `stance_changed` swaps idle sets, so a Hold-stance fighter *looks* planted before the sheet explains why (R21: the stance set is Aggressive/Ranged/Hold — Ch2 §7's closed vocabulary; "Defensive" was drift).

## 5. Combat animation & the round scheduler (D-120)

Combat animation is scheduled by the **round machine, not the animator**: the director already owns every timing constant that matters — reaction room (FB-CBT-05), impact staging delay (FB-CBT-06, the resolution event → impact frame gap), projectile travel (FB-CBT-07), and telegraph `resolve_tick ≥ tick + 1` (AC-2.13). The bridge targets those windows: an ability sequence is data — `AnimSequenceData{windup, contact_window, recover}` — whose authored frames *land inside* the staging delay and telegraph span; the windup plays under the telegraph bar (same start event), the contact window brackets the impact frame, the recover tails freely (nothing waits for it). **Anchoring, stated explicitly (r22, F-16 — the r20 text left this to inference):** the **windup is anchored at the telegraph's start** — the `telegraph_started` event, i.e. queue-time including FB-CLK-08's latency window — and the **contact window is anchored at the staged impact** (`action_resolved` + FB-CBT-06); the authored `windup_s` is the *nominal* duration and the bridge stretches or truncates windup frames to bridge whatever gap the telegraph span actually has (a longer latency window stretches the windup; a re-queue restarts it), so AC-14.4's "windups span queue→`resolve_tick`" is the law and the authored number is the feel. A precision boundary never decides contact (E-116's epsilon discipline — engine law, adopted r22). **The sim never blocks on an animation**: a property test runs combat with the bridge disabled and asserts a byte-identical event stream. Projectiles and beam sweeps are presentation interpolations between the resolved tick and the impact frame (FB-CBT-07's 500 ms is the travel budget) — the hit is already true in the sim; the plasma merely arrives on time. Overlays (statuses, hit reactions) run on additive channels with tier-scaled intensity and a floor duration (FB-ANM-03) — reduced-flash dims them, never lengthens them.

## 6. The choreography registry (D-121)

Multi-actor set pieces — stunt lines in conversations, cutscene beats, the mutiny's fall — are **`ChoreoData` resources in one registry**: `{id, steps: [{actor_slot, sequence_id, offset_s, mark?}]}`, actor slots resolved by the same presence casting conversations and cutscenes use (Chapter 4 §2 — benched companions do not exist cinematically). The registry is the **one vocabulary both front doors fire**: Dialogue Manager's `# anim: <choreo_id>` tag (Chapter 5 §4) and cutscene `anim` steps (Chapter 12 §6) resolve the same library — a stunt is a stunt wherever it plays. **Travel-to-mark locomotion is choreography** (Chapter 12 §7's handoff): a step with a `mark` walks the actor there through the §4 system, and the settled position restores on cutscene end or ratifies via the terminator's `relocate` — D-107's rule, unchanged. The registry's lint set (Chapter 16's acceptance surface): every `sequence_id` resolves, every `mark` is navmesh-reachable in the authored area, and no choreography writes an actor transform outside its own slot.

## 7. Lipsync: one driver, any voice (D-122)

Lipsync is **amplitude-driven and procedural**: the driver taps the playing voice line — VO file or TTS engine, it does not care which — and drives the jaw bone along the envelope (attack/release smoothing at FB-ANM-04, a silence gate at FB-ANM-05 below which the mouth closes). This is the accessibility dividend: **a fully TTS-run game (D-21/D-29) still lipsyncs**, because the driver reads the audio, not the asset list. Un-VO'd text (FB-DLG-04 pacing) shows the talk gesture with the jaw at rest — subtitle-paced, honest. Authored viseme tracks (per-line phoneme data) are the **content upgrade path, not v1**: the rig interface reserves a viseme channel that the amplitude driver fills today and authored data may fill later, per line, with zero engine change. Barks lipsync too (a VO'd one-liner is a voice line; Ch5 §9), and the DIALOG anchor framing (Chapter 11) holds the speaker whose jaw is moving — lipsync rides the anchors; it never asks the camera for anything.

## 8. Model hooks & appearance (D-123)

Equipment and appearance attach through **one named hook vocabulary**, standardized on the KotOR reference *equipment-slot* language (D-123 rev 2) — one hook per Chapter 7 slot: `hook_head`, `hook_body`, `hook_hands`, `hook_left_arm`, `hook_right_arm`, `hook_implant`, `hook_belt`, `hook_left_weapon`, `hook_right_weapon`, plus `hook_mouth` (the lipsync anchor) — closed by lint. **Slot hooks are not Odyssey model hooks (r22, F-47):** KotOR's own models attach at `headhook`, `rhand`, `lhand`, and `camerahook` (reone `creature.cpp:70-73`); the importer maps them onto the slot vocabulary — `headhook → hook_head`, `rhand → hook_right_weapon`, `lhand → hook_left_weapon` — and `camerahook` is Chapter 11's framing anchor, never an equipment hook. Chapter 7's 9-slot table maps slot → hook one-to-one (F-55's one-canonical-id rule: the hook is derived from the slot id, never declared twice); equipped items reference hooks, **rigs animate, attachments ride** (a helmet never has its own AnimationPlayer — the head bone carries it). Equip/unequip events attach and detach without rig reloads (AC-14.8), weapon draws stow and draw on the hook the item occupies, and the creator's appearance selection (Chapter 9 §11) previews through the same hooks the game will use — what the mirror showed is what the world sees. Two-handed and off-hand states are rig-level flags the bridge sets from equipment events (Chapter 7's choose-better selector is a sim rule; the *pose* is a presentation consequence).

## 9. Interaction animations (Chapter 10's handoff)

The four usepoint-facing interactions — bash, slice (the Torchsword cutting bulkheads), repair, mine recovery — play authored sequences on the leader at the usepoint, entered from the same interaction events Chapter 10 routes. Two rules carry the chapter's weight: **the animation never gates the outcome** (bash is instant success, D-92 rev 2 — the crate opens when the sim says, and the swing frames it), and **breakage is a data variant** (the `stream(container, "bash")` breakage draw picks intact-vs-broken debris choreography — the roll happened once, the shards merely obey). Station service and gate interactions use short generic clips from the same system; prompts themselves are Chapter 10's, rendered by Chapter 9.

## 10. The mid-contact guard (D-124)

Chapter 12's timing rule is owned here: **no authored shot change cuts inside a contact window**. The camera (dialog shot cuts on speaker change, FB-CAM-08; cutscene CUT transitions) asks the bridge before cutting; the bridge answers *clear* or *hold* — the strike's contact window is sacred. Holds are capped at **FB-ANM-06** (0.40 s): past the cap the camera **blends instead of cutting** (Chapter 11's BLEND always existed for this), so cinematic pace degrades gracefully rather than stuttering on a long combo. The guard covers dialogue, cutscenes, and combat framing alike — one rule, one owner, queried — and the contact windows it reads are the same §5 data the impact staging uses (one source: the sequence).

## 11. Accessibility & parity: presence, never facts

Animation obeys the profile (D-96): reduced-flash swaps shake/strobe variants (§2, §5) hot-applied; the jaw driver's gain constants live in the bible where a comfortable-values pass can tune them; idle variety is a comfort feature and honors a "calm rigs" profile field if content asks for one. The parity law is the camera's, restated for skeletons: **animation adds zero information the bus does not carry** — a blind full-playthrough (headless, TTS-only) loses nothing any animation conveys, and CI keeps it honest by running the entire acceptance suite headless where no skeleton exists (AC-14.11). What animation *may* add is presence: a companion's disappointed head-turn on a Dark-side flag choice (the flag is on the bus; the turn is a response), a creature's alert posture on `perception_changed` — flavor on facts, never flavor *as* facts.

## 12. Worked examples — the signature draw & the captain's fall

**(a) The reignition draw.** The plan's named signature: the plasma-torch draw/reignition as data, fired from the `reignition` ability (the chain-inspector canon, Chapter 3 §8):

```gdscript
# anim_sequence.gd instance — registry id "seq.reignition_draw"
{ "id": &"seq.reignition_draw", "rig": &"humanoid_generic",
  "windup_s": 0.5,              # lands inside FB-CBT-05's reaction room — the cast-entry feel
  "contact_window": Vector2(0.5, 0.8),   # the spark catches here; impact frames bracket inside
  "recover_s": 0.7 }             # tails freely — nothing waits on it
```

The same sequence is the `draw_id` the Torch­sword's weapon family plays on `combat_started` — the spark that lights every fight is one asset, fired from two event families.

**(b) `mutiny_captain_fall.tres`** (the cold open's close, fired by the `mutiny_close` step Chapter 12 §12 authored): the captain staggers (`seq.stagger_heavy`, offset 0.0 s), the crew flinch (`seq.flinch_small`, offset 0.3 s, one row per crew slot), the captain drops (`seq.fall_prone`, offset 1.1 s) — three beats, one registry entry, marks none (staging already parked them, D-107). What the player remembers as choreographed drama is four data rows the bridge schedules — and skipping the cutscene still runs the world's truth (D-106): the fall is presence; the flag is fact.

## 13. What this chapter deliberately does not add

**No events.** The catalog (Chapters 1–13) is complete for animation's purposes: every response in §3's table keys off an existing event. The bridge emits nothing — no `anim_started`, no `sequence_ended` — because nothing downstream needs one: narration already rides the source events (D-95), audio syncs to contact windows by reading the same registry (Chapter 15), and the camera asks; it is not told (§10). This absence is itself an acceptance criterion (AC-14.1): the animation layer joins the machine without extending the machine's vocabulary — the valve, proven a third time.

## 14. Acceptance criteria (headless, gdUnit4 — the chapter's definition of done)

- **AC-14.1** Valve: `src/presentation/anim/` imports nothing from `src/sim/`, emits no intents, and adds **zero** catalog events (arch + catalog-diff test); golden replays verify identically with the bridge disabled and with response data perturbed (D-97, animation case).
- **AC-14.2** Mapping completeness: every family in §3's table has a response or an authored "none"; every `ability_id`/`item_id`/`choreo_id` the content references resolves in the registry (lint), and unknown ids at runtime fall back to the family default without error (property test).
- **AC-14.3** Locomotion: one AnimationTree config serves leader, followers, creatures, and travel-to-mark (arch test — no per-character locomotion code); crossover at FB-MOV-04; blends at FB-ANM-01; culling at FB-MOV-06.
- **AC-14.4** Round alignment: contact windows land within FB-CBT-06 of `action_resolved`; telegraph windups span queue→`resolve_tick` (AC-2.13); combat runs with the bridge disabled to a byte-identical event stream (the never-waits property).
- **AC-14.5** Sequences are data: the reignition draw round-trips as an `AnimSequenceData` resource — no per-ability animation GDScript exists (D-04's no-VM rule, animation side; negative arch test).
- **AC-14.6** Choreography: `# anim:` tags and cutscene `anim` steps resolve the same registry ids (same-library test); travel-to-mark settles within mark radius and restores or ratifies per D-107 (property test over the §12 choreography).
- **AC-14.7** Lipsync: the jaw follows the playing voice line's envelope (VO and TTS sources both — driver source-agnostic test); silence below FB-ANM-05 closes the jaw; un-VO'd lines never lipsync.
- **AC-14.8** Hooks: equip/unequip attaches and detaches on the named hook without rig reload; the hook vocabulary is closed (lint); creator previews and world rendering resolve the same hooks (same-resource test).
- **AC-14.9** Interaction: bash/slice/repair/mine-recovery sequences play on the leader at the usepoint and never gate the outcome (bash resolves on the event, frames land after — ordering test); breakage variants follow the persisted draw (D-92 rev 2).
- **AC-14.10** Mid-contact guard: a speaker-change cut inside a contact window waits ≤ FB-ANM-06 then blends (scripted-sequence property test); no cut ever lands inside an authored window.
- **AC-14.11** Presence-not-facts: the full headless suite passes with no skeleton loaded (all ACs of Chapters 1–13 unaffected); reduced-flash swaps intensity variants, never lengths (FB-ANM-03 floor holds).
- **AC-14.12** Saves: no payload field in Chapter 13's table names an animation — fixture scan asserts the absence (AC-13.3's rule, animation case).
- **AC-14.13** Performance: one active AnimationTree per visible actor; no per-frame allocations in the bridge loop (lint); cull re-evaluation amortized at FB-MOV-06's distance.

## 15. Handoff

Chapter 15 receives: the amplitude source lipsync taps (its voice bus), the contact windows as SFX sync points (one registry, both consumers), and the rule that ducking follows the bus, not the lens or the limb. Chapter 16 receives: the authoring surface — sequence/choreography/hook data, the rig and clip import pipeline (FBX/GLTF, retarget, naming conventions, cohesion QA), the lint set (ids resolve, marks reachable, vocabulary closed), and the M-02-style dump discipline if reference animation data ever gets measured. Chapter 13's rule stands asserted, not extended: nothing to persist. Chapters 5, 10, 11, and 12's promises are consumed verbatim — the `# anim:` tag, the usepoint four, the DIALOG anchors, and the scheduling contract land exactly as authored.

## 16. Revision history

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-11-22 | Initial chapter. The bridge as a one-way data-mapped consumer (D-118), one AnimationTree locomotion system on the speed ratio (D-119), combat animation on the round scheduler with data frame windows and the never-waits property (D-120), the choreography registry both front doors fire + travel-to-mark (D-121), amplitude-driven lipsync with TTS parity and the viseme upgrade path (D-122), the one model-hook vocabulary (D-123), the mid-contact guard (D-124), presence-never-facts parity, the reignition draw and `mutiny_captain_fall` worked examples, zero new events (the valve's third proof), 13 acceptance criteria. Feel bible rev 15: FB-ANM-01…06; old §11–§12 renumbered §12–§13. |
| 2 | 2026-11-22 | **R20 consistency pass:** the hook vocabulary renamed to the KotOR reference slot language, one `hook_<slot>` per D-74 slot (D-123 rev 2) — the slash-forms (`hook_arms_l/r`, `hook_weapon_l/r`), `hook_implant_slot`, and Chapter 7's informal `rhand`/`lhand`/`headhook` column are gone, and no slot is hookless. |
| 3 | 2026-11-23 | **Solidarity Engine Phase 0 (R21):** §4 "Defensive fighter" → Hold stance (the closed set). |
| 4 | 2026-11-24 | **r22:** §5 the **windup/contact anchoring** stated — windup anchored at `telegraph_started` (queue-time), contact window at the staged impact, authored `windup_s` nominal (F-16; E-116's epsilon discipline adopted); §8 slot-hooks vs Odyssey model hooks mapped (`headhook`/`rhand`/`lhand`/`camerahook`, F-47) and the one-canonical-id rule cited (F-55). |
