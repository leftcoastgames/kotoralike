# Spec Chapter 15 — Audio

**Status:** authoritative · **Depends on:** `DECISIONS.md` (D-04, D-11, D-21, D-22, D-23, D-29, D-30, D-63, D-65…D-67, D-95, D-96, D-97…D-117, D-118…D-124, D-125…D-131; D-130 rev 2), `00-feel-bible.md` rev 15 (FB-CLK, FB-DLG-01/02/04/06, FB-CBT-05/06/07, FB-MOV-06, FB-CUT-01/03, FB-ANM, and the new FB-AUD block), Chapter 1 (§2 valve & consumers, §6 determinism, §8 catalog), Chapter 2 (§9 telegraphs, §12 combat events), Chapter 3 (§8 chains), Chapter 5 (§4 boundary, §9 barks, §10 presentation), Chapter 7 (§6 hooks, item families), Chapter 8 (§3 AreaData refs, §5 transitions, §8 regimes), Chapter 9 (§3 focus, §12 accessibility), Chapter 10 (§12 narration contract, §13 profile, §14 voice annex), Chapter 11 (§1 camera-agnostic), Chapter 12 (§6 steps, §9 lines, §15 handoff), Chapter 13 (§4 profile-in-save, D-114 migrations), Chapter 14 (§3 mapping table, §5 contact windows, §7 the voice bus lipsync taps) · **Consumers:** Chapter 16

## 1. Scope

This chapter delivers the audio layer: **the mixer** — six buses, profile-owned, hot-applied — **music** as `AudioStreamInteractive` state data with explore↔combat transitions on the bus, **the one voice pipeline** (VO refs with TTS as the floor, loudness parity a CI property), **the SFX cue table** synced to the sim's own windows, **ambience** as per-area beds, **ducking that follows the bus**, narration and prompt audio-cue hooks, cinematic audio under the refs-only rule, cue discipline, and the named design slot: the **reignition sparker**. What is not here: audio *content* (compositions, recordings, sound design assets — Chapter 16's pipeline), the voice-*input* annex (D-22 stays Chapter 10's; its offline engine choice is configuration that never touches this chapter's buses), any persistence — **mixer state derives from the profile at load** (Chapter 13's rule, asserted) — and camera behavior (Chapter 11; cues are camera-agnostic by contract).

Design intent in three sentences: **the bus is the only conductor** — every note, sting, and hum is a response to an event that already fired; audio adds *presence*, never *facts*, the same law the skeleton obeys. **One voice pipeline** — VO when content ships it, TTS when it doesn't, TTS always available (D-21/D-29), both at matched loudness on one bus, because "fully TTS-able" must never mean "second-class loudness". **Sync comes from the sim's own windows** — impact cues land at the contact windows of the one animation registry (Chapter 14's handoff: *one registry, both consumers*), so sound and skeleton agree on when the hit lands without either commanding the other.

## 2. Position in the machine: the fifth pure consumer (D-125)

Audio sits in pure presentation beside camera, HUD, animation, and TTS narration: it reads the event stream and world-state reads, writes nothing, adds **zero new catalog events** (the valve, proven a fifth time — catalog-diff asserted in AC-15.1), and stays out of the replay hash (D-97's property extends: golden replays verify identically with the whole audio layer muted or its data perturbed). The **TTS narration consumer (Chapter 10 §12) is re-homed, not redefined**: its contract — every event narratable, terse and verbose templates, zero sim writes — stands exactly as written; this chapter provides its *transport*, the voice bus, so narration, VO, and barks share one pipeline, one loudness target, and one ducking domain. Nothing persists: no bus in Chapter 13's payload table (fixture-scan assert, the AC-13.3 rule extended), because the mixer is a pure function of the settings profile — load sets volumes from `profile.audio`, mid-session tweaks write the profile, and a save restores the profile it stored (D-116's authority rule does the rest).

## 3. The mixer: six buses, profile-owned (D-126)

| Bus | Carries | Profile field (new, additive) |
|---|---|---|
| `Master` | everything; the comfort limiter lives here | `master_volume` |
| `Music` | AudioStreamInteractive states, stingers | `music_volume` |
| `Ambience` | per-area beds, equipment loops (the torch hum) | `ambience_volume` |
| `Voice` | VO lines, TTS narration + un-VO'd lines, barks — **one bus** | `voice_volume` |
| `SFX` | event cues, impacts, interaction sounds | `sfx_volume` |
| `UI` | menu, quickbar, focus, prompt earcones | `ui_volume` |

The six audio fields join the settings profile additively (schema-grown, D-114's migration chain absorbs old saves) and hot-apply like every other field — no setting waits for a restart (D-96). **Loudness parity is structural**: VO and TTS ride the same bus at the same target (FB-AUD-05's tolerance, CI-checked), so TTS mode is a voice *substitution*, never a volume downgrade. The master bus carries a comfort limiter (§11): no authored cue may slam — sudden-level transients are capped profile-side, not content-side, so content authors cannot accidentally hurt a player.

## 4. Music: state data, bus-keyed transitions (D-127)

Music is authored as **state maps, never scripts**: each area's `AreaData` names a music resource (Chapter 8's ref, resolved here) — an `AudioStreamInteractive` whose states are the area's emotional vocabulary (`explore`, `combat`, optional authored extras like `tension`, `triumph`). The two core transitions are **bus-driven and engine-guaranteed**: `combat_started` crossfades every state to `combat` within FB-AUD-01; `combat_ended` releases back to the ambient state on the same ramp — no scene code, no cutscene flag, no camera read (the D-129 principle applied to music first). Dialog and Cutscene states do not switch music by themselves: conversations ride the explore bed unless the area's map carries a `dialog` state (R21: `MusicStateMap` gains the optional `dialog` state field — `explore`, `combat`, `dialog?`, authored extras; an area without a `dialog` state falls back to `explore`, which is what "the map says otherwise" meant); cutscenes may author a state change as a step (Chapter 12's timeline says *when*), and skip re-runs the cursor's pure function (D-106) — music state after a skip equals music state at the terminator, because both are functions of the same timeline data. Stingers are one-shot cues on the Music bus (§6), not state changes: a victory sting is an event response (`combat_ended{outcome: VICTORY}`), not a new state.

## 5. The one voice pipeline: VO refs, TTS floor (D-130)

Every spoken line resolves through **one pipeline**: if the line carries a VO ref and the profile permits VO, the file plays on the Voice bus; otherwise the line's text goes to TTS at the profile's rate (`tts_rate`, already Ch10's field); a whole-game **TTS mode** is simply VO disabled — same bus, same templates, same pacing laws. **The launch posture is no VO (D-130 rev 2)**: the capability is fully supported and strictly optional per line, but nothing assumes it — **text paces at FB-DLG-04 chars/sec by default (the game assumes a reader, click always advances early), and played audio length binds pacing only when VO/TTS is actually the source**; a zero-VO build needs no audio files to exist for pacing to be correct. **Un-VO'd text paces at FB-DLG-04** (Chapter 5's contract) — TTS length *is* VO length for pacing purposes when TTS is the source. Barks ride the same pipeline (`bark_shown{speaker, key}`, TLK text, per-speaker cooldown FB-DLG-06); Chapter 14's lipsync taps this bus and never knows which source is speaking (the driver's source-agnosticism, now guaranteed end-to-end). Recording pipeline, file naming, and per-line VO metadata are Chapter 16's authoring surface; this chapter owns the contract the recordings must satisfy: one ref per line, loudness-normalized to the bus target, locale-keyed (DM export for conversational prose, TLK for barks and names — Chapter 5 §4's boundary).

## 6. SFX: the cue table, synced to the sim's windows (D-128)

Sound effects are a **data mapping keyed by event** — the audio twin of Chapter 14's bridge table: `combat_started` fires the weapon-draw cue family, `telegraph_started` the windup hum that plays *under* the animation windup, `damage_applied` tier-scaled hit cues, `downed`/`revived` their stings, status applications their loops. **Impact-family cues land at the contact windows of the one animation registry** (Chapter 14's handoff): the cue for `action_resolved` schedules against `AnimSequenceData.contact_window` — the sparker crack *is* the window (§12) — so sound and skeleton share one source of "when", and neither owns the other. Item and ability cues map by id from item/ability data conventions (`sfx_id` fields on content; the registry resolves them — no engine changes to Ch7's schemas). Positional cues emit at **world positions**, not screen positions — a cue's stereo image is a fact about the world (camera-agnostic, Chapter 11's rule: cues never assume framing). Unknown cue ids are lint failures at authoring; at runtime the family default plays and the miss is logged — the same fallback discipline as the animation bridge.

## 7. Ambience: per-area beds, no scripting (D-127)

Ambience is a bed per area (`AreaData`'s ambience ref): looping or layered streams that crossfade on area transition at FB-AUD-02 — the audio continuity of Chapter 8's enter-once contract. The `outdoor`/`ambient` flags choose the bed's layer set (wind vs. hull hum); interior rooms may override via the same style-override pattern Chapter 11 uses for cameras. **Equipment loops live here too**: the Torchsword's lit hum is an ambience-bus loop attached at its `hook_weapon_*` (Chapter 14's vocabulary) — presence audio, positional at the actor, culled by distance, absent the moment the item is unequipped. Ambience never reacts to combat directly — that's ducking's job (§8) and music's job (§4); the bed plays, the mixer shapes it.

## 8. Ducking follows the bus, never the lens (D-129)

The rule arrives from two chapters and is owned here verbatim: **music and ambience duck under voice — keyed on bus events (`line_shown`, `bark_shown`, narration activity), never on camera state, cutscene flags, or animation timing.** Depth is FB-AUD-03, release FB-AUD-04: the dip is fast, the recovery gentle, and both are constants because they are *feel*. Ducking has exactly one trigger family (voice-bus activity) and one exempt bus (UI — an earcone never fights a subtitle). Cutscenes get no special ducking path: their `line` steps emit `line_shown` like every conversation line, and that is the entire mechanism — cinematic audio is the regular pipeline pointed at a stage (Chapter 12's refs-only rule: the timeline says *when*, this chapter says *what file* and *how loud*).

## 9. Narration & prompt audio-cue hooks (Chapter 10's handoff)

The narration contract's audio surface lands here: spoken delivery rides the Voice bus at matched loudness (§5), and **prompt earcones** — short non-verbal cues on the UI bus — mark prompt discovery, focus arrival, and lock/unlock state changes, each with a narration-template twin so no earcone is ever the only signal (D-11's "never forced", audible edition: every sound has a visible/narratable counterpart). Screen-reader mode's prompt reads (Chapter 9 §12) sequence after the earcone, never instead of it — cue then speech, one cause, two channels. The settings screen obeys its own contract: every profile change (volume sliders included) is narrated and confirmed with a UI cue, so a player can hear the mixer they are shaping.

## 10. Cinematic audio (Chapter 12's handoff)

Cutscene steps carry refs; this chapter makes them sound: `line` steps play VO-or-TTS with ducking (§8); `fade` steps may carry a whoosh or sting ref (Music bus, one-shot); the terminator may carry its hit. **Skip is audio-pure too**: D-106's cursor purity means a skipped cutscene's audio state equals the terminator's — voices stop, ducking releases, the stinger does not play, music returns to the area state, all as one atomic consequence of the same pure function the visuals obey. Interrupts (D-109's `force_combat`) hand audio to `combat_started` on the same ramp as every other fight — an ambush sounds like an ambush because it *is* one.

## 11. Accessibility & comfort: presence, never facts

Audio's parity law mirrors the skeleton's: **no fact may live only in a sound** — every voice line has text by construction (lines *are* text first, D-63 discipline), every cue family has a visible or narratable twin (§9), and a deaf full-playthrough loses zero information. The inverse holds for blind players: TTS narration is complete over the catalog (D-95's lint) and rides the same bus VO does. The **comfort limiter** on Master caps sudden transients; **reduced-flash extends to sound**: the profile dims high-intensity cue variants (the same tier-scaled intensity data the animation bridge reads — one intensity field, two consumers), never lengthens them. TTS rate applies uniformly to narration and un-VO'd lines; loudness parity (FB-AUD-05) is a CI property with the tolerance written in the bible, because "accessible by default" (D-96) that cannot be tested is a wish.

## 12. Worked example — the reignition sparker (the named design slot)

The plan names one sound: the sparker that lights the plasma torch. The full chain, every link a consumer of something the machine already produced:

```text
telegraph_started{actor, ability: reignition, resolve_tick}   → windup hum (SFX, positional at actor)
   plays under seq.reignition_draw's windup (0.5 s)           → neither commands the other
contact_window [0.5, 0.8] of the ONE registry                  → the crack: sparker strike (SFX)
torch armed → hook_weapon_* attach (Ch14 §8)                   → lit hum loop (Ambience, positional)
combat_started → draw cue family + music → combat (FB-AUD-01)  → the spark that lights every fight
```

Four buses, one window, zero new events: what the player remembers as the signature sound is a cue table row keyed to a registry window the animation chapter already owns. The mutiny cold open exercises the rest: stinger on the opening `fade`, the mutiny area bed, VO lines under FB-AUD-03 ducking, bark stings from the crew — and a skip that lands the audio exactly where the terminator says, silently and instantly.

## 13. What this chapter deliberately does not add

**No events, no intents, no persistence.** Zero new catalog events (the fifth consumer joins without extending the vocabulary — asserted, not hoped); the voice-*input* annex (D-22) remains Chapter 10's v1.5 surface and adds no audio-side hooks here beyond "its engine is configuration"; nothing crosses a save — bus states are derived from the profile at load, mid-session changes write the profile, and D-116's authority rule decides which profile a restore sees. The absence is the point: the loudest layer in the game is also the quietest citizen of the machine.

## 14. Acceptance criteria (headless, gdUnit4 — the chapter's definition of done)

- **AC-15.1** Valve: `src/presentation/audio/` imports nothing from `src/sim/`, emits no intents, adds zero catalog events (arch + catalog-diff); golden replays verify identically muted and with cue data perturbed (D-97, audio case).
- **AC-15.2** Mixer: six buses exactly; the six profile fields hot-apply without restart; a loaded save restores bus gains from the stored profile only (fixture scan asserts no audio field in any payload section).
- **AC-15.3** Loudness parity: VO and TTS renders of the same line land within FB-AUD-05's tolerance on the Voice bus (CI property over the fixture line set).
- **AC-15.4** Music: `combat_started` reaches the `combat` state within FB-AUD-01, `combat_ended` releases on the same ramp — from any state, in any game mode (scripted-bus property test); per-area refs resolve (lint).
- **AC-15.5** Ambience: area transitions crossfade beds within FB-AUD-02; `outdoor`/`ambient` flags select the layer set; equipment loops attach/detach with equip events and cull by distance.
- **AC-15.6** Cue table: every content-referenced `sfx_id` resolves in the registry (lint); unknown ids at runtime play the family default and log (property test).
- **AC-15.7** Contact-window sync: impact-family cues schedule against the animation registry's `contact_window` — the sparker fixture lands inside `seq.reignition_draw`'s window (one-registry test; no second timing source exists).
- **AC-15.8** Ducking: keyed on `line_shown`/`bark_shown`/narration activity only — never on camera, cutscene, or animation state (negative tests over each); depth/release per FB-AUD-03/04; skip releases ducking atomically.
- **AC-15.9** Voice pipeline: un-VO'd lines fall through to TTS at profile rate; whole-game TTS mode plays identical pacing laws (FB-DLG-02 reads actual duration when audio is the source); **zero-VO builds pace identically** — FB-DLG-04 reading estimates, no audio files required (D-130 rev 2); barks ride the Voice bus; the lipsync driver sees one bus regardless of source (Ch14 assert re-run).
- **AC-15.10** Camera-agnostic: positional cues' stereo image derives from world position and listener transform only — the same event renders consistently across follow cam, dialog shots, and cutscene layers (framing-independence test).
- **AC-15.11** Cue discipline: no cue exceeds FB-AUD-06's concurrent-instance cap; retrigger policy replaces stacks; the comfort limiter caps transients; reduced-flash swaps dimmed intensity variants, never lengths.
- **AC-15.12** Presence-never-facts: every cue family has a visible or narratable twin (lint against Ch10's template registry); no fact lives only in a sound (deaf-run parity: full suite passes with the SFX/UI/Ambience buses muted).
- **AC-15.13** Performance: cue pools with zero per-frame allocations (lint); beds and music stream; voice lines preloaded at line-display time, never at speak time.

## 15. Handoff

Chapter 16 receives: the authoring surface — cue tables and the registry id discipline, music state maps per area, ambience bed sets, the VO recording pipeline (naming, normalization to the bus target, locale keying), earcone pairs with their narration twins, the lint set (ids resolve, refs valid, templates complete, parity gates), and the imported-asset cohesion QA that keeps purchased sound libraries coherent with authored ones. Chapter 10's narration contract and D-22's annex stand consumed, not extended; Chapter 14's registry stands as the one timing source both consumers read. Nothing persists, per Chapter 13 — asserted again in AC-15.2. After Chapter 16, the O-05 ladder is the content pipeline's own: areas, dialogue, trees, encounters — the machine is complete; what remains is filling it.

## 16. Revision history

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-11-22 | Initial chapter. The fifth pure consumer with zero new events (D-125), six profile-owned buses with structural loudness parity (D-126), music as bus-keyed state data on AudioStreamInteractive (D-127), the cue table synced to the one registry's contact windows (D-128), ducking that follows the bus never the lens (D-129), the one voice pipeline with TTS as floor (D-130), ambience beds + cue discipline + the comfort limiter (D-131), narration/prompt earcone hooks, cinematic audio under refs-only and skip purity, the reignition sparker worked example, 13 acceptance criteria. Feel bible rev 15: FB-AUD-01…06; old §12–§13 renumbered §13–§14. Settings profile grew six additive audio fields (migration-safe, D-114). |
| 2 | 2026-11-22 | **User override (R19, D-130 rev 2):** the launch posture is **no VO** — the capability stays fully supported and strictly optional per line, but pacing no longer assumes it: FB-DLG-04 reading estimates are the default, click always advances early, and played audio length binds pacing only when VO/TTS is actually the source (bible rev 15). §4's pipeline paragraph and AC-15.9 updated; the recording contract (one ref per line, loudness, locale keying) is unchanged. |
| 3 | 2026-11-23 | **Solidarity Engine Phase 0 (R21):** §4 `MusicStateMap` gains the optional `dialog` state field. |
