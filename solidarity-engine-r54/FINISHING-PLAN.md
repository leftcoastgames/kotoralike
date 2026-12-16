# The Engine Finishing Plan — r27 → spec r20 complete — COMPLETE (r35, 2026-11-23): phases 7–14 delivered; the ladder closes; what remains are content milestones measured by AC-16's gate

Registered 2026-11-23, after the r27 conformance audit ([gap analysis](download/solidarity-engine-r27-gap-analysis.docx)).
Working copy: `work/solidarity-engine/` (the uploaded r27 zip is an untouched input).
**Canon rule (user, 2026-11-23): wherever the implemented engine deviates from spec r20, implement r20** — deviations are temporary gap fillers. The R21 resolution register stays binding where it *amends* r20 without contradicting it (saves during tactical pause, suspended saves as harness-only, FB-CLK-08, `pack.core`, `start_dialogue` spelling, the 0.5-tick FB-CLK-08 default); where r20 is silent or self-contradictory, the engine records a ruling in `DECISIONS-ENGINE.md` and moves on.

## Verification protocol (every step)

1. `GODOT_BIN=…/Godot_v4.7.2-stable_linux.x86_64 bash ci/run-local.sh` style, decomposed:
   - `--headless --import .` (resource import)
   - gdUnit4 suite (`res://tests/`) — **must stay 120/120 + new tests green, 0 failures**
   - `lint_runner.gd` — gate must stay OPEN (and its new checks pass)
   - `balance_harness.tscn --quick` — ladder cells stay in-band
   - `gen_feel_constants.py --check`, `mos_table.py`, `decisions_index.py`
2. `gdlint`/`gdparse` on every touched file (D-08 toolchain discipline).
3. Golden-replay hashes: the existing fixtures (bunk-room fight, golden session) must remain byte-stable unless the step *intends* a stream change (then fixtures are re-derived, and the change is named in the step report).
4. Every fix lands with a test that fails before it and passes after (the engine's own phase discipline).

**Baseline (recorded 2026-11-23, this sandbox):** 120/120 tests green (1s); lint gate OPEN at 19 sets but `cutscene_service.gd` fails to compile under `-s` script mode (bare `ChoiceMemory` autoload identifier) and the failure is silently absorbed; feel-gen/mos/decisions-index green. **Note:** phase reports claim 121 tests; the suite reports 120 — bookkeeping drift, not a missing test (file count and per-suite counts add to 120).

---

## Phase 7 — Wiring & canon (the audit's "islands")

> Goal: make what exists true, and make every deviation from r20 either fixed or a recorded ruling. No new subsystems.

### 7.1 RNG counter integrity (D-143) — the determinism hole
- `rng_streams.gd`: `d6()` is the only counted draw; `inventory_service.gd:80` (`loot` randf) and `:188` (`item_heal` randi_range) draw from `stream()` without counting.
- Fix: count **every** draw by draw-count, not d6-restore: restore fast-forwards each stream by its recorded **draw count** regardless of distribution. Implement `draw(name)`-level counting inside `stream()` wrapper calls: add `randf()`/`randi_range()` wrapper methods on RngStreams that count, and route all call sites through them.
- Also: `check:<STAT>` stream key must be derived from the stat **actually used** in the roll (D-143: "which consumer specifies exactly which stream it wants" — the attacker's best stat), not `attack_stats[0]`. (Falls out of 7.2.)
- Test: fork test that draws loot + heals before forking; both forks byte-identical after restore.

### 7.2 Equipment wired into combat (D-34 rev 3 / D-74 / D-75 rev 2)
- `combat_director.gd:_resolve`: replace `actor.stats` reads with effective-stat assembly:
  - attack: best of pair via **effective** ATTACK values (bought + ATTACK-scoped bonuses)
  - defense: `effective_defense` (best-of base+bonuses, overrides best-of)
  - weapon pair inheritance: both weapon slots; when both equipped, `weapon_pair_choose_better` picks the weapon whose pairs the attack uses
  - `is_weapon_attack` → weapon's `damage_base` (not ability's own base) and weapon's declared pairs (ability-declared pairs override; tag fills omissions)
- `SimActor.effective()` gains an optional equipment service reference (injectable; `scope` param already exists for this).
- Damage: `RulesMath.ladder_damage(weapon.damage_base or ability base)` — D-53: the universal basic attack is **synthesized from the equipped weapon's stat pairs and damage base** (mods: 0, no effects, never learned). `ability.basic_strike` .tres stays as the *fallback* for unarmed actors; when the attacker has an equipped weapon, the engine synthesizes (weapon pairs + weapon damage base, mods 0).
- `granted_abilities` from equipment join `weaponskills()`' arming candidates (D-75 rev 2: while equipped the character HAS the ability).
- Party purity tests (AC-7.3's gear-changes-derived-VP-by-zero) stay green; add a fork/replay test with equipped gear.
- Tests: existing equipment tests stay green; new: same fight, gear vs no gear, damage differs per effective stats; two-weapon choose-better in a live resolve.

### 7.3 XP pipeline wired (D-27, AC-3.2/3.3, AC-8.7)
- Kill path: `combat_director.gd` kill → award XP through `Progression.award_xp` to the captain + every companion (active **and benched**) at 80%; captain full. Replace the current `xp_gained` emit-only path.
- **Kill credit = highest cumulative damage, ties by actor ID** (AC-8.7): track per-actor damage ledger in the director across the combat; `kill_credit{killer, victim}` reflects the ledger winner, not the last hitter.
- Watch/trigger `xp_award` effects: same treatment (`watches.gd` / `world_service.gd` / `cutscene_service.gd`): award to captain full + companions 80%.
- Test: fight to a kill; captain XP = bounty, companion = floor(0.8×); two-threshold award queues two picks (AC-3.2's untested clause).

### 7.4 Party save section real (Ch13 §4 / AC-4.13)
- `sim.dump()`: build `party` from live state: active (≤3), bench, leader id, stances per companion, solo_mode, auto_level flags, per-companion flags.
- `restore()`: apply it back (leader flag, stances, composition) — party round-trips for real; add save-load-save byte-stability test for the party section.
- Enforce D-28 rev 2 active ceiling 3 at `add_actor`/join (party service / composition layer), with `party_changed` refusing over-cap.

### 7.5 Grant rate-limit reset (FB-CBT-29)
- `sim._grant_fired` keys are "ability@round"; round indices restart per combat → cross-combat suppression bug. Fix: include `combat_start_tick` in the key (combat-local identity) or clear on `enter_combat`. Test: grant fires in combat A round 0; new combat same round index → fires.

### 7.6 Cutscene clock freeze + terminator routing (Ch12 §2/§7)
- `cutscene_service.start()` must transition the state machine: state = CUTSCENE, `sim.frozen = true`; end/skip/interrupt restores to EXPLORATION (via the state machine, emitting `sim_state_changed`).
- `terminate`/`skip` route the terminator: `advance_state` (FSM edge), `transition` (world route), `start_combat`, `return_to_dialog`, `end` — via the composition's existing `ws.route` hooks (start_cutscene_requested etc.), keeping the service pure (routing returns through the caller).
- `skip()` applies the terminator's `relocate` exactly as `terminate()` does (D-106 skip-equivalence bug — the audit's finding #2): skip folds the terminator WITH its relocate.
- `force_combat` during cutscene: world_service checks `dialogue_active` only — extend to cutscene playing (cutscene_ended{INTERRUPTED} first, then SCRIPT entry) (D-109).
- Watches: `evaluate()` already skips during Dialog; also skip while cutscene `playing` (markers apply immediately; once-watches fire first tick after).
- Tests: cutscene start freezes clock (advance returns 0); skip-vs-play end state identical incl. relocate; mid-cutscene force_combat interrupts.

### 7.7 Reason codes closed (D-144)
- Replace invented codes: `IN_DIALOG` (dialogue-deaf non-dialog intents) → spec has no such code; the spec's Dialog state means the *conversation screen owns input*, movement dropped. Ruling: drop silently (the spec says "movement dropped, not queued" — Ch9 §3) — only queue-able action intents would reject; per Ch1 §8 the right code for an action intent during Dialog is… none is defined; **ruling: reject with IN_COMBAT is wrong; per Ch5 §2 entry-only rejection. The engine records: non-dialog intents during Dialog are dropped, matching Ch9 §3 "the world goes deaf."** Remove IN_DIALOG entirely.
- `NOT_PRESENT` (dialog option not present) → per Ch5 §9 presence handling: **hide unavailable presence-tagged options, never reject** — implement hiding at the bridge (option list filters if-present against participants), delete NOT_PRESENT.
- `MIGRATION_MISSING:n` → the spec says a gap in the migration chain refuses… Ch13 §6 doesn't name a code for this case (NEWER_FORMAT is for newer; CORRUPT is for hash). Ruling: `MIGRATION_MISSING:<from>` stays as a **diagnostic detail inside a CORRUPT refusal** (a save the build can't migrate is not loadable = corrupt-class). Actually — re-reading: Ch13 §6 says forward-compat is "a named error" via NEWER_FORMAT; a chain gap is a *build defect* hit only by fixtures. Ruling recorded: chain-gap refusals use `NEWER_FORMAT` with detail `chain_gap:<from>`. (Prevents new enum entries.)
- `OUT_OF_STOCK` (inventory remove more than held): Ch7 defines no such code; the closest is BAD_SLOT? No — ruling: removing more than held is an **UNRESOLVED_ID-class** refusal? No… it's not unresolved. Ruling: `BAD_SLOT` is slot-shape; over-draw is a UI-impossible state; engine records: `CARRY_CAP` for printer-at-cap stays per D-76's "rejects with the cap reason" — Ch7 AC-7.9 says "the printer rejects with the cap reason" and the reason-code list has no cap code, so **ruling: CARRY_CAP and LICENSE_REQUIRED stay as engine codes recorded in DECISIONS-ENGINE.md as a proposed r-spec addition** (the alternative — collapsing to SERVICE_GATE — would lose required player feedback).
- Emit `ALREADY_OPEN` where the interaction service re-opens a looted container (currently silent/re-emits station_enabled); emit `MISSING_PACK` from save load when packs absent; emit `save_refused{IN_COMBAT}` from save attempts during combat (save service legality).
- `sim_defs.gd` Reason enum stays the closed 17; engine-extra codes live in a separate const block with a comment pointing at DECISIONS-ENGINE.md.
- Tests: presence option hidden not rejected; migration chain-gap refusal; ALREADY_OPEN on re-open; save IN_COMBAT refusal.

### 7.8 Feel constants canonical everywhere (bible §0)
- `FeelConstants.get_value()` stays; **delete local const re-declarations** in `audio_service.gd` (FB_AUD_01..06, FB_DLG_04), `credits_service.gd` (MIN_DISPLAY→FB-CRD-01), `cutscene_service.gd` (0.05→FB-DLG-04-derived, 3.0→FB-CUT-03), `dialogue_bridge.gd` (25.0/10.0 → FB-DLG-04/FB-DLG-01), `threat_table.gd` (FB-CBT-19/20), `combat_director.gd` (DIFFICULTY_SCALE→FB-CBT-09; proximity radius→FB-CBT-20), `battery.gd`/`sim.gd` (3.0 tick→FB-CLK-01 — but careful: `sim.advance` uses 3.0 and the bible stores ticks; use the s-value from JSON with a comment).
- Value drifts fixed by this: FB-DLG-04 16→20 cps (audio pacing), FB-AUD-02 1.5→2.0, FB-AUD-03 0.25→−12dB (add dB→linear conversion helper), FB-AUD-04 2.0→0.8, FB-AUD-05 2.0→1.5, FB-AUD-06 8→3, FB-CRD-01 3.5→2.5, dialogue bridge pacing 25→20 cps, cutscene line floor 3.0 stays (FB-CUT-03=3.0 ✓), dialogue node floor 10.0 (FB-DLG-01=10 ✓ but bridge passes hardcoded 25 cps).
- Services are RefCounted, not autoloads — they receive a `feel` interface (constructor injection; tests pass a stub table) rather than reaching a Node autoload: keeps headless purity and valve (no engine autoload dependency for presentation services either — inject the same projection).
- Boot: `feel_constants.gd` — missing file/ID = **boot failure** (AC-1.1): `_ready` asserts table non-empty and every bible id present (schema_version check); the JSON moves under `res://` (vendored copy — see 7.12).
- Test: AC-1.1 real (missing id fails boot — construct-time check with stub); a drift test asserting audio pacing uses the table value (pass table with 20, expect duration = len/20).

### 7.9 ChoiceMemory writes visible to replay (Ch5 §6)
- `choice_flag_set` must enter the sim event log (currently EventBus-only). ChoiceMemory is an autoload; the sim's `events_emit` is sim-owned. Ruling: ChoiceMemory gains `sim_emit` hook injection: composition wires `ChoiceMemory.on_write = func(e): sim.events_emit(...)` at boot; bridge/watches/cutscene mutations ride the tick flush like every event. (The valve holds: ChoiceMemory is sim-side.)
- Test: golden-session replay hash includes choice writes (fixture re-derived once, named).

### 7.10 Initiative position (Ch2 §10)
- `initiative_rolled{actor, score, position}`: compute position from the sorted order (1-based rank); `reinforcement_join` slots positions too. `dump_combat` already records them; make the event payload right.

### 7.11 Lint gate honesty (Ch16 §8)
- **Register vs executed**: `_check("register_complete", true)` is hardcoded — replace with: every set in SETS must have executed at least one `_check` (track executed set ids in `_run`; `register_complete` fails if any declared set has zero checks). Then implement or delete the dead sets (see below).
- Implement now (cheap, real):
  - `ch12_terminator_targets`: every terminator's exit target exists (COLD_OPEN's advance_state → CHAR_GEN legal edge; transition → area exists; start_combat → encounter exists; return_to_dialog → node exists in the convo).
  - `ch15_earcone_template_pairs` & `ch10_narration_coverage` & `ch16_credit_narration_coverage`: narration templates don't exist yet — **delete from the register** (honest) rather than fake them; they return with Phase 11 (UI/narration) and Phase 12. Same for `ch5_tag_grammar`, `ch7_tooltip_constructible`, `ch7_icon_refs_ride_ids`, `ch9_focus_orders_versioned`, `ch11_cam_tags_valid`, `ch14_sequence_ids_resolve`, `ch14_anim_vocabulary_closed`, `ch13_golden_saves_load`? — golden saves load: implementable now (load the fixture saves through the chain → cheap and real). The rest (tag grammar, tooltips, icons, focus orders, cam tags, sequences) depend on missing subsystems — delete from register with a note in DECISIONS-ENGINE.md; re-add per phase.
  - `ch3_tree_topology` / `ch3_gate_vocabulary`: rename the area-lock check to its true name (`ch8_gate_vocabulary` or keep id but fix what it checks); tree topology lands in Phase 9 with TreeData — **removed from register until then** (honest).
  - `ch3_starting_abilities` stays (real).
- **Script-load failures must close the gate**: every `load()` in `_run` checks null AND `push_error` presence is not enough — check `GDScript.is_compiled()`/`reload()` status; a failed load = failure (this is what silently absorbed cutscene_service). Fix the root cause too (7.13).
- CI: `run-local.sh` runs the gate **unconditionally** (it's headless; the Xvfb guard was for visual runs — verify: lint runs headless, so hoist it out of the Xvfb branch), and add `--seed-violation` as a separate CI step proving exit 1.
- `ch16_zero_ai_provenance`: replace substring 'ai' match with word-boundary/exact-token check against a prohibited-terms list (`generated`, `ai-generated`, `gpt`, `midjourney` etc.) — no false Aida.

### 7.12 Project hygiene
- Vendor `feel_constants.json` under `res://` (currently `res://../examples/` — breaks PCK export; the engine's own bible §0 says the projection ships with the build). Keep `examples/feel_constants.json` as the source-of-truth copy (gen script writes both, or the game reads `res://content/core/feel_constants.json`); gen script's `--check` continues to assert byte-equality of both.
- `cutscene_service.gd` & any other sim file using bare `ChoiceMemory`/`DataDB` autoload identifiers: **inject via constructor/param** (keeps `-s` script mode compiling — fixes the lint gate load failure at the root). Audit all `src/sim/**` + `src/presentation/**` for bare autoload references.
- `pack_manifest.gd`: `solidarity.core` → `pack.core` (D-146/R21; the working-copy spec locks it).
- `ci/github-actions.yml` → `.github/workflows/ci.yml` (so it can ever trigger; fix job names to the real commands).
- `ci/addon_spikes.sh`: make it honest — either run real add-on presence checks (addons/ dir listing vs the three missing addons → **fail open** is wrong; report as pending-with-exit-0 but print PENDING loudly, and the CI step name says "pending") or delete the step; record the addon ruling (vendor vs ratify hand-rolled) as an OPEN ITEM in DECISIONS-ENGINE.md for the user.
- `test count bookkeeping`: phase reports say 121; suite says 120 — correct the reports' arithmetic in a note (do not rewrite history; add an erratum line to phase6-report).
- Add `scripts/spec_check.py` port task → Phase 13 (not Step 1).
- Missing script seeds: `examples/trees/torches_and_thorns.tres` references `res://src/data/tree_data.gd` which doesn't exist — Phase 9. Note in DECISIONS--engine.

### 7.13 Combat canon smalls (Ch1/Ch2)
- **BT claim rule (D-59)**: phase4's `a.queue.append(...)` → claims must fill *empty arbitration slots*, never append to the player's 4-slot queue. Restructure: the director holds a per-tick `_bt_claims` map; arbitration pops the player queue head OR the BT claim if the queue is empty (claims vanish if the player claimed). This kills the "BT appends into the player queue" divergence and matches AC-4.5's property.
- **Threat completion (D-42)**: `on_heal` caller (heal effects/items → director hook); proximity: only *un-engaged* enemies (an enemy that has acted against you this combat is engaged); `threat_lead_changed` emit when an enemy's selection lead changes (track per-enemy previous lead; emit on change).
- **Tactical auto-pause (AC-1.12, D-23)**: fires between ticks at combat-local round boundaries (FB-CLK-09) — engage pause via state machine `push_pause("tactical")` when enabled in profile (default on; profile field `tactical_autopause: true`); releases on player input (input router emits intent → pop). Scope: the pause *mechanism* + profile flag + round-boundary trigger; input-release wiring lands with InputRouter integration in Phase 11 — implement sim-side trigger now, testable headless.
- **PLAYER_ATTACK entry (Ch2 §2)**: attack intent on a hostile while out of combat → enter_combat(PLAYER_ATTACK). Wire in phase2 ingest: non-combat attack intent targets a hostile → entry first, then queue.
- **OUT_OF_RANGE requeue (AC-1.13)**: at ingest (or arbitration), attack on target beyond FB-CBT-12 (2.0 m melee, [M] pending M-07 — use the constant) → set nav_target, requeue slot (emit intent_rejected{OUT_OF_RANGE} + requeue semantics: stays head, resolves when within range). Simple loop-guard: if already within range per mocked positions, resolve.
- **`_journal_sync` pass stub → implement combat log lines** (phase 9): tick-stamped lines in the Ch2 §12 format appended to a `combat_log` projection (sim-side list, presentation reads) — the audit found lines lacking round indices; log lines carry `{tick, round, text_key}`.
- **kill_credit → ledger** (part of 7.3).
- **`actor_died` event** (Ch1 §8 catalog): hostile death currently emits kill_credit only; add `actor_died{actor, killer}` (catalog declares it) — check Ch2 §12 additions before adding payload shape.

### 7.14 Test count & CI ratchet
- `ci/run-local.sh`: hoist lint + feel-gen + mos + decisions-index out of the Xvfb branch (all headless); keep visual suite Xvfb-gated; add the `--seed-violation` proof as its own step; echo test counts per phase file.
- New tests land in `tests/test_ac_phase7.gd` (or extend ch1/ch2 files where they belong).

**Exit criteria 7:** suite green incl. new tests; RNG fork test with loot+heal draws; equipment changes fight outcomes; XP awards flow to sheets; party section round-trips; grant reset test; cutscene freeze/routing/skip-equivalence tests; reason-code closure test (enum closed, no invented strings in runtime paths); feel table injected and canonical (drift test); lint gate honest (register==executed, no silent load failures, seed-violation proves exit 1); replays re-derived where intended, byte-stable after.

---

## Phase 8 — Combat completeness (Ch2 full)
Grenades/AoE pipeline (D-40: throw intent, `aoe:<target>` streams, FB-CBT-23/24/25/27, `aoe_resolved`, `damage_applied` for non-action damage, friendly fire ON); enemy telegraphs (`telegraph_started{actor, ability, resolve_tick}` + battery bosses D-16/D-32); harness cells: stacked-MOS distribution + effective-stat delta + dmg_tiers real (damage_applied fed); 1000-tick/3-actor fuzz (AC-1.4) + 500-tick committed replay fixture (AC-1.14); 10k ladder summary artifact committed.

## Phase 9 — Trees & progression content (Ch3 full)
TreeData/TreeNode schemas; row gates + crossover bands; pick validation; author the 3 trees (toward 60 abilities, D-55 wireframe); chain inspector (player + dev surfaces); auto-level (D-56 opt-in) + downed-handoff wiring; `grant_action: BASIC` resolution; harness point-buy/crossover/pacing cells; lint sets restored (`ch3_tree_topology`, real gate vocabulary).

## Phase 10 — World & interaction depth (Ch8/Ch10 full)
Bash + breakage (`bash` stream, FB-INT-07, noise ping, contents_broken) ; mines (disarm gate STAT_TOO_LOW, proximity detonation via AoE); barks (D-66, `bark` stream, FB-DLG-06 wall-clock cooldown); NPC reactions on ChoiceMemory (D-87, reaction_fired diff field); corpse containers (drops → loot draw on first open); solo mode (D-58, V-key toggle, pinning); follow steering/formation/rubber-band (AC-4.8/4.9, NavigationAgent3D); idle/active regime gating (idle creatures skip phase-4 BT + threat); navmesh + patrol routes; areas: bridge (mutiny conversation as area), hold, docks (the Spire ladder's remaining rooms); fail-forward lint; D-146 namespaces audit (demo vs canon).

## Phase 11 — Player-facing UI (Ch9 full)
Esc hub real tabs (Journal, Characters, Abilities+chain inspector, Options, Load/Save slot grid D-115 with integrity badges + recovery offer, Map, Messages/credits queue); quickbar widget (7 slots, per-character pages D-68, persisted in profile section); minimap + full map (visited-only fog D-71); options + input remap + settings profile full fields (D-96) hot-applied + persisted; accessibility surface (focus model D-21, screen-reader mode, subtitles size, UI scale, high-contrast); InputRouter quickbar-slot key semantics unified (1–7 all immediate-invoke); HUD interactivity (queue drag/assign/cancel, portrait click-to-target, revive prompt, overhead state icons); narration templates (D-95) + TTS transport via DisplayServer.tts (the stub gets real); restored focus lint set.

## Phase 12 — Presentation media (Ch14/Ch15/Ch11/Ch12 remainder)
AnimationTree locomotion (D-119), AnimSequenceData registry as the ONE timing source (windup/contact/recover; audio reads it — the inverted dependency fixed), choreography registry + cutscene anim consumption, lipsync channel (D-122), hook attachment on equip (D-123, +hook_mouth), mid-contact camera guard (D-124); real audio buses/streams wired in the rendered host (AudioStreamPlayers, bus layout, ducking via real gains), cue content breadth + earcones + narration twins, replace-oldest retrigger (D-131), distance culling; camera comfort suite (D-103), manual orbit/zoom input wiring (D-100), dialog cam tags routing (D-102), play_shot_list consumption; cutscene staging/marks parking + re-form, hold-to-confirm skip (FB-CUT-04), narration parity; TLK store + translation keys (D-63); addon ruling executed (vendor DM/LimboAI/Phantom Camera or ratify hand-rolled as spec revision — user decision point).

## Phase 13 — Pipeline honesty (Ch16 full)
Content migration GDScript dicts → pack data (areas/dialogue/items/interactables as resources; D-132); PCK export presets + layering (core→chapter→patch); packs recorded in saves + MISSING_PACK refusal real; port `scripts/spec_check.py` (catalog-diff, wireframe topology, citation closure) into CI; save-visible id enumeration + rename fixture (AC-16.3); import pipeline + localization scaffolding (D-136); zero-AI provenance lint hardened; credits narration set restored; export/presets + README/LICENSE; D-146 namespace lint.

---

## Rulings needed from the user (open items)
1. **Addons (D-03)**: vendor Dialogue Manager / LimboAI / Phantom Camera and port, or ratify the hand-rolled runtime/rig/BT as a spec revision? (Phase 12 gate; the working-copy spec currently mandates vendors the code doesn't contain.)
2. **Printer refusal codes**: CARRY_CAP / LICENSE_REQUIRED are engine inventions not in D-144's enum — keep as engine-registered additions (proposed spec revision), or collapse into SERVICE_GATE?
3. **121 vs 120 test count**: bookkeeping erratum noted; nothing missing.

## Handoff protocol
Each phase ends with: step report (`phaseN-report.md` appended or new), DECISIONS-ENGINE.md rulings appended, HANDOFF.md updated (state of the world, what's next, how to verify), full verification protocol run + pasted results, and the work tree packaged to `download/` as `solidarity-engine-rNN.zip`.
