# 00 — Research & References: Odyssey Engine (KotOR) for the Untitled KotOR-like

Working research document for the engine spec. Compiled 2026-11-22 from a broad web/code research pass; per-claim sources are listed inline and in the URL appendix. Treat license facts as pointers for your own review — this is engineering research, not legal advice.

---

## 1. Legal framework: how we can use each body of work

The strategy that maximizes what you can legally take: **read everything, copy nothing that isn't permissively licensed, and never touch decompiled BioWare/Aspyr code.**

### Tier GREEN — permissively licensed, safe to vendor into a commercial product
(MIT / BSD / Apache / CC0 — attribution required, no copyleft obligations on your game)

| Project | What it is | Value to us |
|---|---|---|
| [kolto-labs/kotor-formats](https://github.com/kolto-labs/kotor-formats) | Rust readers **and writers** for GFF, 2DA, TLK, SSF, ERF/RIM, NCS + a DeNCS-algorithm script decompiler; byte-exact round-trips | Vendorable in toolchain (no KEY/BIF/MDL/MDX/NSS/TPC yet; API not stable) |
| [kolto-labs/odynsscomp](https://github.com/kolto-labs/odynsscomp) | Rust NWScript (.nss → .ncs) compiler for K1 & K2, clean replacement for nwnnsscomp | Only needed if we ever script in NWScript (we won't) |
| [OpenKotOR/bioware-kaitai-formats](https://github.com/OpenKotOR/bioware-kaitai-formats) | Kaitai Struct (.ksy) specs for **every major BioWare format** (GFF, ERF, RIM, KEY/BIF, 2DA, TLK, SSF, MDL/MDX, BWM, TPC, LIP, NCS) | The single best format reference; generates parsers for Python/JS/Rust/etc. |
| [OpenKotOR/mdledit](https://github.com/OpenKotOR/mdledit) | BSD-2 C++ MDL/BWM compiler+decompiler (bead-v) | MDL format reference (repo archived Sep 2026, source preserved) |
| [CrispyW0nton/Ghost-Studio](https://github.com/CrispyW0nton/Ghost-Studio) | MIT modding suite: FBX→MDL/MDX rigging, animation retarget, module editor, walkmesh authoring | Reference for authoring-side tool design |
| [nikamigaming-create/OpenAEO](https://github.com/nikamigaming-create/OpenAEO) | **MIT Godot-based** compatibility runtime w/ a KOTOR profile (r22/F-29: the README's own status is `CompileError::NotImplemented` — *not* "Endar Spire playable end-to-end"; early, zero traction, aspirational) | Inspiration only; not a working proof of anything yet |
| [kjk-engine/kjk](https://github.com/kjk-engine/kjk) | MIT Rust/Bevy engine that runs **both K1 and K2 opening-to-credits**, incl. all three minigames, saves, co-op | Legally readable AND its NOTICE documents a clean-room methodology (behavior specs written by people who hadn't read GPL sources). **Caveat:** its combat is a deliberate redesign (real-time Jedi-Academy-style), so its combat constants are NOT KotOR feel-values |

### Tier YELLOW — GPL-3.0: read for behavior, never copy code
Reading these to learn *how the engine behaves* is the whole point of this project. Copyright protects code expression, not facts, parameters, or system organization — so constants, state machine shapes, UI layouts, and timing values documented from them are usable. Copying code would force your game to be GPL-3.0.

| Project | Status | What it gives us |
|---|---|---|
| [seedhartha/reone](https://github.com/seedhartha/reone) (archived Nov 2026; active fork [modawan/reone](https://github.com/modawan/reone)) | Most complete **faithful** reimplementation (K1+TSL): resources, NWScript VM, DLG, combat, pathfinding, GUI, minigames | Primary behavior reference; the feel-values below come largely from here |
| [KobaltBlu/KotOR.js](https://github.com/KobaltBlu/KotOR.js) (old KotORJS repo deleted) | Browser-playable TS reimplementation (play.swkotor.net), active | Hardcoded constants (movement, camera, animation) easy to read |
| [xoreos/xoreos](https://github.com/xoreos/xoreos) + [xoreos-tools](https://github.com/xoreos/xoreos-tools) + [xoreos-docs](https://github.com/xoreos/xoreos-docs) | Slow but maintained; pre-pre-alpha gameplay | The deepest **format stack** (GFF3/4 read+write, 2DA, TLK, ERF, RIM, KEY/BIF, DLG, LYT/VIS, NCS interpreter, MDL, walkmesh); docs repo preserves BioWare's original format PDFs + Torlack's specs |
| [OpenKotOR/kotorblender](https://github.com/OpenKotOR/kotorblender) | Maintained Blender MDL/MDX add-on (Blender 2.83–5.2) | Model pipeline reference only |
| [OldRepublicDevs/Andastra](https://github.com/OldRepublicDevs/Andastra) | C#/.NET rewrite of BioWare's engine; AGPL-3.0; last commit 2026-07-06 | r22/F-29: read for behavior under the same discipline as the GPL tier (never copy — AGPL is stricter still); low activity |

**Checked-on dates (r22, F-29):** project statements in this section were verified against the project pages on **23 November 2026** (the review) and re-checked 24 November 2026 (this revision); PyKotor and HolocronToolset showed no commits after 28 May 2026 at check time. Stale claims corrected here: OpenAEO's status (above); the BBC figure below. Dates travel with the claims.

### Tier ORANGE — LGPL-3.0: fine as a separate build-pipeline dependency, do not vendor into shipped code
- [OpenKotOR/PyKotor](https://github.com/OpenKotOR/PyKotor) (PyPI `pykotor`) — the most complete format library anywhere (reads/writes nearly everything, K1+TSL, very active). Perfect as an **offline tool** for dumping reference values from your own game copy.
- [OpenKotOR/Holocron Toolset](https://github.com/OpenKotOR/HolocronToolset) (PyPI) — modern GUI editor built on PyKotor. **LGPL-3.0, not permissive** — you may use it, you may not statically vendor it.

### Tier RED — never open these, regardless of their license files
- [sp00nznet/kotor-recomp](https://github.com/sp00nznet/kotor-recomp) — static recompilation of the actual `swkotor.exe` into 4.2M lines of C. This IS BioWare's machine code; the MIT label on the repo doesn't launder it.
- [kolto-labs/kotor-sourceport](https://github.com/kolto-labs/kotor-sourceport) (fork of shinyquagsire23/K12) — byte-matching decompilation of the Aspyr Android ports. Same contamination risk.
- Decompiled vanilla script dumps (BioWare-copyrighted NWScript source) — fine to *run/study as a player*, never copy from.

### Content rules (independent of code licensing)
- Never ship anything extracted from the games: 2DA table **contents**, TLK strings, models, textures, sounds are copyrighted content. Our engine mirrors **structure** (column names, slot lists, state machine shapes) and authors **original values**.
- Don't put "KotOR", "Star Wars", "Odyssey Engine", or Lucasfilm marks anywhere player-facing or in marketing. "Inspired by classic RPGs of the era" is the safe phrasing.

---

## 2. Feel-values dossier (the constants that make it *feel* like KotOR)

> **Numbering note (R21):** chapter number 06 is reserved for minigames (D-10 — v1 ships the contract boundary only, per Ch13 §1); no Chapter 06 file exists in v1. The numbering gap 05 → 07 is deliberate, not a lost file.

All values verified from at least one reimplementation source; cross-checked where possible.

### Timing & simulation
| Value | Number | Source |
|---|---|---|
| Combat round | **3.0 s** (`kDuration = 3.0f`) | reone `src/libs/game/combat.cpp` (r22/F-20: the r20 row cited `include/reone/game/combat.h` — the constant lives in the .cpp); KotOR.js `ROUND_LENGTH = 3000` |
| Full round | **6 s** (two combat rounds) | xoreos `round.cpp` `kRoundLength = 2 * kCombatRoundLength` |
| First attack of a round | resolves at half-round (**1.5 s** in) | reone round state machine (Started→FirstAttack→SecondAttack→Finished) |
| Projectile delay | 0.5 s | reone `combat.cpp` |
| Cast (power) animation entry | 500 ms | *claimed reone `kCastEntryMilliseconds`; not located in the 2026-11-24 re-check (F-35) — treat as assumed, measurement pending M-08* |
| ~~Weapon-switch entry~~ | ~~1000 ms~~ | *not located in reone (F-35); dead constant regardless — D-74 rev 2 forbids in-combat equip (FB-CBT-03 removed, r22)* |
| Item-use round rescale | 1500 ms | *claimed reone `kEquipmentRoundMilliseconds`; not located in the 2026-11-24 re-check (F-35) — assumed, M-08 pending; live as FB-CBT-04 under the bible's ms tick-mapping* |
| Reaction room | 500 ms | *not located in reone (F-35) — assumed, M-08 pending* |
| Scheduled action capacity | **4** (matches HUD queue slots) | *claimed reone `kScheduledCapacity`, not located (F-35); the HUD's `LBL_QUEUE0–3` widget count is the verified half* |
| Kill reward | extra attack that round, max 2 kills/character/round | StrategyWiki Combat |
| Force-point regen (out of combat) | 96 s zero→full | StrategyWiki Force powers |
| Rounds driven by | wall-clock timestamps on variable-dt frames; pause freezes the whole sim | xoreos `round.cpp`, reone |
| Force powers | **no cooldowns** — FP cost only; tiered unlock at char levels 1/6/9/12/15/18 | StrategyWiki |

**Attribution note (r22, F-20):** reone is a *reimplementation*, not Odyssey — every row above names the engine the number was actually read from, and where reone and xoreos disagree the disagreement is *interpretation*, not BioWare ground truth. `BTN_ACTION0–5` and the `camerastyle.2da` columns come from KotOR's own GUI/data files (readable via the user's install, M-02/M-04), not from reone source. Constants marked *not located* above stay in the dossier as assumptions until the measurement session (M-08) or a dump from the user's install replaces them — the spec never cites them as reone facts again.

**Important correction to our notes:** our gameplay notes assumed "six-second combat rounds." KotOR's *combat round* is 3 s; the *full cycle* is 6 s. Attacks resolve twice per 6 s per combatant. Movement is continuous real-time **during** rounds — rounds gate attack resolution, not locomotion.

### Declared deviations from the reference (r22 — the list the r20 review demanded, F-05)

"A deliberate simplification is not an error, but an unlisted one is a gap." Everything below is a *design decision* that departs from measured KotOR behavior, listed so no future review re-flags it as drift. Person-ruled deviations cite their DECISIONS.md id; the rest are user-designed pillars or engine rulings adopted by spec revision.

| Deviation | From KotOR's behavior | Ruling / origin |
|---|---|---|
| 3d6 + MOS, stat-as-DC | d20 + BAB vs Defense, natural 20/1 | D-31/D-33/34 — **user-designed pillar** |
| Classless ability trees | class-gated feat/power menus | D-26 — pillar |
| Binary battery (no FP/mana pool) | Force points, 96 s regen | D-14 — pillar |
| Moneyless printing economy (licenses + caps) | credits, shops | D-76 — pillar |
| Arming weaponskills ("a state machine on your character") | per-round feat cooldowns | D-25 — pillar |
| **One attack per tick** (fixed cadence; extra attacks only via `grant_action` data) | multi-attack rounds at high level (Speed powers, Flurry) | D-142 — user ruling; labeled deviant (F-05) |
| Deliberate combat: 4-slot queue, 3 s ticks | real-time round machine, 4-slot HUD queue | D-09/D-38 — pillar |
| 0.5-tick command latency (sim resolution) | ~1–1.5 s pre-swing shuffle | FB-CLK-08 — person-ratified (R21) |
| Movement quantized in replay (per-tick movement records) | continuous, unreplayed | D-150 — user-ruled 2026-11-24 (determinism) |
| **Stealth roll: mover's better of (Interpersonal, Spatial) vs observer's lower of (Spatial, Musical)** | Stealth skill vs Awareness check | D-148 — **user-designed formula**, 2026-11-24 |
| Four companion stances (MELEE/RANGED/GRENADIER/SUPPORT) with policy auto-use | Default Attack/Grenadier/Jedi Support scripts | D-147 — user-ruled 2026-11-24 (KotOR-shaped, our vocabulary) |
| No sneak-attack bonus from stealth in v1 | Sneak Attack feat | open tree design space (noted, not ruled) |
| AoE fail-tier deals half (save-for-half analog) | Reflex save for half | matches the reference's asymmetry — documented intent, F-26 |
| Bark variants draw from a saved, seeded sim stream; cooldown sim-proxied | presentation-side random barks | E-107 (replay determinism, adopted r22) |
| RVO navigation avoidance disabled | (Odyssey: no avoidance layer to compare) | D-150/D-151 — determinism over congestion polish |
| No NWScript VM; declarative watches/triggers | full script VM attached to every object | D-04/D-81 — pillar |
| No original-format loader (RIM/ERF/KEY/BIF, GFF/2DA/TLK); Godot resources + layered PCK | reads the game's own data | D-02/D-07 — pillar |
| JSON saves, never `.tres` | ERF-inside-ERF savegames | D-06 — pillar |
| No VO at launch (reading-paced dialogue, FB-DLG-04) | VO-paced nodes, 10 s fallback floor | D-130 rev 2 — user ruling |
| Narration/TTS layer over the whole event catalog | (none exists in KotOR) | D-21/D-95 — accessibility addition |
| Camera/animation/audio are non-deterministic presentation | (unreplayed in any reimplementation too) | D-97 family |

The list is closed by the same discipline as the reason-code enum: a new deviation is a spec revision to this table (the corpus checker looks for it — README §conventions points here).

### d20 math (the layer our 3d6+MOS system replaces)
- Attack: `d20 + attack bonus ≥ Defense` (Defense base 10); natural 20 auto-hits, natural 1 auto-misses.
- Crit: threat if `roll > 20 − criticalThreat`, then a confirmation roll vs Defense; default multiplier ×2; crit multiplies weapon dice + Str mod + damage bonuses, not sneak dice.
- Difficulty: enemy damage 50% / 100% / 150% (Easy/Normal/Difficult). Only verified difference.
- XP: threshold to next level = current level × 1000 (cumulative = L×(L−1)×500; **190,000 XP at level 20**; level cap 20; companions earn 80%). *(StrategyWiki and reone state the same formula from opposite ends — "cumulative at L" vs "threshold at L" — they agree.)*
- Attributes: 30-point buy, base 8, cap 18 at creation, escalating cost (+2/point at 15–16, +3 at 17–18).
- Skill checks: `d20 + rank + stat mod vs DC` (e.g. Security vs DC 15 lock).
- Attacks of opportunity: **no evidence KotOR has them** (unverified/likely absent).
- Parry/deflect: exist as visual states and result types; detailed gameplay rules unverified.

### Party
- 3 active members (`kMaxMemberCount = 3`); Tab cycles leader; **V = solo mode**; benched members keep gear.
- Companion AI is scripted (per-event scripts) — **no gambit/tactics system** in KotOR.
- 9 recruitable companions; instant swap via Party Selection screen.

### Controls (PC defaults)
- WASD move; **Z/C strafe** (not A/D — those pan the camera); A/D camera pan; Caps Lock free look; hold Ctrl or RMB "look about".
- **Space** = pause (configurable auto-pause options exist).
- Left-click = default action / target; **no click-to-move on PC** (unverified in any source — likely absent).
- Action hotkeys **1–7**, not 1–0: 1/2/3 = activate left/middle/right queued action; 4 = friendly power; 5 = medical item; 6 = other item; 7 = mine.
- Interface keys: J messages, M map, L journal, K abilities, O options, P character, I inventory, U equip; G stealth; X flourish; F4/F5 quicksave/quickload. All remappable.
- 2003 PC build has no gamepad; the Xbox original did (relevant if we support controllers).

### HUD layout (PC)
- **Three party portraits + health bars** (one per active member) with level-up indicators.
- **4-slot combat action queue** (icons for queued attack/feat/power/grenade/item) + clear buttons.
- Quickbar `BTN_ACTION0–5` + scroll arrows (the 1–7 hotkeys above).
- **Minimap: yes, KotOR has one** (small map view; M opens the full map screen).
- Combat-mode message label; J opens the full combat message log.
- Esc menu panels: **Equip, Inventory, Journal, Map, Characters, Abilities (skills/feats/powers), Messages, Options**.

### Camera
- Third-person follow, parameters **data-driven per style** from `camerastyle.2da`: `distance, pitch, viewangle, height, tiltup, tiltdown, turn rates` (reone `camerastyles.cpp`).
- Yaw-only orbit; keyboard rotation accelerates **1.0 → 2.5 rad/s**; camera collision via line-of-sight pull-in to obstruction.
- Selection distance 16 m; default party-follow distance 5 m.
- **Dialog camera families** (reone `camera/dialog.cpp`): over-the-shoulder close-ups (eye offset capped at 1 unit, slight height bias); wide "Far" shots from behind the listener; side-on **two-shot ("Both")** default with lateral offset `min(2.25 × distance, 4.0)`. Camera snaps a cut on speaker change. Per-node overrides: `CameraAngle`, `CameraID` (static camera from the area's camera list: FOV/height/pitch/position), animated cut cameras, `CamHeightOffset`/`TarHeightOffset`/`CamFieldOfView`.

### Conversation runtime
- Numbered reply list (keys 1–9), PC lines shown as **full sentences**, NPC line as subtitle + VO + lipsync.
- Node duration = VO length, else node `Delay` field, else 10 s default.
- One-liners use floating "bark" bubbles; computer terminals get a special terminal UI variant.
- DLG structure (what our dialogue schema should mirror): Entry/Reply node lists; per-node conditional `Active` checks + `Script` action hooks; `Animation` + `AnimList` (stunt choreography per participant); `Quest`/`QuestEntry` (journal updates); `CameraAngle`/`CameraID`/fade fields; `WaitFlags`, skippable flags.
- *(K1-specific field subset vs K2-only camera/fade fields: unverified.)*

### Equipment slots (9 PC slots — our slot list baseline)
Head, Body, Hands, RightWeapon, LeftWeapon, **LeftArm, RightArm** (armbands), Implant, Belt.
Model hooks in KotOR: `lhand`, `rhand`, `headhook`, `camerahook`.

### Module / area / save architecture
- A module = `<name>.rim` (geometry+data) + `<name>_s.rim` (scripts) (+ optional `.mod`, `_loc.mod` lips).
- Area = **ARE** (properties, camera style, minimap image, music) + **GIT** (instance list: creatures/doors/placeables/triggers/sounds with positions+orientations, static camera list) + **LYT** (room layout geometry) + **VIS** (room adjacency → visibility re-evaluated as party moves) + **PTH** (pathfinding graph — a flat point/connection adjacency list; the misspelled `Conections` is BioWare's own).
- Transitions: door `LinkedToModule`/`LinkedTo` → scheduled module transition (loading screen → clear scene → index resources → load IFO → spawn → run enter scripts **only on fresh load, skipped when restoring a save**).
- Savegames = ERF-inside-ERF archive (per-module state + global state).
- Resource priority: override dir > module archives > global ERFs/KEY (LIFO registration, most-local wins) — this is why KotOR mods "just work" by dropping files in `override/`. A similar layered-override philosophy is worth keeping for our content packs.

### Minigames (reference only until we decide scope)
- **Pazaak**: 40-card deck (four each 1–10); ±(1–6) side-deck (up to 10 cards, draw 4 as your match hand); first to 3 sets; stand/hold; ties replay; 9 cards in play = auto-stand.
- **Swoop**: solo time attack vs posted target time; accelerator pads/boosters, obstacles, 5-gear shifting with heat.
- **Turret**: fixed gunner station, waves of 6 fighters, 2+ hits each, scanner with relative-position dots, ship integrity gauge, failure = party death → main menu.

---

## 3. Godot 4 library shortlist (commercial-safe)

All MIT unless noted; all Godot 4 compatible. Godot itself is MIT — no engine-level concerns.

| Need | Pick | Status (r22 re-baseline, verified 2026-11-24) | Role |
|---|---|---|---|
| Dialogue | **[Godot Dialogue Manager](https://github.com/nathanhoad/godot_dialogue_manager)** (Nathan Hoad) | **v4.2.0** (Oct 30 2026), targets Godot 4.6+ — verified line for our 4.7.2, MIT; **vendored per D-03 rev 2 (r22, user ruling): the hand-rolled dialogue runtime was a placeholder and is replaced** | PRIMARY. Condition/mutation expressions native → stat-gated `(logic)` options for free; runtime is pull-based and **you own the choice-list UI** → our KotOR-aesthetic balloon (numbered full-sentence options) is a custom scene we write |
| Dialogue (alt) | [Dialogic 2](https://github.com/dialogic-godot/dialogic) | active but tags remain "2.0-alpha-N", needs Godot 4.5+, C# not first-class | Only if we want the visual timeline editor; Dialogue Manager fits better |
| AI / behavior | **[LimboAI](https://github.com/limbonaut/limboai)** | **1.8.x** (GDExtension "Godot 4.6 or higher"; module builds 4.7), MIT-style — **vendored per D-03 rev 2**; `BTPlayer.update_mode = MANUAL` is spec law (Ch4 §5, F-23) | BTPlayer (behavior trees) for companion combat AI + LimboHSM (hierarchical state machines) for game states; blackboard for shared knowledge |
| AI (alt) | [Beehave](https://github.com/bitbrain/beehave) | active | Lighter, GDScript-only, no HSM/blackboard — LimboAI wins |
| Camera | **[Phantom Camera](https://github.com/ramokz/phantom-camera)** | **v0.12** (Nov 17 2026), MIT — vendored per D-03 rev 2 | Priority-based virtual cameras: third-person follow + dead-zone framing + tweened blends → shoulder cam AND the dialog shot system |
| Cutscenes | **None adequate exists** — this is an ecosystem gap | — | We build a sequencer on AnimationPlayer (method-call/audio tracks) + Tween + Phantom Camera + Dialogue Manager; spec'd as a first-class system (Ch12's `sound`/`music`/`vfx` steps ride the cue/music registries, r22/F-18) |
| Pathfinding | **Godot built-ins** (D-151, user-ruled: Godot-native wherever possible) | NavigationServer3D + per-area NavigationRegion3D (the direct analog of per-module walkmeshes; static maps, `map_get_path`, iteration-id asserted stable); **NavigationAgent3D for party follow with RVO avoidance disabled — D-150 determinism, declared deviation**; NavigationLink3D for doorways/ledges; LOS via `PhysicsDirectSpaceState3D` raycasts on a walls mask (Ch8 §3) | The sim queries the server directly (headless-safe, synchronous on static maps) |
| Inventory | [gloot](https://github.com/peter-kish/gloot) (needs 4.4+) | active | Item prototypes w/ inheritance, ItemSlot nodes for the 9 equipment slots, serialization. Evaluate vs. custom Resources — a custom system may be simpler for our needs |
| Saves | **custom thin layer** | — | JSON/ConfigFile via FileAccess; avoid loading untrusted `.tres` (embedded-script execution risk). No dominant maintained addon exists |
| Testing | **[gdUnit4](https://github.com/MikeSchulze/gdUnit4)** (+ [gdUnit4Net](https://github.com/MikeSchulze/gdUnit4Net) if C#) | **v7.0.0 vendored and green on 4.7.2** (r22 correction: the r20 "v6.2.3" pin was the research-time figure; the engine ships v7) | Editor-integrated runner, input simulation (feel-testing the input map!), fuzzing, CLI for CI |
| RPG data (watch) | [Pandora](https://github.com/bitbrain/pandora) | self-declared alpha / not production-ready | Right concept (items/spells/quests DB with editor UI); don't bet on it yet — custom Resources are the plan |
| Outdoor dressing (optional) | [Terrain3D](https://github.com/TokisanGames/Terrain3D), [Scatter](https://github.com/HungryProton/scatter), [Gaea](https://github.com/gaea-godot/gaea) | all MIT, active | Only if a planet needs terrain |

**Built-ins to lean on instead of adding libs:** AnimationTree (state machine + BlendSpaces for locomotion/aim blending), Tween, AudioStreamInteractive (calm↔combat music transitions — Godot 4.3+), TranslationServer (CSV/POT localization), InputMap runtime remapping, CharacterBody3D.

**Excluded (copyleft):** godot-blender-exporter (GPL-2.0, unneeded anyway).

---

## 4. Format & engine-architecture reference notes (Odyssey internals)

Kept because they inform our engine's *shape*, even though we author original content:

- **GFF**: the generic "one struct, typed fields, lists of structs" container underlying UTC (creatures), UTI (items), UTD (doors), UTP (placeables), UTT (triggers), UTS (sounds), UTW (waypoints), ARE, GIT, DLG, PTH, IFO, GUI. Our analog: typed Godot `Resource` classes. 19 field types; our analog: exported Resource properties.
- **2DA**: flat tables with row IDs + default values, indexed by row or by a label column. Our analog: Resource-based tables (or CSV-imported), same lookup discipline (row index / label → columns).
- **TLK**: global string-ref table so every piece of text is an ID. Our analog: Godot translation keys with the same "text lives outside content files" discipline.
- **NWScript**: stack VM, big-endian, ~40 opcodes, no registers; engine functions called by index (`ACTION` opcode: routine index + arg count). Scripts attach to **creature/area/module events** — the event list is the useful part: OnSpawn, OnUserDefine, Heartbeat, OnPerception (seen/heard/vanished/inaudible), OnAttacked, OnDamaged, OnDisturbed, OnEndRound, OnDeath, OnDialogue, OnBlocked, OnEnter/Exit (areas), ModuleLoad/Start. Our analog: **no script VM** — an event bus on game objects with GDScript subscribers; keep the event taxonomy.
- **Perception**: engine-native seen/heard transitions (sight range, hearing range from `ranges.2da`) fire OnNotice. Our analog: vision cones + noise emitters feeding the AI blackboard.
- **Save**: nested archive; module state captured; enter-scripts skipped on restore. Our analog: explicit state snapshot + "fresh spawn vs restore" flag per area.

---

## 5. Flagged as unverified (do not treat as fact in the spec without further digging)

1. Attacks of opportunity (no source says KotOR has them).
2. Click-to-move on PC (no source found; likely absent).
3. K1-specific DLG field subset (camera/fade fields may be K2-only).
4. Per-class hit dice / saving throw / feat-cadence numeric tables (the 2DA hooks are verified: `classes.2da` columns `hitdie, skillpointbase, savingthrowtable, attackbonustable`; the numbers need a dump from a real install).
5. Computer spikes / repair kits / parts / stealth-field-generator specifics (manual not parseable in this pass; Steam manual link: https://store.steampowered.com/manual/32370).
6. Auto-pause option list; any difficulty effects beyond damage scaling.
7. Out-of-combat vitality regen; rest behavior.
8. Original engine fixed-vs-variable timestep (reimplementations use variable dt + wall-clock rounds).
9. Mouse-wheel zoom range in the original (reone implements none).
10. K-GFF / tk102's DLG Editor source availability (unverifiable); KOTOR Tool is closed freeware.

**If you own KotOR on Steam/GOG**, the offline pipeline for nailing these: PyKotor (LGPL, offline tool) can dump every 2DA/TLK from your own install — extracting numbers from your own copy for internal reference is the standard modding workflow; we still author original values in the game.

---

## 6. URL appendix (primary sources)

**Reimplementations:** reone (seedhartha/reone; fork modawan/reone) · KotOR.js (KobaltBlu/KotOR.js) · xoreos (xoreos/xoreos, xoreos-tools, xoreos-docs) · kjk (kjk-engine/kjk) · OpenAEO (nikamigaming-create/OpenAEO) · KotOR-Unity (reubenduncan/KotOR-Unity, GPL, archived)

**Never-open list:** sp00nznet/kotor-recomp · kolto-labs/kotor-sourceport

**Formats/tooling:** kolto-labs/kotor-formats · kolto-labs/odynsscomp · OpenKotOR/bioware-kaitai-formats · OpenKotOR/mdledit · CrispyW0nton/Ghost-Studio · OpenKotOR/PyKotor · OpenKotOR/HolocronToolset · OpenKotOR/kotorblender

**Key source files (for future reference trips):**
- reone: `include/reone/game/combat.h`, `src/libs/game/combat.cpp`, `src/libs/game/party.cpp`, `src/libs/game/camerastyles.cpp`, `src/libs/game/creaturespeeds.cpp`, `src/libs/game/gui/conversation.cpp`, `src/libs/game/camera/dialog.cpp`, `src/libs/game/object/module.cpp`
- xoreos: `src/engines/kotorbase/round.cpp`, `src/engines/kotorbase/types.h`, `src/aurora/dlgfile.cpp`, `src/aurora/nwscript/` — paths inside the [xoreos repo](https://github.com/xoreos/xoreos) (e.g. [round.cpp](https://github.com/xoreos/xoreos/blob/master/src/engines/kotorbase/round.cpp)); Torlack's NCS format spec is vendored in that same tree at `specs/torlack/ncs.html` — no local copy ships or is needed
- KotOR.js: `src/combat/CombatRound.ts`, `src/module/ModuleCreature.ts`, `src/module/ModuleCamera.ts`

**Gameplay documentation:** StrategyWiki KotOR pages (Controls, Combat, Force powers, Party, Experience, Character generation, Pazaak, Swoop racing, Ebon Hawk gunner station) · Wikipedia KotOR article (Odyssey Engine, RTWP description)

**Godot:** docs.godotengine.org — Navigation, Saving games, Internationalization, class_audioStreamInteractive · all addon repos in section 3.
