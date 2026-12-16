# Spec Chapter 0 — The Feel Bible

**Status:** authoritative · **Owner:** design · **Consumers:** every other chapter, the `FeelConstants` autoload, all content data

## 0. Purpose and contract

The feel bible is the single source of truth for every tunable constant that makes the game *feel* like KotOR. It exists so that "make it feel like KotOR" is a **data file**, not scattered magic numbers or tribal memory.

Contract:

1. Every constant has an `FB-XXX-nn` ID. Code accesses values through the `FeelConstants` autoload by ID — no magic numbers anywhere in simulation or presentation code. A CI lint fails any PR that introduces a numeric literal where a feel constant exists.
2. Durations are stored **in ticks** where the simulation consumes them (1 tick = 3.0 s, FB-CLK-01); seconds appear only in this document and at the presentation edge. **The ms-rescale family (FB-CBT-02/04) is the declared exception** (R21; r22 drops FB-CBT-03 — removed, see §3): these are sim-relevant *millisecond* constants consumed at arbitration staging — a `1500 ms` item-use rescale maps to "the item's use resolves at the arbitration stage of the **next tick**" (the window straddling the current tick's boundary defers the resolution), and a window smaller than the remaining tick fraction defers to that fraction. The mapping is stated here so 3 s ticks and ms rescales never collide silently; FB-CBT-05/06/07 remain presentation-staging ms and stay outside this rule.
3. Every value carries a provenance code and a status. Nothing is edited in place — changes append a revision row so tuning history survives.
4. The machine-readable companion of this document is `examples/feel_constants.json`; the JSON is generated *from* this document, never the reverse — mechanically, by `scripts/gen_feel_constants.py` (a hand edit to the JSON is a build failure). When they disagree, this document wins and the JSON is regenerated. **Scope of the projection:** every constant row emits a JSON entry; §6's FB-INP is a *binding table* (document-only) except the rows that carry machine-consumable constants — FB-INP-11/12/13 — which are included; pure key mappings are not.

## 1. Provenance codes

| Code | Meaning |
|---|---|
| `R1` | From **reone** (GPL — reference only; behavior fact, not copied code) |
| `R2` | From **KotOR.js** (GPL — reference only) |
| `R3` | From **xoreos** (GPL — reference only) |
| `SW` | Contemporary documentation (StrategyWiki pages; manual where reachable) |
| `M` | **To be measured** from our own KotOR 1/2 Steam installs — recipe in §13 |
| `D` | **Designed by us** — cites a `DECISIONS.md` ID |
| `A` | Accessibility standard (WCAG / platform HIG) |

Statuses: `locked` (decision-backed, don't touch) · `tunable` (safe to adjust in playtest) · `pending` (measurement or design needed) · `default` (mirrors a DECISIONS `default` — a named, revisitable design default) · `removed` (superseded value; the row stays for history and **must not be read**) · `watch` (a suffix qualifying `locked`: CI-watched — the value is fixed but a harness cell asserts its consequences). Parenthetical qualifiers on `locked` (`behavior`, `design`) say *why* it is locked. Revision rounds (R6…R20) never appear in the Provenance column — provenance names **sources** only; which round changed a row is §14's history, exclusively.

## 2. Clock (FB-CLK)

| ID | Constant | Value | Provenance | Status |
|---|---|---|---|---|
| FB-CLK-01 | tick duration | **3.0 s** | D (D-09) | locked |
| FB-CLK-02 | ticks per round | **2** | D (D-09) | locked |
| FB-CLK-03 | round duration | 6.0 s (derived) | D (D-09) | locked |
| FB-CLK-04 | battery recharge, combat | **6 ticks** (18 s) | D (D-09, D-14) | locked |
| FB-CLK-05 | battery recharge, out of combat | **2 ticks** | D (D-15) | locked |
| FB-CLK-06 | battery visual segments | 6 (1 fills per combat tick; 3 per explore tick) | D (D-15) | locked |
| FB-CLK-07 | battery on combat entry | snap to FULL | D (D-16) | locked, watch |
| FB-CLK-08 | command latency (intent accepted → sim resolution of that action) | default **0.5 tick** (R21: the latency window defers *sim resolution*, not animation start — the action enters the queue and resolves at the arbitration stage following the window; KotOR's actual shuffle is ~1–1.5 s to half-round, so 1 full tick ≈ 3 s pre-action float was nearly double the reference); `0` = modern snappy, `0.5` = authentic | D | tunable |
| FB-CLK-09 | tactical auto-pause | fires on round-boundary ticks only — **`(tick_index − combat_start_tick) % 2 == 0`**, combat-local alignment (r22 fix: the r20/R21 row's global parity `tick_index % 2 == 0` contradicted D-142's "never on global parity" ruling; the engine already implements combat-local), between ticks; **r50 (D-153): perception combat entry also pauses once ("enemy spotted"), and the round/entry pauses release on SPACE only — the D-23 input-release edge is gone (E-191: paused intents ingest without a clock)** | D (D-23, D-142, D-153) | locked |
| FB-CLK-10 | physics step rate | **60 Hz fixed** — the input-sampling and perception-sweep cadence of the determinism envelope (D-150: one physics step = the atomic input/perception sample; movement resolves continuously between tick boundaries) | D (D-150) | locked |
| FB-CLK-11 | stealth detection cadence | **6 ticks** (18 s ≙ 3 rounds — the battery-recharge length, D-148 rev 2, user-ruled 2026-11-24: one roll per window, "otherwise a stealther will be guaranteed to be spotted in short order no matter what"; noise events force an immediate off-cadence check, Ch2 §4.6) | D (D-148 rev 2) | locked |

Background (why 3 s): KotOR's *combat round* is 3 s (reone `kDuration = 3.0f`; xoreos `kCombatRoundLength = 3000` ms; KotOR.js `ROUND_LENGTH = 3000`), and its full d20 cycle is 6 s. Our round is the 6 s cycle with two 3 s ticks. Movement is never quantized — only actions are.

## 3. Combat timing (FB-CBT)

| ID | Constant | Value | Provenance | Status |
|---|---|---|---|---|
| FB-CBT-01 | action queue capacity (per combatant, HUD-visible) | **4 slots** | R1, SW | tunable |
| FB-CBT-02 | cast/power animation entry | 500 ms | R1 | tunable |
| FB-CBT-03 | ~~weapon-switch entry~~ | removed (r22 — D-74 rev 2 forbids equip in combat, so the entry rescale has no live path; F-46) | — | removed |
| FB-CBT-04 | item-use round rescale | 1500 ms — live: in-combat item use (medpacs, stims) rescales per §0 rule 2's tick-mapping | R1 | tunable |
| FB-CBT-05 | reaction room (minimum gap after an action before reactions) | 500 ms | R1 | tunable |
| FB-CBT-06 | impact staging delay (resolution event → visual impact frame) | **1500 ms** | R1-derived + D | tunable |
| FB-CBT-07 | projectile travel delay | 500 ms | R1 | tunable |
| FB-CBT-08 | engine kill-bonus | **none** — on-kill extra actions exist only as ability data (`grant_action` on an on-kill trigger) | D (D-38 rev 2) | locked |
| FB-CBT-09 | difficulty damage scale (enemy→party) | 0.5 / 1.0 / 1.5 (story/standard/tactical) | SW + D (D-23) | tunable |
| FB-CBT-10 | active party size | **ceiling 3** (solo cold open; 1–3 during play — D-28 rev 2) | R1, SW + D (D-28 rev 2) | locked |
| FB-CBT-11 | attacks per tick, default | **1** — every combatant attacks on each arbitration tick (2 per 6 s round; D-142). **Declared deviation (r22, F-05):** KotOR ships multi-attack rounds at the levels it is balanced for (manual: Speed powers "+1/+2 attack per round"; Flurry) — the fixed one-attack baseline is *our* design under D-142, not the reference's cadence law; extra actions exist only through `grant_action` data. Listed in research §2's deviations table | D (D-09, D-142) | locked |
| FB-CBT-12 | melee engage range (attack intent auto-approaches until within) | **[M]** target ~2.0 m | M-07 | pending |
| FB-CBT-13 | MOS damage ladder | fail miss · MOS 0–2 = 1.0× · 3–5 = 1.5× · ≥6 = 2.0× | D (D-31) | locked |
| FB-CBT-14 | dice | **3d6** + modifiers vs DC | D (D-31) | locked |
| FB-CBT-15 | selection distance (click-target max) | 16.0 m | R1 | tunable |
| FB-CBT-16 | defense | **no Defense stat** — the defender's best of the declared `defense_stats` pair IS the DC (raw stat value, no base 10) | D (D-34 rev 2) | locked |
| FB-CBT-17 | +MOS stacking | **uncapped**, additive across all sources (harness watches stacked-roll distributions) | D (D-36 rev 2) | locked |
| FB-CBT-18 | initiative | 3d6 + best of (Interpersonal, Musical) − 10, once per combat, ID tiebreak | D (D-37 rev 2) | locked |
| FB-CBT-19 | threat decay | ×0.90 per tick | D (D-42) | tunable |
| FB-CBT-20 | threat weights | damage 1.0/pt · heal 0.5/pt · proximity +1/tick within 10 m | D (D-42) | tunable |
| FB-CBT-21 | party VP formula | 20 + 5×(level−1) + 2×Physical | D (D-43) | default |
| FB-CBT-22 | downed auto-revive (post-combat) | 25% VP | D (D-41) | tunable |
| FB-CBT-23 | AoE fail-tier damage | 50% of base, minimum 1 — **the KotOR save-for-half analog, documented intent (r22, F-26):** a missed single-target swing deals nothing while a failed area attack still deals half, exactly the asymmetry the reference's Reflex-save grenades create; deliberate, not drift | D (D-40) | tunable |
| FB-CBT-24 | grenade default radius | 3.0 m (per-item override) | D (D-40) | tunable |
| FB-CBT-25 | friendly fire (player AoE) | ON | D (D-40) | tunable |
| FB-CBT-26 | stat scale | d20-like: creation 8–18 point-buy (base 8), growth beyond; **roll bonus = stat − 10; stat-as-defense = raw value** | D (D-33 rev 2) | locked |
| FB-CBT-27 | grenade contest | thrower rolls 3d6 + (Spatial − 10) + item accuracy vs each target's best dodge stat as DC (default [Spatial]) | D (D-40 rev 2) | tunable |
| FB-CBT-28 | ranged stance band | ~8 m (the RANGED policy's plant-feet band — D-147's four stances keep the constant) | D (D-39; D-147) | tunable |
| FB-CBT-29 | grant_action rate limit | once per source ability per round | D (D-50) | locked |
| FB-CBT-30 | support-stance heal threshold | **0.90 VP** — the SUPPORT policy uses a medical item on any ally below this fraction (D-147, user-ruled 2026-11-24: "medpacks on allies below 90% health"); item-type-specific conditions for other types live in Ch7 §8's family-condition table | D (D-147) | locked |

On FB-CBT-06: in KotOR the first attack of a round lands at half-round (1.5 s in). We reproduce this **at the presentation layer** — the sim resolves on the tick boundary, and the animation bridge stages the impact frame ~1.5 s later, syncing the swing's contact to the already-computed result. The KotOR pre-swing shuffle is this exact mechanism with no staging discipline; ours is deliberate and knob-adjustable. Sim events (armed-state flips, damage numbers) emit at the tick; HUD may delay their reveal to match staged impact via the same constant.

## 4. Movement & locomotion (FB-MOV)

| ID | Constant | Value | Provenance | Status |
|---|---|---|---|---|
| FB-MOV-01 | walk speed | **1.0 m/s** | **U r47 (user ruling 2026-11-25)**: the animation-reference walk speed; **M-01 closed by ruling** — walk is cutscene/travel-to-mark locomotion, never the player's default | locked |
| FB-MOV-02 | run speed | **6.0 m/s** | **U r47 (same ruling)**: the animation-reference run speed; **the player's default movement** | locked |
| FB-MOV-03 | acceleration/deceleration multiplier | 2.5 | R2 | tunable |
| FB-MOV-04 | walk/run animation crossover | animSpeed > 0.75 (animSpeed = current / runSpeed) | R2 | tunable |
| FB-MOV-05 | party follow distance | 5.0 m | R1 | tunable |
| FB-MOV-06 | animation half-rate distance | 50 m — beyond this, distant actors animate at half rate (KotOR.js ModuleCreature.ts:641-646); **renamed r22 (F-33): it is a half-rate switch, never a cull — the reference never pops actors out** | R2 | tunable |
| FB-MOV-07 | head-tracking limits | ±π/6 horizontal, ±π/3 vertical | R2 | tunable |
| FB-MOV-08 | turn rate (in place, while moving) | **[M]** | M-06 | pending |
| FB-MOV-09 | follower rubber-band teleport threshold | 12.0 m from formation anchor | D (Ch.4 §8) | tunable |
| FB-MOV-10 | follower stuck window | **1.5 s** no nav progress → repath; persistent to **3 s** → teleport (r22, F-10: was "3 ticks" = 9 s — reone re-plans continuously, `followleader.cpp:32-34`, path kept ~1 s; a 9 s stuck window is an eternity the reference never approaches) | D (Ch.4 §8) | tunable |
| FB-MOV-11 | trail formation lateral offsets | follower 1 +1.2 m left-trail · follower 2 −1.2 m right-trail | D (Ch.4 §8) | tunable |

Values live in KotOR's own **data tables, cited per engine (r22, F-34):** KotOR.js reads `creaturespeed.2da` columns `walkrate`/`runrate`; reone reads `appearances.2da` columns `walkdist`/`rundist` (creaturespeeds.cpp → appearances.2da — same discipline, two tables; cite both when a value disagrees). The dump (M-01) will populate these with per-creature-type rows; the table below the JSON carries the player-character baseline and per-type overrides.

## 5. Camera (FB-CAM)

Per-style values live in KotOR's `camerastyle.2da` (`distance, pitch, height, viewangle, tiltup, tiltdown, turn rates`) and will be dumped wholesale (M-02) into our own `CameraStyle` resources — same schema discipline, our values.

| ID | Constant | Value | Provenance | Status |
|---|---|---|---|---|
| FB-CAM-01 | follow-camera defaults (distance/pitch/height/FOV) | **[M]** per style | M-02 | pending |
| FB-CAM-02 | orbit | yaw-only; keyboard rotation accelerates 1.0 → 2.5 rad/s | R1 | tunable |
| FB-CAM-03 | collision | line-of-sight pull-in to obstruction point | R1 | locked (behavior) |
| FB-CAM-04 | shoulder offset (follow cam lateral bias) | **[M]** | M-03 | pending |
| FB-CAM-05 | dialog shot: over-the-shoulder close | eye offset ≤ 1.0 m, slight height bias toward speaker | R1 | tunable |
| FB-CAM-06 | dialog shot: far wide | behind the listener, both subjects framed | R1 | tunable |
| FB-CAM-07 | dialog shot: two-shot "Both" (default) | lateral offset = min(2.25 × distance, 4.0 m), side-on | R1 | tunable |
| FB-CAM-08 | dialog cut behavior | hard cut on speaker change (no blend) | R1 | tunable |
| FB-CAM-09 | zoom limits | **[M]** | M-03 | pending |
| FB-CAM-10 | follow smoothing / deadzone (position lag) | **[M]** target ~0.15 s | M-12 | pending |
| FB-CAM-11 | manual-orbit decay | no decay while stationary; ease-back 1.0 s once moving | D (D-100) | tunable |
| FB-CAM-12 | zoom steps | 4 discrete steps within FB-CAM-09's limits | D (D-100) | tunable |
| FB-CAM-13 | combat framing | widen one zoom step on combat entry; revert at VICTORY | D (D-101) | tunable |

## 6. Controls (FB-INP)

KotOR 1 PC defaults (SW), kept as the "classic" preset; our controller-first default uses the modern mapping. Both ship; default choice is **O-01** (open).

| ID | Binding | KotOR classic (SW) | Our controller-first default |
|---|---|---|---|
| FB-INP-01 | movement | W/S forward/back, **Z/C strafe** | WASD + mouse orbit (PC) · left stick move, right stick camera (pad/touch) |
| FB-INP-02 | camera pan | A/D | right stick / mouse edge |
| FB-INP-03 | pause | Space | Start/Options/Space |
| FB-INP-04 | leader cycle | Tab | D-pad up / Tab |
| FB-INP-05 | solo mode | V | D-pad down / V |
| FB-INP-06 | action activate 1–3 | keys 1/2/3 | face buttons + quickbar paging (shoulders page, triggers bank) |
| FB-INP-07 | friendly power / medical / other item / mine | keys 4/5/6/7 | quickbar banks |
| FB-INP-08 | interact/default action | R / left-click | A button / click / tap |
| FB-INP-09 | menus | J L K O P I U M | radial or Select+face; hotkeys stay on PC |
| FB-INP-10 | stealth toggle analog | G | quickbar slot |
| FB-INP-11 | remapping | full, at runtime (InputMap) | full, all devices (D-11) |
| FB-INP-12 | touch minimum target | — | 44 px / 9 mm (A) |
| FB-INP-13 | hold vs toggle | — | per-binding option, toggle default (A) |
| FB-INP-14 | hostile target cycle (next/previous) | **Q / E** | D-pad left/right · mouse wheel · click · tap |
| FB-INP-15 | flourish (emote) | **X** | d-pad right / X on pad (r22, F-36: the KotOR PC defaults the table skipped) |
| FB-INP-16 | tooltips toggle | **T** | hold Y / triangle (r22, F-36) |
| FB-INP-17 | quick save / quick load | **F4 / F5** | pause-menu tabs (r22, F-36) |
| FB-INP-18 | **disengage (cancel combat)** | **F** — untargets the current enemy **only**; combat does not end and pursuit continues (D-149, user-ruled 2026-11-24: the KotOR button, not an invention) | B / circle — same semantics (r22) |

## 7. Dialogue & UI pacing (FB-DLG, FB-UI)

| ID | Constant | Value | Provenance | Status |
|---|---|---|---|---|
| FB-DLG-01 | minimum node duration (floor) — **binds only when VO/TTS is the duration source** (R21 re-scope: un-VO'd reading-paced lines never hit a 10 s floor; a 100-char line at 20 cps reads in 5 s and stays 5 s — reading-first stays floor-free in the zero-VO posture) | 10.0 s | R1, D (D-130 rev 2) | tunable |
| FB-DLG-02 | node duration rule | max(reading estimate (FB-DLG-04), node `Delay`, played audio length when VO/TTS is the source, FB-DLG-01 floor) — **the same rule with FB-CUT-03's floor governs cutscene `line` steps** (D-130 rev 3) | R1, D (D-130 rev 2/3) | locked (behavior) |
| FB-DLG-03 | reply selection hotkeys | 1–9, full-sentence numbered options | R1 | locked (behavior) |
| FB-DLG-04 | subtitle chars/second — **the default pacing law** (no-VO posture) | **20** provisional (M-05 refines) — user-set at R20; matches the broadcast subtitling norm (Netflix adult-programming ceiling 20 cps; r22/F-29: the BBC guideline is 160–180 *words per minute* and publishes no cps figure — the Netflix number stands alone) | D (user) · SW · M-05 | tunable |
| FB-DLG-05 | bark bubble duration | **[M]** | M-05 | pending |
| FB-DLG-06 | bark cooldown (per speaker) | 6.0 s **wall-clock** (the presentation clock, which runs while Dialog freezes the sim ticks; ≡ 2 combat ticks when in combat) — the sim's reaction sweep proxies it at 2 ticks and suppresses only the *bark* (`bark_suppressed` telemetry; the rule's effects land regardless — E-107, adopted r22). Bark variants draw from `stream(npc, "bark")` — seeded, replay-stable | D (D-66) | tunable |
| FB-UI-01 | party bar placement/size (fractions of viewport) | **[M]** (three bars, portraits, FP/battery readouts) | M-04 | pending |
| FB-UI-02 | action queue slot count | 4 (matches FB-CBT-01) | R1 | tunable |
| FB-UI-03 | quickbar slots (immediate invoke) | 7 actions (FB-INP-06/07); "immediate" = the press **commits** the intent at once, no menu — resolution is still valve-disciplined (Ch9 §5) | SW + D (D-68) | tunable |
| FB-UI-04 | minimap | present (KotOR 1 has one); full map on M/menu | R1, SW | locked (behavior) |
| FB-UI-05 | UI scale slider | 75–150% (A) | A | tunable |
| FB-UI-06 | tooltip / focus delay (hover == focus) | 0.30 s | D (Ch.9 §3, D-72) | tunable |
| FB-UI-07 | HUD lerp duration (bars toward phase-9 targets) | 0.15 s | D (Ch.9 §2) | tunable |
| FB-CRD-01 | inline-credit minimum display (a credit counts as seen only after the full hold) | 2.5 s (R21: was `credit_queue.gd`'s hardcoded MIN_DISPLAY_S — the bible's no-magic-numbers contract now owns it) | D (Ch.16 §12) | tunable |
| FB-CRD-02 | inline-credit queue capacity (overflow drops P3 first, re-arming) | 3 credits (R21: was the hardcoded QUEUE_CAP) | D (Ch.16 §12) | tunable |

## 8. Interaction (FB-INT)

| ID | Constant | Value | Provenance | Status |
|---|---|---|---|---|
| FB-INT-01 | interact radius (leader↔usepoint, prompt activation) | **[M]** target ~3.0 m | M-11 | pending |
| FB-INT-02 | prompt fade-in | 0.10 s | D (Ch.10 §4) | tunable |
| FB-INT-03 | ~~environment-check attempt cost~~ | removed (rev 8 — D-91 rev 2: thresholds, nothing to re-roll) | — | removed |
| FB-INT-04 | ~~default check retry cap~~ | removed (rev 8 — D-91 rev 2) | — | removed |
| FB-INT-05 | bash noise radius (perception ping, both directions) | 12.0 m | D (D-92) | tunable |
| FB-INT-06 | prompt facing cone | ±60° from usepoint | D (Ch.10 §4) | tunable |
| FB-INT-07 | bash break chance (per `bash_breaks` item; per-item override) | 0.50 | D (D-92 rev 2) | tunable |

## 9. Cutscenes (FB-CUT)

The sequencer's tunables (Chapter 12). Cinematic durations are presentation-edge seconds — the timeline's *steps* are data; only these pacing constants are shared.

| ID | Constant | Value | Provenance | Status |
|---|---|---|---|---|
| FB-CUT-01 | fade to/from black | **[M]** target 0.5 s | M-13 | pending |
| FB-CUT-02 | letterbox ease (cutscene entry/exit) | **[M]** target 0.35 s | M-13 | pending |
| FB-CUT-03 | `line`-step duration floor (under FB-DLG-02's max() rule, **reading estimate included** — D-130 rev 3; dialog's floor is FB-DLG-01's 10 s) | 3.0 s | D (D-104, Ch.12 §9; D-130 rev 3) | tunable |
| FB-CUT-04 | skip hold-to-confirm | 0.5 s | D (D-108) | tunable |
| FB-CUT-05 | non-skippable length ceiling (lint; COLD_OPEN exempt) | 120 s | D (D-108) | tunable |

## 10. Progression (FB-PROG)

| ID | Constant | Value | Provenance | Status |
|---|---|---|---|---|
| FB-PROG-01 | XP threshold to next level | level × 1000 (cumulative L×(L−1)×500) | SW, R1 | default (D-27) |
| FB-PROG-02 | level cap | 20 | SW | default (D-27) |
| FB-PROG-03 | companion XP share | 80% | SW | default (D-27) |
| FB-PROG-04 | abilities gained per level | **1** (classless trees, D-26) | D (D-26) | locked |
| FB-PROG-05 | tree crossover availability | mid/high tiers only, no prerequisite chains into donor tree basics | D (D-26) | locked (design) |
| FB-PROG-06 | stat point buy (creation) | **30 points**, 8 stats, base 8, cap 18; cost 1/pt to 14 · 2/pt at 15–16 · 3/pt at 17–18 | SW + D (D-46) | default |
| FB-PROG-07 | stat growth | +1 chosen stat at levels 4/8/12/16/20 (5 by cap; max single stat 23) | D (D-47) | default |
| FB-PROG-08 | respec | **none in v1** (builds are the content) | D (D-52) | default |
| FB-PROG-09 | companion auto-level | **OFF by default** (opt-in; spends along `recommended_for`, banks ineligible picks) | D (D-56 rev 2) | default |

## 11. Animation (FB-ANM)

The bridge's tunables (Chapter 14). Locomotion timing beyond the crossover lives in FB-MOV (FB-MOV-04 owns walk/run); combat window constants live in FB-CBT (FB-CBT-05/06/07 own reaction/staging/travel) — this block is the presentation-only family.

| ID | Constant | Value | Provenance | Status |
|---|---|---|---|---|
| FB-ANM-01 | locomotion state blend (crossfade) | 0.20 s | D (Ch.14 §4) | tunable |
| FB-ANM-02 | idle variation period (mean; per-rig spread authored) | 12.0 s | D (Ch.14 §4) | tunable |
| FB-ANM-03 | hit-reaction duration floor (reduced-flash dims, never lengthens) | 0.35 s | D (Ch.14 §5) | tunable |
| FB-ANM-04 | lipsync jaw attack / release | 0.05 s / 0.10 s | D (Ch.14 §7) | tunable |
| FB-ANM-05 | lipsync silence gate (below = jaw closed) | −40 dB | D (Ch.14 §7) | tunable |
| FB-ANM-06 | shot-cut mid-contact hold cap (then the camera blends) | 0.40 s | D (D-124) | tunable |

## 12. Audio (FB-AUD)

The audio layer's tunables (Chapter 15). Music structure lives in per-area state-map data; these are the mixer's shared feels.

| ID | Constant | Value | Provenance | Status |
|---|---|---|---|---|
| FB-AUD-01 | music state transition (explore↔combat, any state) | 1.2 s crossfade | D (Ch.15 §4) | tunable |
| FB-AUD-02 | ambience bed crossfade (area transition) | 2.0 s | D (Ch.15 §7) | tunable |
| FB-AUD-03 | ducking depth (music/ambience under voice) | −12 dB | D (Ch.15 §8) | tunable |
| FB-AUD-04 | duck release (recovery ramp) | 0.8 s | D (Ch.15 §8) | tunable |
| FB-AUD-05 | VO↔TTS loudness parity tolerance (CI property) | ±1.5 LU | D (Ch.15 §5) | tunable |
| FB-AUD-06 | cue concurrent-instance cap (per cue id) | 3 | D (Ch.15 §11) | tunable |

## 13. Measurement protocol (fills every `[M]` above)

Runs against the user's own Steam installs of KotOR 1 & 2. Outputs land in the git-ignored `/reference/` workspace; only transcribed values with this protocol's recipe IDs enter the feel bible.

**M-01 — walk/run speeds. CLOSED by user ruling (r47, 2026-11-25): walk 1.0 m/s, run 6.0 m/s** — the animation-reference values; the player's default is run, walk is cutscene/travel-to-mark locomotion. The KotOR 2DA cross-check below remains a documentation nicety. Original recipe: dump `creaturespeed.2da` via PyKotor (offline tool). Cross-validate: record video at fixed 60 fps of the PC traversing a known straight corridor (Taris apartment promenade; measure corridor length in-game via minimap scale), walk and run, 5 passes each; compute m/s from frame counts. Record per creature-speed-type rows for the player baseline. Target precision ±0.1 m/s.

**M-02 — camera styles.** Dump `camerastyle.2da` (all columns for every style row). Cross-validate one style photogrammetrically: screenshot with the PC at known distance from a wall, measure follow distance/height against character height reference (model ≈ 1.8 m). Populate our `CameraStyle` resource schema (Chapter 9 consumes).

**M-03 — shoulder offset, zoom limits, orbit feel.** Video capture: hold orbit input from rest, count frames to reach steady rotation (acceleration curve for FB-CAM-02 confirmation); zoom out/in to clamps, record clamp distances photogrammetrically.

**M-04 — HUD layout fractions.** Capture 16:9 and 4:3 screenshots at 1920×1080 (HUD is resolution-independent fractions in KotOR's GUI data; reone reads `LBL_CHAR1–3`, `LBL_QUEUE0–3`, `BTN_ACTION0–5`, `LBL_MAPVIEW` widget rects from the game's own GUI files — dump those widget coordinates via PyKotor **and** verify against screenshots with a pixel ruler). Express every element as (anchor, fraction-of-viewport rect). This becomes our HUD layout table verbatim-positioned, original art.

**M-05 — text pacing.** Sample 30 dialog nodes with VO: chars vs VO duration → chars/sec distribution (median + IQR) → FB-DLG-04. Bark bubbles: video frame-count 10 one-liners.

**M-06 — turn rate.** Video: 180° turns from standstill and while running, 5 samples each, frames → rad/s.

**M-07 — melee engage range.** Video top-down-ish angle: order attack on distant target, measure character-target distance at swing start against character height reference, 10 samples across weapon types.

**M-08 — combat cadence (sanity for FB-CBT).** From recorded combat: command issued → first damage number (frames). Expected ≈ FB-CLK-08 + FB-CBT-06 staging. If measured KotOR differs materially from our staged model, revisit FB-CBT-06.

**M-09 — menu transitions.** Frames for menu open/close, panel switches (drives Chapter 9 animation specs).

**M-10 — XP curve sanity.** Dump `experience.2da` if present; verify against FB-PROG-01 formula.

**M-11 — interact radius.** Video: walk the PC slowly toward known doors, containers, and terminals in KotOR; frame-count the distance at which the interact reticle/prompt first appears, measured against the character-height reference (model ≈ 1.8 m). 10 samples across object types; target precision ±0.25 m → FB-INT-01.

**M-12 — follow-cam smoothing.** Video at 60 fps: walk/run/start/stop the party in KotOR; count frames between character motion onset and camera motion onset (and stop→stop), against a known-distance reference. 10 samples → FB-CAM-10.

**M-13 — cutscene cadence.** From the reference installs, capture 10 cutscene entries/exits at 60 fps; frame-count fade-to-black and fade-from-black separately (they differ in the original), and the letterbox slide in/out. Cross-check FB-CUT-03 by sampling 30 cinematic subtitle lines with VO (chars vs duration, as M-05) — the floor should sit under the reference's median un-VO'd line. Targets precision ±0.05 s → FB-CUT-01/02.

Every recipe result gets: setup → procedure → raw numbers → derived value → confidence (high/medium/low) → date. Low-confidence results get a second method before entering the bible as `tunable`.

## 14. Revision history

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-11-22 | Initial bible from research pass + R1–R4 decisions. All `[M]` pending measurement session. |
| 2 | 2026-11-22 | Chapter 2 (combat director): added FB-CBT-16…28 — DC assembly, initiative, threat model, VP/downed, AoE, stances. |
| 3 | 2026-11-22 | **User override round (R6):** FB-CBT-16/26 rewritten (d20-like scale, bonus = stat − 10, stat-as-DC via choose-best pairs); FB-CBT-17 uncapped stacking; FB-CBT-18 initiative = best of (Interpersonal, Musical); FB-CBT-08 engine kill-bonus removed; FB-CBT-27 grenade contest reoriented (thrower rolls); FB-CBT-11 reworded. Added FB-CBT-29 (grant_action rate limit) and FB-PROG-06/07/08 (Chapter 3: point buy, growth schedule, no respec). |
| 4 | 2026-11-22 | Chapter 4 (party & companion AI): added FB-MOV-09/10/11 (rubber-band teleport, stuck window, trail formation offsets) and FB-PROG-09 (companion auto-level, default ON). |
| 5 | 2026-11-22 | **User overrides (R8) + Chapter 5:** FB-PROG-09 flipped to OFF (D-56 rev 2); FB-INP-14 added — hostile cycling on Q/E, the KotOR PC default (D-61); FB-DLG-06 added (bark cooldown, Chapter 5). |
| 6 | 2026-11-22 | **User override (R9) + Chapter 9 (HUD & menus):** FB-UI-06 (tooltip/focus delay) and FB-UI-07 (HUD lerp duration) added; FB-UI-03's quickbar semantics extended by D-68 (per-character pages). No values changed by D-65 rev 2 (dialogue gates dropped dice — no constant affected). |
| 7 | 2026-11-22 | **Chapter 10 (interaction & accessibility):** FB-INT-01…06 added (interact radius, prompt fade, check attempt cost, retry cap, bash noise radius, facing cone) in new §8; M-11 recipe added; old §8–§10 renumbered §9–§11 (the provenance table's recipe pointer updated). |
| 8 | 2026-11-22 | **User overrides (R13, Chapter 10 rev 2) + Chapter 11 (camera):** FB-INT-03/04 removed (D-91 rev 2 — thresholds, nothing to re-roll); FB-INT-07 added (bash break chance, D-92 rev 2); FB-CAM-10…13 added (follow smoothing [M] + M-12 recipe, manual-orbit decay, zoom steps, combat framing — Chapter 11). |
| 9 | 2026-11-22 | **Chapter 12 (cutscenes & the sequencer):** §9 FB-CUT added (fade + letterbox [M] with recipe M-13, line floor, skip hold, non-skippable ceiling — D-104/D-108); old §9–§11 renumbered §10–§12 (the provenance table's recipe pointer updated). |
| 10 | 2026-11-22 | **Chapter 14 (animation & the bridge):** §11 FB-ANM added (locomotion blend, idle cadence, hit-reaction floor, lipsync jaw shaping + silence gate, shot-cut hold cap — D-118…D-124); old §11–§12 renumbered §12–§13 (the provenance table's recipe pointer updated). |
| 11 | 2026-11-22 | **Chapter 15 (audio):** §12 FB-AUD added (music transition, ambience crossfade, ducking depth + release, VO↔TTS parity tolerance, cue instance cap — D-125…D-131); old §12–§13 renumbered §13–§14 (the provenance table's recipe pointer updated). |
| 12 | 2026-11-22 | **User overrides (R19, D-130 rev 2):** the launch posture is **no VO** — FB-DLG-04 (chars/second) promoted from un-VO'd fallback to **the default pacing law** with a provisional 20 pending M-05; FB-DLG-02's max() rule rewritten reading-first (audio length binds only when VO/TTS actually plays); FB-DLG-01 demoted to the duration floor. No id changes. |
| 13 | 2026-11-22 | **User overrides + checker corrections (R20):** FB-CBT-11 rewritten to the consolidated cadence law — **1 attack per tick** (2 per round), provenance anchored to D-09/D-142 and xoreos's `kCombatRoundLength = 3000` ms (R3); FB-CBT-10 becomes **ceiling 3** (D-28 rev 2); FB-DLG-06 re-denominated to **6.0 s wall-clock** (bark cooldown now elapses during frozen-clock Dialog — ≡ 2 combat ticks); FB-DLG-02/FB-CUT-03 gain the cutscene reading-estimate term (D-130 rev 3); FB-DLG-04's 20 cps confirmed against broadcast norms and marked user-set; FB-UI-03's "immediate" semantics made explicit. Statuses `default`/`removed`/`watch` added to the legend; provenance column restricted to source codes (revision rounds live in this table only); §0 states the JSON generator (`scripts/gen_feel_constants.py`) and the FB-INP inclusion rule. The JSON was regenerated by that script — closing the FB-CBT-08 leak, where rev-1's `kill_bonus_attack_max_per_round: 2` (D-38 rev 1) survived R6's bible override in the JSON only. |
| 14 | 2026-11-23 | **Solidarity Engine Phase 0 (R21):** FB-CLK-08 semantics fixed + default 0.5 tick (sim resolution, not animation start); §0 contract rule 2 gains the ms-rescale tick-mapping family (FB-CBT-02/03/04); FB-DLG-01 re-scoped to VO/TTS-sourced durations only; FB-CRD-01/02 added (the credits queue's hardcoded constants join the contract). JSON regenerated by `gen_feel_constants.py`. |
| 15 | 2026-11-24 | **r22 (user rulings 2026-11-24):** FB-CLK-09 fixed to **combat-local parity** `(tick_index − combat_start_tick) % 2 == 0` (D-142, F-27 — the engine was already right); FB-CLK-10 added (60 Hz physics step — D-150's sampling clock); FB-CLK-11 added (stealth detection cadence 6 ticks — D-148 rev 2, same-day user correction: one roll per 18 s window); FB-CBT-03 **removed** (F-46: D-74 rev 2 forbids in-combat equip — the entry rescale had no live path); FB-CBT-04 scoped live (in-combat item use); FB-CBT-11 labeled **declared deviation** (F-05 — KotOR ships multi-attack rounds); FB-CBT-23's save-for-half intent documented (F-26 — matches the reference's grenade saves); FB-CBT-30 added (SUPPORT heal threshold 0.90, D-147); FB-MOV-06 renamed *half-rate distance* (F-33); FB-MOV-10 stuck window 1.5 s (F-10 — reone re-plans continuously); FB-INP-15…18 added (X/T/F4-F5/**F disengage** — F-36 + D-149); FB-DLG-04's BBC figure corrected to wpm (F-29); FB-DLG-06 gains the E-107 sim-proxy note (F-31); §4 speed provenance cites both engines' tables (F-34); §0 rule 2's ms-family loses 03. JSON regenerated by `gen_feel_constants.py`. |
| 16 | 2026-12-09 | **r50 (user rulings 2026-12-09, the game-control pass):** FB-CLK-09 gains the perception-entry pause (D-153: "enemy spotted" engages TACTICAL once at the entry tick) and **SPACE-only release** — the D-23 "releases on player input" edge is removed (E-191: paused intents ingest through `sim.ingest_paused`, no clock; a queued fight plan can finally be issued while paused). No value changes — the row is behavioral; the JSON regenerates byte-identically. |
| 16 | 2026-11-25 | **r47 (user ruling — M-01 closed):** FB-MOV-01 walk **1.0 m/s**, FB-MOV-02 run **6.0 m/s** (the animation-reference values; status `locked`, provenance U) — **run is the player's default movement**, walk is cutscene/travel-to-mark locomotion. JSON regenerated by `gen_feel_constants.py`. |
| 17 | 2026-12-10 | **r51 (user rulings 2026-12-10, the game-feel pass):** the quickbar slot-index bug (E-204: `substr(-1)` stripped the first char — every press read the null 7th slot since D-68) — behavioral, no value changes; party-state intents resolve instantly (E-202); the input map authors dual spellings (E-203); D-154 (the generic dialogue exit) and D-155 (collision is hard — the phase-through deleted) are recorded in DECISIONS.md. |
| 18 | 2026-12-10 | **r52 (user rulings 2026-12-10, the boot pass):** E/Q cycles every living creature (D-156) and the selection carries an off-screen edge marker (D-157) — behavioral, no value changes; the boot errors (E-208/E-209/E-210) are engine records. |
| 19 | 2026-12-10 | **r53 (user rulings 2026-12-10, the interaction pass):** Q/E cycles everything interactable (D-158); the highlight is corner brackets, not a silhouette (D-159); the overhead actions menu ships (D-160); the frame's elite pips (D-161) — behavioral, no value changes. |
