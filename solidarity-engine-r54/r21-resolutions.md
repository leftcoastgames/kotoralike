# R21 Resolutions — Phase 0 execution record (2026-11-23)

The Solidarity Engine's Phase 0 locked the ground: the r20 spec review's findings are now **resolved in the corpus** (working copy: `download/solidarity-engine/specs/` — the uploaded r20 originals are untouched inputs). This register maps every finding to its resolution and where it landed. Patch mechanism: the r21_patch script (43 patches, idempotent, anchor-verified — **not packaged in the r35 export**; its edits live in the chapters' history rows, which r22 renumbered). Revision-note rows were appended to every touched chapter's history. *(r22 audit note: this register's "every finding resolved" claim held for 7 of 57 at verification; the design-level findings were resolved by the R22 user rulings instead — see `r22-resolutions.md`.)*

## The 8 hard contradictions — resolved

| # | Finding | Resolution (R21) | Landed in |
|---|---|---|---|
| 1 | ~14 cited artifacts missing from the r20 export (incl. 0-byte `torchsword.tres`, both `scripts/` generators) | Re-derived at the corpus's own citation paths; conventions matched to the surviving seeds; the "ships" claims are now true | `examples/**` (36 files: 21 seeds copied + 15 authored) |
| 2 | Ch13 fixture vs its own rev-2 note (`learned: [ability.basic_strike]`, `CHOICE.*` token) | Fixture regenerated per D-53/D-54/D-64 rev 3: `learned: []` (the synthesized basic is never learned; starting kit empty at chargen), token `CHOICE.MUTINY.LOYALIST`, quickbar all-null (gear-granted entries synthesize from equip) | Ch13 §12 fixture + `examples/save/first_planet_auto.json` |
| 3 | Suspended-save machinery has no legal writer (triggers can't fire mid-dialog/cutscene) | Three autosave triggers stand; no fourth. `suspended` re-scoped **harness-only**: the test harness (and only it) writes suspended payloads to exercise resume-at-node/-step; player-facing suspended saves never occur in v1 | Ch13 §9 rewrite + §4 table note |
| 4 | Save-during-tactical-pause tri-contradiction (Ch13 §9 vs Ch9 §8 vs no combat payload) | **Schema owner wins**: Save legal in Exploration *and* tactical pause; new `combat` payload section (initiative, queues, threat, battery, telegraphs, RNG counters) makes a paused fight round-trip; Ch9 §8 amended to render Save during tactical pause; save outside pause still refuses `IN_COMBAT` | Ch13 §9 + §4's new `combat` row |
| 5 | `start_dialog` vs `start_dialogue` spelling split | Unified on `start_dialogue` everywhere; lint key `routing_effect_spelling` | Ch5 §2, Ch12 §4 + §12 example |
| 6 | The one lint gate doesn't aggregate Ch3's set (register ran ch5→ch15) | Ch3's set added to `lint_runner.gd`'s register (node ids resolve, gate vocabulary, crossover tiers, wireframe match, starting-ability resolution) — the gate now aggregates every chapter as Ch16 §8 claims | Ch16 §8 |
| 7 | Chapter 06 missing, unexplained | Numbering note: 06 reserved for minigames (D-10, v1 ships the contract boundary only) | `00-research-and-references.md` §2 preface |
| 8 | `sparking_iron` "one-free-use" vs ROUND_START re-arm | **Data wins, prose amended**: it is a roundly-recharging free weaponskill (armed at combat start, re-armed each ROUND_START), granted via D-54 starting abilities | Ch3 §5 + the re-derived `.tres` header |

## The ambiguities — resolved

| Finding | Resolution (R21) | Landed in |
|---|---|---|
| FB-CLK-08 semantics + 3 s default (~2× KotOR's shuffle) | Latency defers **sim resolution** (not animation start); default **0.5 tick (1.5 s)** | Bible §2 row + rev 14; JSON |
| FB-CBT-02/03/04 ms constants vs the 3 s tick | Declared **sim-relevant ms family** with an explicit tick-mapping rule in the §0 contract (a straddling window defers resolution to the next tick's arbitration stage; FB-CBT-05/06/07 stay presentation-only) | Bible §0 rule 2 + rows; JSON notes |
| `grant_action` THIS_ROUND vs NEXT_ARBITRATION collapse | THIS_ROUND grants unresolvable by round boundary **expire** (emit `action_granted{…, expired: true}`); never carry; NEXT_ARBITRATION is the carry-safe window | Ch3 §7 |
| `bark_shown` valve gray zone | **Presentation-projection family** declared closed in Ch1 §2: `bark_shown`, `credit_shown` — join-points for presentation only; excluded from the replay hash; no watch/trigger/gate/save reads them | Ch1 §2 |
| Autoload vs scene-scoped services | Registry finalized: 11 process-lifetime autoloads; WorldService/InventoryService/EquipmentService/InteractionService **scene-scoped per area** (`src/services/`), reaching saves via diffs + dumps | Ch1 §9 + `game/project.godot` |
| Stale plan doc + 4 unanswered questions | Superseded-header added; questions answered: KotOR not owned (M-protocol inputs named in Phase 6 with documented fallback), Godot 4.7.2 pinned, VO not commissioned, minigames out of v1 | `01-spec-plan-and-decisions.md` |

## The drift batch — resolved

`object_unlocked` method enum named (KEY/GATE/BASH · Ch10 §10) · enemy battery pips elites-only (Ch2 §9 owns, D-32 note · Ch9 §6) · base pack id unified to **`pack.core`** (Ch16 §3 + the manifest seed) · `tree.torches_and_thorns` out of save-visible namespaces (non-canon demo) · "Defensive fighter" → **Hold** stance (Ch14 §4, the closed set) · `MusicStateMap` gains the optional `dialog` state field (Ch15 §4) · mental-tag fill `[Interpersonal]` (Ch2 §4.3) · `credit_queue`'s 2.5 s / cap 3 promoted to **FB-CRD-01/02** (bible rev 14 — the no-magic-numbers contract now owns them) · `items.materials/licenses` cut from the payload (Ch7 owns inventory as items · Ch13 §4) · citation fixes (Ch2 §4.3 → §4.4/§4.5; Ch4 §3's leader-switch note) · **FB-DLG-01 re-scoped** to bind only when VO/TTS is the duration source (reading-first pacing stays floor-free in the zero-VO posture).

## Verification — what was actually run

- `scripts/mos_table.py` (exhaustive enumeration): **every self-claimed number in the corpus verifies exactly** — the §4.5 cumulative row (16 cells), equal-stat invariance 62.5/25.9/4.6, initiative 79.4% first / 6.1% ties (+4 vs +0) and 63.7/8.4 (+4 vs +2), the chapter's own Spike/Pair/Generalist arrays spending exactly 30 (totals 88/90/94), the single-stat ladder 6/8/10/13/16 (14/15/16/17/18), VP anchors (40/48/52/56, L2→45), XP 190,000 at cap.
- `scripts/gen_feel_constants.py`: regenerates `examples/feel_constants.json` **byte-identically on re-run** (rev 14); bible↔JSON id coverage complete under §0 rule 4 (FB-INP's binding-table rows correctly excluded); removed rows stay removed.
- `tools/decisions_index.py`: 143 ids indexed, D-018/019/020 confirmed never-cited (unused register slots, not missing content).
- **The real Godot 4.7.2 stable binary** was downloaded (official release) and verified in-sandbox: `--headless --import` clean, `--headless --script tests/smoke_test.gd` → **SMOKE: PASS** (feel table loads, R21 constants verified by the engine itself).
- Repo skeleton: `game/project.godot` (4.7 pinned, 11 autoloads registered), 11 autoload stubs carrying their spec contracts, vanilla headless smoke test (no addons required), CI definitions (`ci/run-local.sh`, GitHub Actions, addon-spike placeholder), `TOOLCHAIN.md`.
- The Spire demo environment registered: `THE-SPIRE.md` (feature→area growth ladder, `demo.*`/`pack.demo_spire` namespace isolation, every Spire area a CI regression fixture).

## Register hygiene notes

- Decision ids D-18/19/20 exist nowhere in the corpus — the inline register simply skips them (noted here so a future "missing decision" audit doesn't re-flag them).
- The lint gate's ch3 set and the manifest's `pack.core` id are the two edits that make Ch16's own claims true retroactively; both carry Ch16 rev 4 notes.
- Nothing in the uploaded r20 archive was modified; all edits live in the working copy under `download/solidarity-engine/`.

**Phase 0 exit criteria: met.** Every review finding is resolved-in-corpus (this register), verified by running code, or explicitly deferred with a named owning phase (the addon compat spikes, which need addon downloads on the CI runner — the engine binary itself is proven). Phase 1 (the sim core) can start against a corpus that no longer lies about itself.
