# Spec Chapter 11 — Camera

**Status:** authoritative · **Depends on:** `DECISIONS.md` (D-03, D-11, D-21…D-23, D-45, D-57, D-62, D-65 rev 2, D-66, D-70 rev 2, D-89…D-96 with D-90/91/92 rev 2, D-97…D-103), `00-feel-bible.md` (FB-CAM-01…13, FB-CLK-09, FB-INP-02, FB-UI-05), Chapter 1 (§2 valve & layers, §4 phase 9 lerp family, §7 states incl. COLD_OPEN/CHAR_GEN, §9 input routing), Chapter 2 (§9 targeting, §12 auto-pause hooks), Chapter 4 (§3 leader model & switch), Chapter 5 (§10 the shot contract: `# cam:` tags, FB-CAM-05…08, letterbox, hard cut), Chapter 8 (§3 AreaData camera-style ref + VIS portals, §4 transitions), Chapter 9 (§3 focus & input routing, §11 terminal skin, §12–13 accessibility surface, D-70 rev 2 creator sequencing), Chapter 10 (§3 usepoints) · **Consumers:** Chapters 12, 13, 14, 15, 16

## 1. Scope

This chapter delivers the camera: the Phantom Camera rig and its priority stack, area camera styles (the camerastyle.2da analog as data), the follow camera and manual control, combat framing, the rendering of Chapter 5 §10's dialogue/terminal shot contract, the cutscene interface Chapter 12 will drive, creator/menu/pause behavior across the state machine, and the comfort suite. What is not here: cutscene staging and the shot-list authoring format (Chapter 12 owns the sequencer; this chapter owns the API it calls), area data schemas (Chapter 8 stores the style ref; this chapter defines what it points at), animation timing (Chapter 14), audio (Chapter 15), and content authoring — style sets per area, shot tags per node (Chapter 16).

Design intent in three sentences: **the camera is a watcher, never a participant** — it consumes events and input, writes nothing, and stays out of the replay hash, which is what keeps determinism cheap and the valve honest. **One rig, one priority stack** — follow, area style, combat framing, dialog shots, cutscene, manual offset all resolve to exactly one owner per frame, so "who has the camera" is never a negotiation. **KotOR's camera is data, not direction** — per-area styles dumped from `camerastyle.2da`, per-node shot tags, hard cuts only where authored: nothing improvises.

## 2. Position in the machine: pure presentation (D-97)

`CameraService` (`src/presentation/camera/`) sits in the PRESENTATION layer beside the HUD: it consumes the event stream (phase 8 publish, phase 9 cosmetic lerp family — Chapter 1 §4) and raw device input routed by InputRouter during EXPLORE/combat (Chapter 1 §9), and it emits **nothing** — no intents, no sim writes, nothing in the replay hash (Chapter 1 §6 hashes sim state; the camera never appears in it). The arch test (AC-1.10 family) extends to `src/presentation/camera/`: no imports from `src/sim/` internals, only EventBus, FeelConstants, and read-only autoload queries. Headless by construction: priority resolution, blend interpolation, and style resolution are pure functions over (state, layer set, style data) — unit-testable without a viewport (AC-11.13); the viewport path is a thin adapter over Phantom Camera (D-03).

## 3. The rig: one priority stack (D-98)

Six layers, highest wins, exactly one owner per frame:

| Priority | Layer | Set by |
|---|---|---|
| 6 | **MANUAL** — orbit/zoom offset over the layer below | player input (D-100), EXPLORE/combat only |
| 5 | **CUTSCENE** — sequencer shot (framing + duration + cut/blend) | Chapter 12's sequencer via the §9 API |
| 4 | **DIALOG** — node `# cam:` family over participants | Dialog state (Chapter 5 §10) |
| 3 | **COMBAT** — zoom-step widen | `combat_started` / `combat_ended{VICTORY}` events (D-101) |
| 2 | **AREA** — `CameraStyle` from AreaData, portal-switched | Chapter 8 §3 ref (D-99) |
| 1 | **FOLLOW** — leader anchor, deadzone + smoothing + collision | always (the base layer) |

Transitions between owners **blend** over the FB-CAM constants unless the change is an authored cut: speaker change (FB-CAM-08, hard), cutscene cut marks, and area loads (a load is always a cut — §10). Phantom Camera hosts the stack (D-03): each layer is a `PhantomCamera` whose priority maps 1:1; the adapter sets active/priorities and lets PC blend. Priority resolution is a pure table over game state (AC-11.2): Dialog state → DIALOG (manual suppressed), COLD_OPEN → CUTSCENE (locked, Chapter 1 §7), ESC hub → world camera frozen (§10), CHAR_GEN → the mirror shot (§10), EXPLORE/combat → FOLLOW under AREA with MANUAL and COMBAT as applicable.

## 4. Area camera styles: the camerastyle.2da analog (D-99)

An area's camera feel is a data ref, not a script: `AreaData.camera_style` (Chapter 8 §3) points at a `CameraStyle` resource — `examples/camera/camera_style.gd` is the seed, and M-02's wholesale dump of KotOR's `camerastyle.2da` (`distance, pitch, height, viewangle, tiltup, tiltdown, turn rates`) populates the reference set: same schema discipline, our values (D-04's legal posture, mirrored not copied). Styles are shared, versioned data: `style.hangar_indoor`, `style.dunes_outdoor`, a default for unstyled areas (a missing ref is a content lint failure, not a silent fallback). **Portal switching**: AreaVisibility (Chapter 8 §3) marks room crossings; a room may carry a style override, and crossing into it **blends** to the new style (never a cut — walking through a door shouldn't snap the world). The AREA layer feeds the FOLLOW layer's parameters; it is not a separate camera.

## 5. The follow camera

The base layer anchors on the **leader** (Chapter 4 §3): distance/pitch/height/FOV from the AREA style (FB-CAM-01), lateral shoulder bias FB-CAM-04 [M], smoothing and deadzone FB-CAM-10 [M] (M-12), look-ahead **off by default** (comfort, D-103). Collision is locked behavior (FB-CAM-03): line-of-sight ray from anchor to desired camera position, pull in to the obstruction point, restore on clear — the KotOR discipline of never showing through walls in corridor-heavy areas. A **leader switch (Tab) moves the anchor between ticks with one blend** — no cut, no teleport (Chapter 4 §3's "presentation-cheap" promise, honored here); downed-leader auto-handoff blends the same way. Follow never fights for the frame: when a higher layer owns it, follow keeps tracking (cheap) so the release blend lands where the leader actually is.

## 6. Manual control: an offset, not a mode (D-100)

Orbit (yaw-only, FB-CAM-02; A/D keys, right stick, mouse edge — FB-INP-02) and zoom (**4 discrete steps**, FB-CAM-12, within FB-CAM-09's measured limits — KotOR's stepped zoom, not a free slider) write an offset *over the layer below*: EXPLORE means FOLLOW+AREA+MANUAL; combat adds the COMBAT widen under the same manual offset. The offset **persists while stationary and eases back over FB-CAM-11 (1.0 s) once the leader moves** — look around a room freely; walk on and the camera falls in behind you. During Dialog and Cutscene the MANUAL layer is suppressed entirely (authored shots own the frame); there is no camera input that can wrestle a cutscene. Zoom steps persist across area transitions (a player's preferred distance is a comfort setting in spirit) and ride the settings profile as `zoom_step` (0–3, default 1 — the mid step).

## 7. Combat framing (D-101)

On `combat_started`, the default zoom **widens one step** (FB-CAM-13) — a legibility nudge, not a retreat: the 3-second read (Chapter 2 §1) needs the melee visible without orbiting. It reverts at `combat_ended{VICTORY}`; on WIPE the world camera freezes with the menus (§10). There is **no target-framing assist** — no camera latching onto the selected hostile: deliberate combat means the player aims their attention, and Chapter 9 §5's target frame plus §6's overhead icons carry target state without the camera's help. Tactical auto-pause (FB-CLK-09) **never moves the camera** — pausing to think must not change what you're looking at. The COMBAT layer sits under MANUAL: players may tighten zoom mid-fight; the widen applies to the baseline, not the override.

## 8. Dialogue & terminal shots (D-102)

Dialog state hands the frame to the DIALOG layer, rendering Chapter 5 §10's contract exactly: each node's `# cam:` tag selects the family — **CLOSE** (over-the-shoulder, eye offset ≤ 1.0 m toward the speaker, FB-CAM-05), **FAR** (behind the listener, both subjects framed, FB-CAM-06), **BOTH** (side-on two-shot, lateral = min(2.25 × distance, 4.0 m), FB-CAM-07; the default when no tag is present). Anchors are conversation participants (leader, NPC, present actives for interjections — Chapter 5 §9) and Chapter 10 §3 usepoints where a node stages on an object (a terminal conversation anchors on the terminal and its usepoint). **Speaker change cuts hard** (FB-CAM-08) — the only mandatory cut in the game; every other transition (family change within a speaker, letterbox on/off at Dialog entry/exit, FAR↔BOTH drift as an interjector joins) blends. The **terminal skin reuses the same families on the screen prop** (Chapter 9 §11): CLOSE on the screen, BOTH on leader-and-screen — one shot system, two skins, no second camera code path.

## 9. The cutscene interface (Chapter 12's side of the fence)

The camera exposes a sequencer API and nothing more: `play_shot_list(shots)` where a shot is `{framing (the FB-CAM-05…07 families + free angles), duration, transition: CUT | BLEND}` — the same vocabulary dialogue uses, generalized to staged actors. Chapter 12 owns staging (actor placement, timing, the sequencer's own determinism); this chapter guarantees that while a list plays, the rig reports CUTSCENE ownership, MANUAL is suppressed, and **COLD_OPEN lists are input-locked** (Chapter 1 §7: the mutiny takes no questions, including camera questions). Cutscene shots are replay-cosmetic: the sequencer's *commands* may be events (so replays and saves re-stage identically), but the camera's response to them is not hashed (D-97).

## 10. Menus, the creator & transitions

**Esc hub**: opening the hub freezes the world camera on its last frame (the pause tree's hard pause, Chapter 9 §2 — nothing moves behind the panels; the blur/dim treatment is Chapter 9's chrome, not a camera behavior). **CHAR_GEN** (the bathroom-mirror creator, after the cold open — D-70 rev 2): one fixed authored framing of the mirror set, no orbit — the mirror is the UI; rotation controls in the creator rotate the *character*, never the camera. **Level-up and pending-pick screens** (Chapter 3 §2, Chapter 9) never touch the camera. **Area transitions** (Chapter 8 §4): the camera is never carried across a load — the new area's style applies on fade-in and the anchor spawns at the entry point; a load is a cut by definition (blending across a world boundary would lie about space). Enter-skip on save restore re-places the camera identically (the placement is part of the entry contract, not camera memory).

## 11. The comfort suite (D-103)

Camera comfort ships as defaults, not opt-ins: look-ahead **off**, smoothing present but toggleable (some players prefer the raw anchor), FOV slider (data range, hot-applied via the settings profile — D-96), **steady-cam** toggle (removes residual micro-motion in blends), and **camera shake rides reduced-flash** (D-96: one switch silences shake, flashes, and strobes together — nobody should meet them separately). Information parity is the accessibility hard line: **nothing is readable only by pointing the camera at it** — target state, prompts, discovery dots, and dialogue all live on the event stream (TTS-narrated, Chapter 10 §12), so a player who never orbits loses zero information. The camera adds *presence*, never *facts*.

## 12. Determinism, performance & headless testing

The camera is the cleanest proof of the valve: its inputs are events + input devices; its output is a viewport transform that nothing in the simulation reads back. Golden replays (AC-1.14) hash sim state only — two runs with different camera behavior must still verify identically, and CI tests exactly that (AC-11.1). Headless unit tests cover: priority resolution over the state × layer table (AC-11.2), style resolution from AreaData + portal overrides (AC-11.3), blend interpolation between styles/layers (pure math), manual-decay timing (AC-11.5), and combat widen/revert on event pairs (AC-11.6). Performance: one active `PhantomCamera` per layer (six, cheap), style switches blend parameters rather than swapping nodes, and the collision ray budget is one per frame in third-person contexts (indoor styles may disable lookahead rays entirely — a style field).

## 13. Acceptance criteria (headless, gdUnit4 — the chapter's definition of done)

- **AC-11.1** Valve: `src/presentation/camera/` imports nothing from `src/sim/` internals and emits no intents (arch); golden replays verify identically with camera behavior perturbed (the replay hash excludes the camera — property test).
- **AC-11.2** Priority: for every game state × active-layer combination, exactly one layer owns framing; the resolution table is deterministic and total (no state with zero or two owners).
- **AC-11.3** Styles: AreaData.camera_style resolves to rig parameters exactly; room style overrides blend on portal crossing (no cut); a missing style ref fails the content lint.
- **AC-11.4** Follow: deadzone/smoothing from FB-CAM-10; collision pull-in never penetrates geometry (scene test); leader switch and auto-handoff move the anchor as one blend between ticks.
- **AC-11.5** Manual: orbit/zoom offsets apply only in EXPLORE/combat; suppressed in Dialog/Cutscene; the offset persists while stationary and eases back over FB-CAM-11 on movement; zoom is 4 discrete steps within FB-CAM-09 and persists across transitions via the profile.
- **AC-11.6** Combat framing: widen one step on `combat_started`, revert on `combat_ended{VICTORY}`; WIPE freezes with menus; tactical auto-pause emits no camera change; no target-framing assist exists (negative test).
- **AC-11.7** Dialog shots: node tags select CLOSE/FAR/BOTH with correct anchor resolution (participants + usepoints); speaker change cuts hard; same-speaker transitions blend; letterbox rides Dialog entry/exit.
- **AC-11.8** Terminal skin: reuses the DIALOG families anchored on the screen prop and usepoint — zero camera code paths unique to terminals.
- **AC-11.9** Sequencer: shot lists play with authored CUT/BLEND transitions; COLD_OPEN lists are input-locked; sequencer commands re-stage identically on replay while camera response stays out of the hash.
- **AC-11.10** Menus & creator: the Esc hub freezes the world camera; CHAR_GEN holds one fixed mirror framing (creator controls rotate the character, not the camera); level-up screens leave the camera untouched.
- **AC-11.11** Transitions: no camera state crosses an area load; the new style applies on fade-in at the entry point; restore re-places identically (enter-skip discipline).
- **AC-11.12** Comfort: FOV slider, smoothing toggle, steady-cam, and shake-via-reduced-flash all hot-apply from the profile (D-96); defaults are comfort-first (look-ahead off).
- **AC-11.13** Headless: priority resolution, style resolution, blend math, decay timing, and widen/revert are unit-tested without a viewport (CI runs them in the gdUnit4 headless suite).

## 14. Handoff

Chapter 12 receives: the `play_shot_list` API (framing vocabulary, CUT/BLEND transitions, input-lock during COLD_OPEN). Chapter 13 receives: `zoom_step` and comfort fields as settings-profile entries. Chapter 14 receives: the timing contract for shot changes against the animation bridge (lipsync framing rides DIALOG anchors). Chapter 15 receives: camera-agnostic audio (cues never assume framing). Chapter 16 receives: style authoring per area (the M-02 dump set as the starting palette), room style overrides, and per-node `# cam:` tags — the lint set (style refs resolve, tags valid) is its acceptance surface.

## 15. Revision history

| Rev | Date | Change |
|---|---|---|
| 1 | 2026-11-22 | Initial chapter. Pure-presentation camera (D-97), the six-layer priority stack on Phantom Camera (D-98), CameraStyle data with M-02 dump discipline and blended portal switches (D-99), manual-as-offset with discrete zoom (D-100), minimal combat framing (D-101), dialogue/terminal shot rendering per Chapter 5 §10 (D-102), the cutscene sequencer API, menus/creator/transition behavior, comfort suite (D-103), determinism/headless testing, 13 acceptance criteria. |
