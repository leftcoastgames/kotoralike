# DECISIONS-ENGINE.md — engine-side rulings register (r28)

The spec (r20 + the R21 resolution register) is canonical. This file records
every place the engine had to make a call the spec leaves open, plus engine
codes awaiting spec adoption. Format mirrors DECISIONS.md (E-nnn, rev markers).

- **E-101 (r28)** Counter fast-forward replays the ORIGINAL primitive per
  purpose: `loot` streams fast-forward with `randf()`, everything else with
  `randi_range(1,6)` (the d6 primitive). D-143 says counters continue "by
  name"; it doesn't say how to fast-forward across distributions. Rationale:
  RandomNumberGenerator consumes different state per primitive, so a
  distribution-blind replay would diverge. The purpose vocabulary is closed
  (D-143), so the mapping is total.
- **E-102 (r28)** `combat_started{participants}` and all order-sensitive event
  payloads sort by actor id. Ch1 §6 requires stable key order; insertion order
  is construction history, not sim state (a trunk and a fork legitimately
  build their actor lists in different orders — the fork corpus proved the
  event bytes must not depend on it).
- **E-103 (r28)** `restore_counters` ADOPTS the recorded counts as the new
  baseline (streams materialize lazily without re-zeroing counters). A fork
  that saves again records the carried counts, so fork-chains stay byte-stable
  (proven by test_rng_fork_of_fork_counters_adopt).
- **E-104 (r28, Phase 7)** Printer refusal codes `CARRY_CAP` and
  `LICENSE_REQUIRED` are engine codes not in D-144's closed enum. The spec's
  AC-7.9 says "the printer rejects with the cap reason" without naming a code.
  Ruling: they stay ENGINE-SIDE as a proposed spec addition (collapsing into
  SERVICE_GATE would lose required player feedback — "you cannot carry more"
  vs "gate refused"). Adopt or rename at the next spec revision.
- **E-105 (r28, Phase 7)** Migration chain-gap refusals use `NEWER_FORMAT`
  with `detail: "chain_gap:<from>"`. D-144 has no chain-gap code; the state
  ("this build cannot load this save") is NEWER_FORMAT-class. A gap is a
  build defect hit only by fixtures.
- **E-106 (r28, Phase 7)** Out-of-range weapon attacks requeue at the queue
  HEAD via `grant_head` (AC-1.13 "requeues"); a BT claim does NOT requeue (a
  claim is ephemeral per D-59 — it sets the approach and re-claims next tick).
  The kinematic stand-in advances 2.0 m/tick (documented placeholder; FB-MOV
  -01/02 are [M] pending M-01, measured in Phase 12).
- **E-107 (r28, Phase 7)** D-28's active-party ceiling (3) enforces at
  `Sim.add_actor` with an `intent_rejected{BAD_SLOT}` event (no crash path);
  the composition routes the would-be fourth member to the bench.
- **E-108 (r28, Phase 7)** Feel constants: the projection is vendored at
  `game/content/core/feel_constants.json` (PCK-export path) with the source
  copy at `examples/feel_constants.json`; the generator writes both and
  `--check` gates both byte-identical. Services receive a `FeelTable` by
  injection (no autoload reach from src/sim — script-mode compile safety).

## Open items

- **O-1** Addons (user decision, blocks Phase 12): vendor Dialogue Manager /
  LimboAI / Phantom Camera, or ratify the hand-rolled equivalents as a spec
  revision. Only gdUnit4 is vendored today.
- **O-2** `spawn_hostile` with an unresolvable creature id asserts (editor)
  but is silent in release — should emit `intent_rejected{UNRESOLVED_ID}`
  instead. Cosmetic; folded into Phase 10's world work.

## Phase 10 rulings (r31, 2026-11-23)

- **E-104 (corpse discipline):** a hostile with a `drops` table despawns
  into a corpse container (`corpse.<actor_id>`) at the death position;
  a table-less creature leaves NO corpse — no empty husks that read as
  lootable. Corpses resolve through the sim's db by `creature_id`, so
  dynamically spawned hostiles (reinforcements, ambushes) leave bodies
  too. Loot rides Ch7 §11 exactly: one draw on first open from
  `stream(corpse_id, "loot")`, looted-state in the world diff.
- **E-105 (nav LOS semantics):** AoE LOS is BINARY and measured from the
  BLAST CENTER to each radius-qualified target, against full-height wall
  segments in the area's `nav_graph.blockers`. A blocked target is
  excluded from the contest entirely (no partial cover, no contest mods —
  D-40 rev 2's radius is the only softening) and reported in
  `aoe_blocked{target, by}`. Sims without a world ref have no blockers:
  bare-sim behavior is byte-identical to pre-r31 (golden-hash safety,
  proven by test).
- **E-106 (reaction grammar):** D-87 reaction rules are the trigger
  grammar pointed at NPCs — `{id, npc, when, effects, once, bark}` with
  ChoiceMemory conditions and watch-vocabulary effects. There is no
  second scripting system (D-81 unchanged). Once-rules persist in the
  diff's `reaction_fired[]` (backfilled for older saves); always-on
  rules re-evaluate every world pass.
- **E-107 (bark cooldown):** FB-DLG-06's wall-clock cooldown is proxied
  in sim time at 2 ticks — the sim's reaction sweep throttles the BARK
  only (`bark_suppressed` event); the rule's effects land regardless.
  Variants draw from `stream(npc, "bark")` — seeded, replay-stable.
- **E-108 (quick-smoke statistics):** the CI smoke's bands and budget
  are statistical estimates of the 10k record's exact rules. Quick mode
  (n=400) widens win-rate bands by the 95% binomial CI half-width
  (±0.025) and judges budget per-run; the 10k record keeps exact bands
  and remains the committed calibration gate. (r30 fixed the budget
  half; r31 the bands — same defect class, the smoke was rejecting
  true-in-band ladders on noise.)

## Phase 11 rulings (r32, 2026-11-23)

- **E-109 (quickbar invoke parity):** a quickbar slot press emits the
  IDENTICAL intent a direct click emits — same kind, same actor, same
  ability/item key; only `source: "quickbar"` differs. "Immediate" is an
  input contract (the press commits at once), never a resolution path:
  nothing on the quickbar jumps the valve or resolves out-of-band.
- **E-110 (gear-grant slot lifecycle):** a gear-granted ability (D-75
  rev 2) in a quickbar slot clears when its grant vanishes
  (`sync_granted`); newly granted abilities are NEVER auto-placed — the
  player curates placement (drag-from-Abilities is the one path in).
- **E-111 (map datasource singularity):** the minimap and full map share
  ONE snapshot call — disagreement is structurally impossible. Fog is
  visited-only (rooms, never doors); hostile dots are the wholesale
  phase-3 perception snapshot and never persist across restore.
- **E-112 (narration silence is authored):** bookkeeping and visual-only
  events (tick_started, fades, letterbox, restore-path skips) carry
  EMPTY templates by design — intentional silence is a narrated decision,
  not a coverage gap. The ch9_narration_coverage lint accepts only
  explicit empty-string templates; a missing key fails.
- **E-113 (catalog derivation):** the event catalog is DERIVED from src/
  emit sites (events_emit/SimEvent.new scan), never hand-maintained —
  the catalog cannot drift from the emitters, and a new event without
  narration templates fails the lint the day it lands.
- **E-114 (1-7 unification):** keys 1–7 are one semantic — immediate-
  invoke quickbar slots (quickbar_1..7). The earlier action_1-3/item_4-7
  split was drift against D-68/FB-INP-06/07; both edge sets are closed
  and the legacy names no longer exist in the InputMap.
- **E-115 (GDScript portability notes, engine-level):** String(Variant)
  resolves no constructor for int payloads in 4.7 script mode — str() is
  the house conversion for event-payload formatting; typed Dictionary
  locals crash on null array reads — quickbar slots read untyped. Both
  found by the Phase 11 suite; both fixed at the module level.

## Phase 12 rulings (r33, 2026-11-23)

- **E-116 (float32/64 contact-timing domain):** Vector2 stores float32;
  literals are float64 — `contact_window.y <= 0.8` is FALSE at the
  boundary (0.8000000119 vs 0.8000000000). Contact-window and telegraph-
  span comparisons carry an EPSILON (0.0001) at the module level; tests
  compare per-element with is_equal_approx. A precision boundary must
  never decide gameplay timing. Same defect class as r31's binomial
  slack (E-108).
- **E-117 (the second-timing-source loophole, closed):** audio's
  impact_cue_for previously ACCEPTED a caller-supplied contact_window —
  exactly the second timing source Ch15 forbids. The new signature reads
  the bound registry only; an unbound service refuses (returns {}) rather
  than guessing. One registry, one window, no exceptions.
- **E-118 (earcone twins are catalog events):** an earcone's narration
  twin must be an event the narration consumer actually hears — a twin
  pointing at a non-catalog name (ui.focus, ui.settings) is a coverage
  lie. The ch15_earcone_twins lint resolves twins against the live
  catalog; an occasion without a truthful twin event does not ship (the
  profile-change earcone was cut for exactly this reason: the settings
  screen narrates its own changes per Ch10 §13, but no catalog event
  carries it, so the sound would have been the only signal).
- **E-119 (travel-to-mark is locomotion):** a choreography step with a
  mark walks the actor through the ONE locomotion system (no
  cutscene-local movement code); settle tolerance is a mark radius
  (0.5 m), and the settled position restores or ratifies per D-107 —
  unchanged rule, now with its concrete surface.
- **E-120 (hold-to-confirm skip is an input gate, not a skip path):**
  FB-CUT-04's 0.5 s hold gates the skip BUTTON; skip() itself stays the
  pure jump-to-end (D-106). A tap resumes watching; only a hold commits.
  COLD_OPEN never enters the path (D-108's non-skippable assert).
- **E-121 (TLK unresolved keys render themselves):** a missing key
  resolves LOUDLY — source-locale fallback warns, and a truly
  unresolved key returns the key string as the visible failure signal
  (never silently raw, never an empty string). The coverage gate makes
  this a build failure before it can ship.

## Phase 13 rulings (r34, 2026-11-23)

- **E-122 (PACK_TOO_OLD joins the enum):** D-114's sentence names two
  refusals — missing packs and older packs. MISSING_PACK was already in
  D-144's closed enum; PACK_TOO_OLD registers as its engine-side twin
  (the older-version half of the same rule). Refusals name the pack id
  and both versions; the missing-packs plan item (r30's list) is closed.
- **E-123 (inverted version comparison — found by the test that mattered):
  the first _version_older asked "is the save's pack older than
  installed?" which never refuses for saves made with NEWER packs (the
  only case that should). The MISSING_PACK test passed and masked it; the
  older-pack test caught it on first run. Fixed to compare installed <
  needed. Lesson re-learned: the passing test adjacent to a failing one
  is not evidence about the failing one.
- **E-124 (RENAMES is a static var, not a const):** the rename chain ships
  empty (no shipped rename has happened; the rule runs from the first
  shipped byte, D-134), but the mechanism must be exercisable — a const
  binding blocks the injection the id-stability test performs, and a
  chain that cannot be exercised is a chain that does not work. The
  source truth stays empty; tests inject + clear.
- **E-125 (the derived catalog needs the literal call form):** the
  event catalog derives from events_emit("name") / SimEvent.new("name")
  emit-sites in src/. A payload-dict emission through a Callable sink is
  invisible to the scanner — and an undeclared event is exactly what the
  catalog-diff exists to catch. credit_shown's canonical emission is
  bind_sim's events_emit call; the sink is the test surface, not the
  declaration.
- **E-126 (the rename fixture tests the mechanism, not a fabricated
  history):** an earlier draft of the registry carried a fictional
  rename (quest.spire_docks -> quest.docks_power) because "the fixture
  needs data". No such rename happened. The chain ships empty; the
  fixture injects a live-id-targeting rename and proves resolution.
  History is not content.
- **E-127 (enumeration from loaders, scrapers from the watch grammar):
  save-visible ids enumerate from the deck's AREAS, the .tres packs
  DataDB loads, and the journal_set/flag_set/set_choice keys in src/data
  — never a hand-list (a hand-list drifts; the loaders cannot). The
  quest/flag scraper parses the '"key": "value"' pair after each marker,
  not string slices (the slice grabbed the KEY; the value is the
  save-visible id).

## Phase 14 rulings (r35, 2026-11-23)

- **E-128 (a read without ticks measures nothing):** slice_room's
  duck_released leg read the Music bus's duck factor immediately after
  on_combat_ended() — but the FB-AUD-04 release ramp advances only on
  audio.tick(dt), which the harness never called. The leg had ALWAYS been
  false; slice_shots printed legs without asserting, so nothing caught it.
  The harness ticks the audio clock 3 s before the read. Corollary: a
  harness that prints is not a harness that asserts.
- **E-129 (packs ride inside payload — the corpus shape wins):** Phase 13
  wrote the pack stack at doc level; the spec's own golden example embeds
  it in payload, where the envelope's hash covers it. Writes embed
  (tamper-evident needs); reads accept payload-embedded as canonical with
  the doc-level r33/r34 shape as fallback — old saves load unchanged.
- **E-130 (skipping is how a missing pack slips through):** the corpus
  fixture's packs section is a DICT (fv1 shape); the Phase 13 check's
  `if not (entry is Dictionary): continue` silently skipped every entry,
  and the save loaded with zero refusals — exactly the failure mode the
  check exists to prevent. Now: dict and array shapes normalize at read;
  a malformed section or entry refuses CORRUPT. Regression-tested
  (test_malformed_packs_section_refuses_corrupt).
- **E-131 (the suite lane's verdict is the summary, not the exit code):
  GdUnitCmdTool's PROCESS exit is 101 even at 0 failures (Godot shutdown
  noise: leaked-RID warnings). The CI lane parses the suite's own Overall
  Summary line — green iff cases ran with zero errors/failures/flaky/
  skipped. The tool's verdict and the engine's shutdown are different
  facts.
- **E-132 (the corpus golden's refusal is the content-done measure):
  examples/save/first_planet_auto.json (fv1, packs pack.core 0.1.0 +
  pack.ch1_docks 0.1.0) migrates cleanly through the chain and then
  refuses MISSING_PACK naming pack.ch1_docks — the honest answer until
  the docks milestone ships. D-138's "content-done, not vibes" is
  literally a named pack id. The lane asserts the refusal (a clean load
  means the lane is stale and must be updated).
- **E-133 (the spec_check port is unification, not translation):** the
  corpus spec_check.py's three headline checks already exist as engine
  artifacts (catalog closure = the derived-catalog + narration lint sets;
  wireframe topology = ch3_tree_topology; citation closure =
  decisions_index.py). The port is tools/ci_gate.sh: one command, one
  report, fail-closed, with the corpus's own spec_check.py as an optional
  SPEC_ROOT lane (verified green). A check that exists but runs nowhere
  is not in CI.

## Phase 15 rulings (r36, 2026-11-24) — the r22 conformance pass I

- **E-134 (the phase-4 wiring gap — companion policies never ran):** the r3x
  code skipped EVERY party actor in `phase4_ai_step` (`a.is_party() and
  party.has(a.id)` with the full party list) while its comment claimed "the
  leader is player-directed" — so `CompanionBT.default_claim` only ever ran
  for enemies, companions were driven by the raw `_stance_autobasic`
  fallback, and the BT's stance legs were dead code in the wired game. The
  weak AC-2.7 band test (distance > 0) passed either way and hid it. The fix
  skips only the leader (D-57); the BT is the policy engine (D-147).
- **E-135 (the mook that attacked itself):** the policy legs' "the opponent
  the player is targeting" preference leaked to ENEMY callers — an enemy
  running the melee leg resolved the leader's current_target, which was the
  enemy itself, so every mook self-harmed each tick and the balance
  harness's win rates saturated to 1.000 across all cells. The player-target
  preference is a PARTY affordance; enemies threat-select. The harness
  caught what the unit tests didn't — bands are load-bearing.
- **E-136 (kill credit is the resolving action's actor):** F-32's rule lands
  engine-side — `_kill_credit_for(victim, attacker)`: the attacker, the
  damage-ledger winner as the environment fallback, SELF_KILL when nothing
  contributed. The queue path and the AoE path share it; on-kill grant
  riders key on the same killer.
- **E-137 (the queue is sheet state — four fields the fork corpus
  caught):** the fork test diverged one event downstream of an out-of-combat
  save. Four pieces of state did not round-trip: the player's QUEUE (an
  AC-1.13-requeued slot survived VICTORY in the trunk; the combat section —
  the only place queues serialized — is written mid-fight only, so an
  out-of-combat fork restored an empty queue), `current_target`,
  `initiative`, and mid-combat `telegraphs` + the `_grant_fired` rate-limit
  ledger (dump_combat hard-coded `telegraphs: []` and never carried the
  grant keys). The queue is the player's authored will (D-59) — it belongs
  on the SHEET (Ch13's sources-vs-derived split), with the combat section
  still overriding mid-fight; current_target and initiative ride the sheet
  for the same reason.
- **E-138 (an out-of-combat restore still arbitrates):** the trunk keeps its
  post-exit `_order` (never cleared on combat end); a fork restored without
  a combat section had NO order, so arbitration iterated nothing and never
  popped the restored queue. Restore now always rebuilds the order from
  live actors. A save that restores "nothing" must still behave like the
  trunk's "fight already over" — absence of a section is not absence of
  behavior.
- **E-139 (the disengage never ends combat — D-149 engine-side):** the
  `untarget` intent clears `current_target` and emits `untargeted{actor}`;
  nothing else changes — the exits are VICTORY / WIPE / AREA_TRANSITION.
  The world service's transition gained the party-gathered gate (every
  LIVING party member within the activation radius; a straggler refuses
  `PARTY_NOT_GATHERED` — a new D-144 code, declared in the r22 spec) and
  `end_combat_area_transition()`, which flips state and emits through
  `sim.events_emit` — out-of-tick appends must ride the log directly (a
  tick_events append would be eaten by the next tick's clear). Re-entry
  resets the living combatants via the existing diff-spawn path (kills and
  loots persist — O-10, confirmed by ruling).
- **E-140 (stealth lands — D-148 rev 2):** the mode rides the actor
  (`stealth_mode`, sheet-persisted); the toggle requires the belt generator
  (the real equipment service's belt slot — `item.stealth_field_generator`,
  dict content) and refuses IN_COMBAT / BAD_SLOT; entering auto-solo-flips
  the party meta. Detection: ONE roll per 6-tick window (FB-CLK-11) from the
  hider's `check:STEALTH` stream — `3d6 + (best of Interpersonal/Spatial −
  10)` — that single total compared against EACH observing hostile's
  lower-of (Spatial, Musical); `stealth_detected{hider, observer, margin}`
  + `stealth_broken{DETECTED}`. Perception filters HIDDEN party actors
  (hostiles never SEEN them; proximity never opens combat). Breaks:
  ACTION intents, COMBAT_ENTRY, DETECTED. RUNNING awaits the movement
  layer's walk/run mode field (recorded as open). Narration templates
  cover the four new events (E-118's discipline).
- **E-141 (the medpac heal now applies):** `resolve_medical(user, target,
  item, sim)` is the one implementation (the out-of-combat self-heal path
  and the SUPPORT policy's in-combat claims share it) — the old path
  emitted `item_used` with the roll and never touched VP. The gap only
  became visible when a policy started healing allies on purpose.
- **E-142 (grenades are finite):** a throw decrements the party stack when
  the inventory is wired (bare harness sims keep the pre-r22 behavior —
  their golden hashes depend on it). "Use grenades until empty" is real
  inventory state now.
- **E-143 (the reason enum syncs with r22):** ON_COOLDOWN removed (no
  cooldown system exists — F-28); PACK_TOO_OLD, CARRY_CAP, LICENSE_REQUIRED
  (E-122/E-104) and PARTY_NOT_GATHERED (D-149's gate) join the closed set.

## Phase 16 rulings (r37, 2026-11-24) — the r22 conformance pass II (D-150)

- **E-144 (the movement layer is analytic, not iterative):** D-150's per-
  physics-step motion (60 Hz, 180 steps per 3 s tick) resolves as BLOCKS
  split at input stamps: between two stamps, an actor's motion is linear
  (speed × elapsed toward the nav target), so the block displacement is the
  exact continuous motion — no 180-addition float loop, O(1) per actor per
  block. A naive per-step loop would both accumulate drift AND multiply the
  balance harness's cost 180×; the block form is the same semantics at the
  stand-in's price. The layer's ONLY time authority is the step counter —
  it holds no frame state, which is the whole content of AC-1.15's proof.
- **E-145 (the millimeter quantum is the safety net):** "the sim owns
  quantized per-tick positions" lands as a 0.001 snap at every tick
  boundary. The analytic displacement (2/3 m/s × 3 s = 1.9999999999999998)
  snaps to exactly 2.0 — E-106's stand-in choreography preserved bit-for-
  bit in effect, the balance bands unmoved, and the JSON round-trip
  byte-stable. The record's from/to carry the snapped boundaries.
- **E-146 (movement input never rides the intent bus):** D-150's input
  regime is a separate port — `sim.move_input(actor, target, mode, step)`:
  step-stamped, applied at its physics step ("movement starts immediately
  at the movement edge, never at the next tick"). Action intents stay
  tick-aligned at phase 2. Two input regimes by design; conflating them is
  the spec violation the envelope exists to prevent.
- **E-147 (the movement clock is derived, the mode is sheet state):** the
  layer's step_index = tick_index × 180, resynchronized on restore — no
  independent clock to serialize. The one new save field is the actor's
  `move_mode` on the sheet (a fork must keep running, not reset to walk);
  the zero-action fork test (AC-1.15's second clause) passes on the
  existing position/nav round-trip plus it.
- **E-148 (the walk default preserves the stand-in; M-01 swaps two
  constants):** FB-MOV-01/02 remain [M] pending M-01's reference
  measurement — the engine defaults (walk 2/3 m/s, run 4/3 m/s = 2×)
  preserve E-106's documented 2.0 m/tick exactly, so no band, ratchet, or
  golden moved when the authority changed. When M-01 lands, two constants
  change and the harness re-baselines; nothing else.
- **E-149 (the last open D-148 piece closes):** the stealth-walk cap
  (HIDDEN actors move at walk speed — an ONGOING run is capped, not
  broken: "a hider moves at walk speed only"), the RUN-INPUT break
  (stealth_broken{RUNNING} — the intent is accepted, the mode breaks
  first, then the actor runs), and the record's mode "stealth" for HIDDEN
  movers. The spec's break list is now fully engine-side.

## Phase 17 rulings (r38, 2026-11-24) — the r22 conformance pass III (D-151 + AC-1.16)

- **E-150 (the world nav host — one rule, every consumer):** each area
  builds a `WorldNav` host lazily on first use: a dedicated
  PhysicsServer3D space with the authored full-height wall bodies on a
  walls-only mask (layer 4, never general collision), a NavigationServer3D
  map with the authored walkable polygons (use_async_iterations off,
  up=UP), and the room graph (rooms-as-boxes + door adjacency — the
  perception pre-filter). ONE `los_clear` serves perception, AoE
  expansion, and the stealth detection gate, exactly as Ch8 §3 rules.
  The authored blocker segments (E-105's data) lift mechanically into
  rotated full-height boxes — local X on the segment, the thin cross
  completing the basis (the first cut used Basis.looking_at, which puts
  local -Z on the segment — a perpendicular slab; the phase 17 suite
  caught it on its first ray). RVO is never enabled anywhere (D-150's
  declared deviation; there is no agent/obstacle setup at all).
- **E-151 (the sweep is analytic; the LOS cadence is per segment):** the
  per-step perception sweep (AC-1.16) runs inside the movement layer's
  blocks: every actor's motion is piecewise linear (waypoint arrivals are
  the breakpoints), so the pair distance predicate |pa(s)−pb(s)| ≤ R is a
  quadratic per merged segment — the EXACT closed form of the per-step
  check, O(pairs) per block, no 180-iteration loops. The discovery fires
  at the first radius-qualified step, gated by the room pre-filter +
  `perception_los`, stamped with the GLOBAL physics step. LOS re-checks
  for in-radius-but-blocked pairs ride segment boundaries — never
  per-step raycasts (cost, and nothing mid-segment is frame-order-safe
  to observe); the discovery event `perceived{observer, discovered,
  step}` rides the tick's flush, and the fold stays phase 3's refresh.
- **E-152 (the commit cadence and E-105's bridge):** the servers register
  authored data across their sync cycles — a headless host is not
  queryable the instant it is built. Until the canary (a vertical probe
  ray through the first wall body) answers, `los_clear` runs E-105's
  authored segment math on the SAME data — identical answers on the XZ
  plane, so the swap is unobservable in any stream and bare sims (no
  world, no nav graph) never build a host at all. Once live, the
  raycast is authoritative and `map_get_iteration_id` is asserted stable
  per query (the server's own drift detector; a mutation fails the
  assert, never a replay). Nav routes are DERIVED state: `path_get` at
  nav-target commit (plus a lazy rebuild at window start for BT-set
  targets), restore rebuilds from the restored position — the static map
  routes identically, and the nav fork test holds the suffix
  byte-identical. Areas without authored polys walk straight lines,
  byte-identical to the pre-D-151 behavior.
- **E-153 (the combat entry reads the maps):** `any_combat_pair` — the
  perception-based combat entry — had a raw 12/6 m radius predicate that
  bypassed the phase-3 maps entirely: a walled pair started fights on
  geometry alone. It now reads the maps (radius AND the LOS gate,
  rebuilt every phase 3): mutual perception of any tier opens combat —
  a HEARD pair in the open behaves exactly as before; a pair behind the
  crate wall (the spire armory) does not fight through it. This was the
  last pre-D-151 perception path in the engine.
- **E-154 (perceived joins the sheet):** the sweep's skip reads the
  observer's (party-side) perception map as the already-known state —
  which made that map cross-tick state the moment the sweep existed, so
  it round-trips on the party sheet (a fork must not re-discover what
  the trunk already SEENs — the phase 13/6 fork tests flushed this out
  as one extra `perceived` event). The skip reads the party side ONLY:
  world actors' maps stay pure phase-3 output, rebuilt every tick,
  never serialized. The SEEN-only skip (HEARD pairs still earn their
  sight event) is the AC-1.16 case: hearing then seeing is a discovery.
- **E-155 (the nav walk is a polyline, and arrival terminates):** the
  movement layer walks the waypoint polyline with the travel budget
  (epsilon arrivals free — E-106's shape preserved), popping waypoints
  mid-block; a spent route IS arrival (the last waypoint is the
  destination — path_get keeps it), and a consumed straight-line target
  is arrival too. The first cut re-targeted the consumed target
  forever — the in-combat approach loop hung the suite; the phase 17
  movement test and the full-suite timeout caught it. The trace/apply
  split (one motion truth, the sweep and the walk both read it) is what
  keeps the moved records, the discovery steps, and the positions
  consistent.

## Phase 18 rulings (r39, 2026-11-24) — the r22 conformance pass IV (F-19, the narration queue policy)

- **E-156 (the classes live on the templates; the consumer is a pure
  state machine):** every TEMPLATES entry declares `"class": 1|2|3` (1
  combat outcomes — damage, downed, kills, refusals, the fight's frame,
  reinforcements; 2 state changes — stealth/arming/battery/stance/target/
  discovery, progression, loot, world state; 3 telemetry — queue
  mutations, movement records, bookkeeping, transitions, cutscene
  machinery). The lint's ch9_narration_coverage set now FAILS any
  template without a class in range — coverage without law was the r20
  gap, closed. The consumer (`presentation/audio/narration_consumer.gd`)
  is presentation-local (INV-01): it hears the tick's flush batch, reads
  the profile per batch, and returns the utterance plan — the
  zero-sim-writes proof runs a real fight twice (attached vs detached)
  and compares the event-log hashes. Subject grouping is a consumer-side
  const table (event → the payload param the line is ABOUT); unlisted
  events join the world group.
- **E-157 (the boundary pacing model + the coalescing reading):** one
  utterance STARTS per tick boundary — whatever was speaking finished
  within the tick budget (or was cut), the queue head pops, every
  boundary. The runtime's duration-based pacing (Ch12: "pacing binds to
  audio length") refines this when audio exists; the headless policy
  proof needs only the deterministic model. The coalescing reading: the
  player's own action lines (the actor param == the controlled actor)
  enqueue directly and are never rolled into a summary (the exemption);
  the REMAINING events group by subject — per subject the highest class
  wins, and several class-1 damage-family lines on one subject coalesce
  into `hits_taken` ("{count} hits, {total}." — the law's "Two hits,
  nine total", a class-1 template). Two same-class hits from companions
  coalesce; the player's hit plus a companion's hit speaks BOTH (the
  exemption's cost — the player always hears their own result).
- **E-158 (the suppression set):** `intent_rejected` repeats collapse by
  reason code within one tick (the dedup happens before the class gate —
  a refusal burst is one line); the terse register drops class-3
  entirely (the accessibility default is signal-rich, not chatty — the
  verbose register keeps everything); dialogue-flow events
  (line_shown/choice_made) BYPASS the queue and own the voice while
  Dialog runs — the queue holds (nothing starts) until the dialog ends.
  Pre-emption is class-1-only against a speaking class-2/3 line
  (mid-utterance cut, the interruption IS the priority signal);
  class-1 never cuts class-1 (the boundary model: the prior line
  finished within its tick, the new one speaks next boundary).

## Phase 19 rulings (r40, 2026-11-24) — vendors, placeholder content, support batteries

- **E-159 (the vendoring is real; the ports are not):** the three pinned
  addons fetched from their GitHub releases into `game/addons/` — Dialogue
  Manager v4.2.0 (source archive; MIT, Nathan Hoad), LimboAI v1.8.1 (the
  gdextension-4.6 release asset; MIT, Serhii Snitsaruk), Phantom Camera
  v0.12 (source archive; MIT, Marcus Skov). `VENDORED.md` records pins,
  licenses, and the zips' sha256. **Binaries slimmed:** LimboAI's zip
  carries every platform (88 MB extracted); the repo keeps the addon tree
  + the linux x86_64 editor/template pair — the CI platform — and the
  manifest records the exact asset for re-fetch at port/export time.
  Boot-verified on 4.7.2 headless: after `--import` the GDExtension loads
  live (BTPlayer/LimboHSM/Blackboard/BehaviorTree in ClassDB); the full
  suite + gate run green with all three trees present. **Vendored ≠
  enabled:** the addons sit inert (nothing enabled in project.godot);
  the PORTS (dialogue runtime→DM, companion BTs→LimboAI, camera
  rig→Phantom Camera) are separate engine passes — the fetch answered
  the network question (github.com reachable; api.github.com
  rate-limited to zero, so asset discovery rode the release HTML pages).
- **E-160 (the 60 tree abilities + the support battery pipeline):** the
  wireframe stubs (all type-0 melee) are authored content now — 28
  weaponskills (arming triggers per D-25's vocabulary, grant-on-kill
  effects, tag-driven pairs) + 32 batteries, names in both TLK locales
  and the loc CSV (key parity), `[P]` placeholder-marked (names + tuning
  are working values; ids pinned — trees/saves/tests never move). The
  Scientist tree carries the support battery kit (heal tiers 6→14,
  revive 6→12, the crossover hybrids). The engine piece the kit exposed:
  HEAL/REVIVE effects had NO resolution path — `_resolve` now routes
  pure support utilities (battery + HEAL/REVIVE + no damage) outside
  the attack pipeline: target validation BEFORE the binary spend (an
  invalid target never burns the battery), D-14 spend, heal mirrors
  `resolve_medical` (VP clamp + D-42 threat-on-heal) and emits
  `heal_applied{actor, ability, target, amount}` (the derived catalog
  picked it up; the narration template is class 2); revive stands the
  ally up and reuses `revived`'s shape. The BT's support leg order:
  REVIVE battery first (a downed ally is the deepest need — medpacs
  cannot), then medpacs (consumables before tempo), then the heal
  battery; `default_claim` threads the db (optional param — old callers
  unchanged). Hybrids (damage + heal) are NOT support utilities — they
  ride the attack pipeline (their heal effects wait for the combat
  effect pipeline; documented, not silently dropped).
- **E-161 (RefCounted hosts are never .free()'d):** the spire nav
  authoring flushed out a real bug — the world service's area-switch
  teardown called `host.free()` on the RefCounted WorldNav (error, and
  the server RIDs leaked). Teardown is now `WorldNav.teardown()`: the
  wall bodies, region, map, and physics space are freed server-side,
  the host itself dies with its last reference. Caught by the phase-15
  transition test the moment a spire area actually carried nav data.
- **The spire nav authoring:** all three areas carry polys + rooms now
  (bunk: one sheet; corridor: the strip; armory: near/far sheets
  bridged around the crate wall — the wall's z-band left unwalkable,
  full-edge adjacency throughout, paths route around never through).
  FB-MOV-01/02 filled as [P] placeholders (the engine's E-106 stand-ins:
  0.67/1.33 m/s) with M-01's measurement explicitly still pending.

## Phase 20 rulings (r41, 2026-11-24) — the addon ports

- **E-162 (the LimboAI port — the tree is the driver, the legs are the
  law):** `default_claim` now drives a REAL LimboAI tree
  (`content/core/ai/companion_policy.tres`): one persistent `BTPlayer`
  per companion (update_mode = **MANUAL** — F-23; the phase-4 driver
  fires exactly one `update(delta)` per tick), custom `BTAction`/
  `BTCondition` tasks delegating to the SAME leg functions — the claim
  stream is byte-identical by construction (the golden replay, fork
  corpus, and all 14 policy expectations pass unmodified). The
  hand-rolled control flow became the tree's shape: guards (queue-owned,
  in-combat) → enemy branch → the stance switch (SUPPORT's
  support-then-ranged selector, GRENADIER as ONE leg so the
  hold-with-no-safe-cluster rule never falls through to ranged, RANGED,
  MELEE/default). `dispose()` frees the players. Headless BTPlayer
  recipe (probed): `agent_node = ^"."` + `set_scene_root_hint(self)` +
  `_initialize_bt()`, vars on the INSTANCE's blackboard (scope note:
  `get_var`/`set_var` — Godot's generic Object.get on a Blackboard
  silently returns null; the wrong-API trap).
- **E-163 (the Dialogue Manager port — the compiler and walker are DM's,
  the valve stays the bridge's):** conversations author in **DM syntax**
  now (the cold open re-authored; `{id, source}` — the hand-rolled node
  dict is gone). The runtime compiles via `create_resource_from_text`
  (headless, no autoload — direct instantiation), walks via
  `get_next_dialogue_line`, and maps DM lines onto the bridge's node
  shape (speaker/text_key/options-with-tags). The `do set_choice(...)`
  mutations execute through a **state adapter** (the DM expression
  surface routed to the bridge's `_apply_mutation` — the same writes,
  the same events, DM never touches the sim). Tags: DM's `[#...]` form
  carries the Ch5 vocabulary (`[#if-present: x]`, `[#gate: STAT MIN]` —
  the string folds to the bridge's gate dict); line text = TLK keys
  (D-63 unchanged); the line cache guarantees a node's mutations can
  never re-run on re-reads. The id registry scans the DM-form choice
  keys (`flag.mutiny.stance` still enumerated); the two old-format test
  fixtures re-authored in DM syntax.
- **E-164 (the Phantom Camera port — the rendered side finally exists):**
  `camera_host.gd` — the service's doc always promised "the rendered
  camera_host applies the transform to the real Camera3D"; now it does,
  on PC: a `PhantomCameraHost` (PC's contract: the host's PARENT is the
  Camera3D) + one `PhantomCamera3D` per D-98 layer. **PC's priority IS
  the D-98 stack:** the owner takes its layer value (1–6, always
  positive), the inactive rest at 0 — PC forbids negatives
  (`maxi(0, value)`), and the highest active priority owns the camera,
  exactly one owner per frame. The FOLLOW PCam runs **FRAMED** follow
  (the dead-zone framing); layer transitions tween through PC's native
  blends. The manager singleton registers in `_ensure_manager` when the
  plugin autoload hasn't (idempotent — headless and ship both work).
  INV-01 proven: the same fight with the host attached and driven vs
  detached — the event-log hashes are byte-identical.

## Phase 21 rulings (r42, 2026-11-24) — the choice-list balloon

- **E-165 (the balloon is OURS, and it is real):**
  `src/presentation/dialogue/dialogue_balloon.gd` — D-62's ruling
  rendered: numbered full-sentence options (FB-DLG-03, TLK-resolved —
  D-63), gated options locked + dimmed with the requirement visible
  ("INTERPERSONAL 16" — D-65 rev 2), presence-hidden options absent
  (Ch5 §9), D-pad/click navigation with wrap, number keys 1-9,
  FB-DLG-02 pacing presentation-side (duration rides the line_shown
  payload, `# wait` holds, press-to_continue flips auto-advance — D-21,
  the expired hook fires the ROOM never the sim), and a reading-first
  linger (the terminal line plays, THEN the conversation completes —
  the completion never erases a line mid-read). Valve discipline: the
  balloon routes `dialog_advance` INTENTS through the world services
  and reads the bridge's public surface — INV-01 hash-proven (the
  balloon-driven conversation is byte-identical to direct routing).
  `refresh(evs)` is the mid-conversation re-pull for step-driven rooms.
  The balloon exposed the first REAL TLK consumer and with it the
  cold open's missing keys (stand_down + the three closers — never in
  the CSV because no renderer resolved them until now); both locales
  + the CSV carry the canonical strings.
- **E-166 (the canonical scenes render the real stack):**
  `slice_room.gd` — the conversation leg runs the real balloon and the
  Phantom Camera rig (DIALOG's PCam owns at layer 4, the BOTH two-shot
  through `dialog_shot`, the choice routes through the balloon's
  intent path); the hand-rolled conversation panel is deleted.
  `spire_interact_room.gd` — its mock Balloon class (the same contract
  stubbed) is deleted; the session opens/refreshes the real balloon
  with the canonical TLK strings (the smoke placeholders are gone).
  The rooms' own ratchet asserts (options count, completion, the
  camera layer) now prove the wiring.

## Phase 22 rulings (r43, 2026-11-24) — the hybrid heal-on-attack

- **E-167 (the combat effect pipeline fires the hybrid heal):**
  `_apply_hit_heal_effects` in the director's `_resolve` — a
  damage+HEAL crossover (Borrowed Vigor, scientist_t3_x_soldier)
  riding the attack pipeline now heals its CASTER on a damaging hit:
  KotOR's Drain Life discipline (strike the enemy, the caster heals;
  the spec was silent on hybrid semantics — Drain Life is the closest
  KOTOR-sourced reference, **flagged as an agent decision awaiting
  the user**; flat effect amount, not damage-proportional — the
  content carries an explicit amount). The discipline mirrors
  `_resolve_support_utility`'s HEAL leg line for line: VP rises only
  below max (clamped) but the D-42 threat entry (0.5/pt on the foe's
  table, the healed is the caster) and the `heal_applied{actor,
  ability, target, amount}` event fire regardless — one heal
  semantics everywhere. The rider fires on the killing blow too (the
  hit dealt damage; the death cascade runs after). Early-return gates
  (BATTERY_NOT_READY, TARGET_INVALID, OUT_OF_RANGE) skip the whole
  path — a flat battery rejects before the attack, no heal. REVIVE on
  a hybrid is authored nonsense (self-revive mid-fight) and ignored
  by design; pure support utilities never reach the path
  (`_is_support_utility` routes them). The FAIL tier deals ladder
  base damage (Ch2 §4.5's ×1 FAIL row — this system has no zero-
  damage miss), so the `damage > 0` gate is a safety bound, not a
  reachable miss case with real content.

## Phase 23 rulings (r44, 2026-11-25) — the human-playable playground

The playground (`game/demo/`, the new main scene) wired a human to the
engine for the first time; every gap it exposed is an engine fix with a
test (tests/test_ac_phase23.gd; suite 319/319).

- **E-168** The rendered spine obeys the pause tree: `world_scene._process`
  eats the frame while the sim is frozen/DIALOG/CUTSCENE/MENU/TACTICAL
  (advance()'s law, applied where the real frames are). The TACTICAL branch
  runs the release tick the moment an intent waits (D-23's
  release-by-input — tick() owns that edge).
- **E-169** THE INTENT-QUEUE FIX (Phase 2 latent): the spine drained
  IntentBus every frame and DROPPED the batch when no tick boundary crossed
  that frame — a V/G/quickbar press between ticks evaporated. The batch now
  queues (`_pending_intents`) and rides the next boundary; phase 2's
  "ingest once per tick" is unchanged. Regression: the selftest's V/G steps.
- **E-170** world_nav's D-151 stability assert is PER QUERY (before/after
  `map_get_path`); the pump re-baselines a late FIRST bake (bounded grace
  16 — a map that keeps moving still trips it). The old cross-tick assert
  aborted `path_get` mid-tick in real-time play, silently eating the tick's
  intents (the same symptom class as E-169).
- **E-171** The ROUND_START arming trigger called the combat-local boundary
  helper on the SIM (nonexistent — a latent crash per boundary in live
  combat); it calls the director's own now.
- **E-172** The Ch10 discovery sweep has a LIVE caller: it rides
  `world_services.tick_world` (the leader's position + sheet). It had NONE
  — doors and stations were never discovered in play, so nearest_prompt
  could not prompt them. `discovered{object, kind}` still exactly once per
  object.
- **E-173** `camera_host.setup` defers when the root is mid-setup: the
  PhantomCameraManager must land as a root child before the host binds; the
  old inline add during a scene's own _ready failed (the Nil spam in the
  slice logs' tails).
- **E-174** The router carries the r22 keys (G stealth, F disengage, X
  flourish, T tooltips, F4/F5 quick save/load — FB-INP-10/15/16/17/18,
  F-36) and V emits `solo_requested`. Solo reaches the sim as the
  **toggle_solo intent** (party state mutations are intents); the director
  flips via `sim.set_solo_mode` (the one writer) and emits
  `solo_mode_changed` (narrated, both registers).
- **FLAGGED, NOT FIXED (O-3)** Quickbar ITEM slots have no working
  consumer: `quickbar_service.invoke()` emits `{kind: "action", item}` and
  the director's generic ingest reads `intent["ability"]` — the shape has
  no translator. The playground routes item presses itself (use_item out of
  combat, the throw intent for grenades in combat). Proposed: the HUD
  translates item slots to the use-item families at invoke time.
- **O-1 CLOSED** (see the Phase 20 rulings — D-03 rev 2 executed).

## Phase 24 rulings (r45, 2026-11-25) — the orbit camera, the safe start, click-to-interact

- **E-175 THE CAMERA SEAT** (the floor camera's root cause): PC's FRAMED
  follow rides the relative offset the PCam held on its FIRST tick — every
  later external write to its transform is discarded by its own
  `process_logic`. The playground rig booted at the origin, so the camera
  rode a foot-level offset forever. Fix (camera_host.gd):
  `apply_follow` now SEATS the FOLLOW PCam from the service's frame
  (position + orientation, the depth band centred on the service's
  distance, `_is_previous_tick_valid = false` so the next FRAMED tick
  adopts it) and setup sets `_center_on_active = false` on the FOLLOW PCam
  (PC's snap-behind-on-activation plants the camera at the target's
  height). The playground drives orbit/zoom through the service's MANUAL
  layer (`manual_orbit`, `manual_zoom_step` — FB-CAM-11/12 live again) and
  the combat widen rides `on_combat_started/ended`. The manager itself is
  now an AUTOLOAD (`PhantomCameraManager` in project.godot — PC's own ship
  mode): a manager created during a scene's _ready landed too late for the
  PCams' `node_added` registration, and the host never assigned an active
  PCam (the camera stayed at the origin).
- **E-176 DEMO AREA VARIANTS:** the playground registers duplicated area
  dicts (the engine's `spire_deck.gd` is untouched — tests and the ratchet
  read it as authored): the bunk room spawns NO creatures (the safe start)
  and the corridor gains `raider_corridor` (a real CREATURE instance, so
  kills persist through the world diff per O-10). Enemies are area-local
  and perception is LOS-gated (D-151), so nothing aggroes through a door.
- **E-177 CLICK-TO-INTERACT / CLICK-TO-WALK:** the demo picks by screen
  projection (interactables + hostile capsules; no physics bodies on grey
  boxes), routes clicks through the SAME `interact` intent path as R, walks
  out-of-reach targets first (arrival fires the interact), and walks floor
  clicks via the same move port. All demo overlay widgets set
  `MOUSE_FILTER_IGNORE` (full-screen draw Controls were eating every mouse
  event before `_unhandled_input`).
- **O-4 OPEN — the D-99 dead-zone hold** is inert in the playground (the
  service re-seats the FOLLOW rig every frame — glued follow, the deck
  room's proven behavior). Refining to a true hold-while-framed pass is a
  polish item.

## Phase 24 addendum (r46, 2026-11-25) — THE LIVE MOVEMENT MODE (E-178)

The playground's real-time play surfaced the movement feel's root cause:
the engine resolved the whole 180-step window in ONE analytic batch at tick
time (a headless-efficiency choice), so the authoritative position FROZE
between ticks. The spec (Ch1 §6.1) already said otherwise: the live
position advances every physics step, the tick takes a snapshot, and the
presentation interpolates. The playground had papered over the freeze with
dead-reckoning (a band-aid that snapped and drifted).

- **E-178 THE LIVE MOVEMENT MODE:** `movement_layer.advance_steps(sim, n)`
  advances n steps NOW; `settle(sim)` quantizes + emits the per-tick
  `moved` records and folds buffered sweep discoveries. `sim.tick` calls
  `tick_advance`: batch (headless) resolves the whole window then settles
  (byte-identical to the old path — the suite, the balance harness and the
  golden ratchet are untouched); LIVE (the playground's input host) calls
  `advance_steps(sim, 1)` per physics frame from the input host — the
  position is continuous at 60 Hz, exactly what the player sees; ranges,
  prompts and perception read the same numbers the player sees (the two
  truths became one). The dead-reckon offset and the far-target 100 m
  lookahead are GONE (the input stamps a 0.5 m horizon; release stamps a
  hold — the actor stops within a step). Per AC-1.15: 180 per-frame steps
  produce byte-identical positions and `moved`/`perceived` events to the
  batch (tests/test_ac_phase23.gd proves it).
- **The playground honors the FB-CLK-09 profile across loads** (the
  tactical auto-pause flag rides a composition member; a fresh sim after
  F5 keeps the choice).

## Phase 25 — r47 (2026-11-25): the movement ruling, camera authority, facing

- **E-179 THE ORBIT PERSISTS:** the camera service gains
  `orbit_ease_back` (default `true` = FB-CAM-11's spec behavior); the
  playground sets `false` — the user ruled the FOLLOW camera moves WITH
  the player (strafing keeps the relative orientation; it never plants
  and it never eases back). Only A/D (and the wheel) rotate it. The
  world scene's per-capsule lerp (a 3-snapshot-era smoothing) is deleted —
  capsules read the live sim position directly; the lerp was a ~1 m lag
  that drifted the camera after every stop.
- **E-180 THE TESTABLE FACING:** every capsule_actor yaws toward its own
  frame-to-frame displacement at 12 rad/s (FB-MOV-08's demo value, [M]
  pending) and carries a programmatic FRONT/RIGHT/BACK/LEFT TextMesh word
  ring (FRONT on local +Z, the wedge's side) so the model facing is
  readable from any angle. Movement forward is the camera's real basis
  (`-basis.z` flattened) — W is exactly the way the camera faces.
- **E-181 THE GREY-BOX FLOURISH:** X drives the `flourish` visual state —
  the wedge (the weapon proxy) spins one full revolution over 0.5 s and
  settles to idle. The strike tint it briefly borrowed in r45 was
  misleading; the real flourish is a Ch14 animation asset.
- **E-182 THE APPROACH RING:** at the ruled run speed, the auto-basic
  APPROACH nav target = the enemy's CENTER meant two mutual approaches
  covered the whole gap in one tick, SWAPPED positions every tick and
  never engaged (the AC-1.9 probe: an infinite chase, dist pinned at
  3.0 m). The approach now walks to a point on the engage ring
  (0.8 × FB-CBT-12's 2.0 m standoff) — AC-1.9 converges and resolves
  again. The old 0.67 m/s placeholder had masked the bug.
- **The movement ruling (spec side):** bible rev 16 — FB-MOV-01 walk
  1.0 m/s, FB-MOV-02 run 6.0 m/s (`locked`, provenance U); run is the
  player's default, walk is cutscene/travel-to-mark. M-01 CLOSED. The
  stealth-walk cap, the RUNNING break, the mm-grid snapping and the
  mid-window edge semantics are unchanged (their phase-16 tests updated
  to the new displacements). Balance quick: GREEN, all cells in band
  (max Δ 0.012; TTK identical) — no recalibration owed.

## Phase 26 — r48 (2026-11-25): smooth motion, the dialog camera, the HUD stretch

- **E-183 THE CONVERSATION-RETURN CAMERA:** two stacked PC defects. (1)
  PC's `set_is_active()` re-seeds its PRIVATE `center_on_active` flag from
  the exported property on EVERY activation — the r44 private write was
  clobbered on the conversation-return re-activation and FRAMED's seat
  fell back to PC's snap-behind-at-target-height. The host now sets the
  PUBLIC `center_on_active = false`, which survives re-activation. (2)
  The playground's dialog-close hand-off asked the service's table for
  the owner; with the E-179 persistent orbit the table answered MANUAL —
  a layer the playground never seats (its PCam sits at the origin), so
  the camera teleported to the world origin after EVERY conversation.
  The playground owns FOLLOW explicitly, DIALOG while the balloon is up.
- **E-184 PHYSICS INTERPOLATION:** the sim steps at the fixed 60 Hz
  physics rate; render frames on a 120/144 Hz display saw the same
  position twice then a jump (the movement judder). `advance_steps`
  snapshots each actor's pre-step position into `render_prev` (a
  read-only mirror the sim never consumes); the world scene renders
  `prev.lerp(position, Engine.get_physics_interpolation_fraction())`
  with a >1 m snap guard for transitions/teleports.
- **E-185 THE HUD STRETCH AND THE CUTS:** the demo HUD was designed at
  1920×1080 PIXELS with no stretch mode — on any other window size the
  balloon's top-left landed mid-screen and the overlays overflowed.
  `window/stretch/mode = canvas_items`, `aspect = expand`; the balloon is
  anchored bottom-centre (the 1600×400 design box, 40 px off the bottom),
  the overlays are FULL_RECT. The screen-space pick converts the
  delivered canvas-space click through the viewport's final transform
  (`unproject_position` speaks window pixels). Layer switches CUT
  (`tween_duration = 0` on every PCam — KotOR cuts into and out of
  dialogue; FB-CAM-08's spirit; the service's style-parameter blends
  still blend).
- **Regression caught in the same pass:** the stretch initially broke
  every click (the canvas/window coordinate mismatch above) — the
  selftest's click checks hold it fixed.

## Phase 27 — r49 (2026-11-25): the feel pass — camera axes, two-step interact, follow, blocking

- **E-186 THE PAUSE AUTHORITY:** `sim.state` and the state machine's
  `state` were two variables — the FB-CLK-09 auto-pause wrote the sim's,
  Space resumed through the machine's (still COMBAT) and `frozen` stayed
  true forever. `sm.transition` now mirrors `sim.state`; the playground's
  resume releases both truths and converges the machine. The suite's
  phase-7 release path (the tick ingest) is untouched.
- **E-187 THE TWO-STEP INTERACT (user ruling):** clicking an interactable
  (object or character) SELECTS it at any distance — a world-space ring +
  the prompt; the INTERACT BUTTON walks then uses. Click-to-walk is
  REMOVED (an empty click clears the selections). Clicking a hostile
  still targets. `click_arrived` had NO caller — the walk-then-use could
  never complete; the input host polls it per physics frame now, and the
  approach stop tightened to 1.0 m (2.4 could land out of PROMPT_RANGE).
- **E-188 CREATURES BLOCK (user ruling, supersedes Ch4 §8's party
  pass-through):** every living, standing creature blocks — a step can't
  end inside another creature's 0.9 m no-go radius; blocked motion stops
  at contact for the rest of the block (no slide). The leader bumping a
  PARTY member escalates: ~0.3 s of bumping ORDERs the companion out of
  the way (the shortest lateral exit, run speed); still bumping after the
  dodge's grace → the leader PHASES through for 0.5 s. Any other blocked
  mover side-steps AROUND its blocker (the lateral offset rides the
  mover's existing nav target — a transient beside-point expired before
  the next tick's re-claim and milled forever). Overlapping spawns
  unstack freely (a move that increases separation is never blocked).
  Balance: the harness's single-file/stacked fixture jammed both sides —
  the fixture spreads spawns (Ch8's authored-encounter posture) and the
  L5/L10 mook VP recalibrated (86→120, 66→88 — both mid-band, 0.953 /
  0.963; tuning-log entries in the ladder comments).
- **E-189 PARTY FOLLOW (Ch4 §8, FB-MOV-05/09/10/11):** out of combat the
  two non-leaders trail the leader — the anchor is leader − forward × 5.0
  ± 1.2 m lateral, the nav target re-aims per step in live mode (per
  advance call in batch — the harness's analytic contract, documented),
  12 m rubber-band teleports with `follow_teleported`, suspended in
  combat and solo mode. The leader's forward comes from its last motion.
- **The camera axes (user ruling):** A/D were inverted — swapped; the
  wheel ZOOM is REMOVED (the capability, not just the binding); the demo
  camera styles sit lower (pitch 0.32 / height 1.0 — ~2.4 m up, ~4.3 m
  back; combat widen FB-CAM-13 stays).

## Phase 28 — r50 (2026-12-09): the game-control pass — pause, target, hub

**The user's reports, diagnosed and fixed (all five root causes verified by
probe runs, then locked by the selftest):**

- **E-191 THE PAUSED-ORDER PATH (user ruling: "pause, switch characters,
  queue actions, then unpause to watch"):** the D-23 "any intent releases the
  pause" edge is GONE — it burned the FIRST intent on the release itself, so
  a fight plan could never be issued while paused. New: `sim.ingest_paused()`
  runs ONLY the intent phases (queue/stance/leader-cycle validation, the
  same `_ingest_one` code path as a live tick — a divergence would make
  paused orders resolve differently, which the fork corpus would catch), no
  clock, no perception, no arbitration. SPACE (the presentation's
  `toggle_tactical_pause`) is the ONLY release. The world scene's frozen
  branch routes TACTICAL intents there; DIALOG/CUTSCENE/MENU stay deaf
  (D-67). The phase7 test's release assertion now asserts the HOLD.
- **E-192 THE TARGET RETICLE (user report: "e/q should cycle targets, but
  then I can't see the targeting reticle"):** two defects. (1) E/Q's
  `cycle_selection` updated the HUD frame but never drew the outline —
  only the CLICK path did; both now land in ONE `select_hostile` (frame +
  silhouette reticle + the leader's `current_target`, so quickbar intents
  aim at the cycle's target). (2) `_apply_selection_outlines` used
  `find_children` only — the demo's interactables ARE the mesh
  (room_builder tags the box itself), so the outline drew zero meshes;
  the node itself is now included. The seeded first-hostile selection is
  REMOVED (a reticle with nothing targeted draws nothing — the old seed
  was a false "enemy spotted" indicator).
- **E-193 THE QUICKBAR'S MISSING INTENT FIELDS:** `quickbar.invoke()` emitted
  `{kind, actor, ability}` — the director's ingest REQUIRES `ability_data`
  (resolved) + `target`, so every quickbar press rejected UNRESOLVED_ID
  silently (the "queue up actions" flow was dead). `press_quickbar` now
  attaches the target (E/Q selection → leader's current_target → nearest
  hostile) and `invoke()` takes an `extras` fill (AC-9.5's parity shape
  unchanged — still a plain action intent).
- **E-194 THE ESC HUB (user report: "I could not back out of it, despite the
  tooltip"):** ESC was handled TWICE per press — the InputRouter's poll
  opened the hub and `_unhandled_input` closed it in the same frame (open →
  instantly close; at other timings it re-opened). The router owns ESC
  exclusively now; `_unhandled_input` keeps only the arrows (tab
  convenience). `toggle_hub` composes with the tactical pause (Ch9 §2):
  closing mid-pause returns to TACTICAL, never to a running fight.
- **E-195 THE STUCK-DIALOG STATE (found by the selftest's fight section):**
  the dialogue bridge writes `sim.state` directly; the playground's state
  machine never saw the exit — `sm.state` stuck at DIALOG while the sim
  fought on, and Space's pause/resume then wrote frozen states through the
  stale machine (the "SPACE resumes (state=DIALOG frozen=true)" failures).
  The machine now converges on every balloon close and at every
  `toggle_tactical_pause` branch.
- **E-196 MOVEMENT FREEZES WITH THE PAUSE:** the input host kept stamping
  `move_input` while TACTICAL — the party glided while the world was
  "frozen" (the clock held, the legs didn't). `_physics_process` returns
  early on the whole pause tree; `_was_moving` resets so a held key
  doesn't ghost-step on resume.
- **E-197 THE PAUSE BANNER:** the entry pause announces itself — "ENEMY
  SPOTTED — PAUSED / SPACE resumes — Q/E target · Tab switch · 1-7 queue"
  (`PauseBanner`, top-centre under the target frame). A silent freeze
  reads as a hang.
- **E-198/E-201 THE LOOT PANEL (the phantom):** (1) the panel opened on ANY
  `object_opened` — the corridor bulkhead's DOOR open popped a phantom
  panel that blocked every later input; the whole fight section read as
  "broken" through it. The panel answers ONLY CONTAINER-kind opens now.
  (2) `open_container` seeded the PARTY holder directly — the panel's
  container column was forever empty (zero rows). The first open now
  SEEDS THE CONTAINER's own holder (fixed: exact list; table: the one
  draw), and the panel's take-one/take-all click moves party-ward through
  `transfer` intents (Ch7 §11's party↔container vocabulary). A container
  whose holder empties is marked looted in the world diff (`record_loot`
  had NO caller since Phase 10 — the no-respawn rule never persisted).
- **E-200 THE SELF-CONVERSATION (found by the probe):** the companions'
  chat interactables track their actors — the leader standing on a
  companion made R open a self-conversation (state DIALOG, world frozen)
  while the door transition fired anyway. Companion chat spots are
  `party_member`-marked and NEVER auto-prompt; the deliberate
  click-select still talks to them (the two-step interact).
- **D-153 (new, user ruling): "enemy spotted" pauses the game.** Combat
  entry via PERCEPTION engages TACTICAL once, immediately (the entry tick
  hands the player a frozen beat to target, switch and queue); FB-CLK-09's
  round pauses then repeat per boundary. PLAYER_ATTACK entries (the
  player strikes first) do NOT pause — the player is already acting.
  `sim.combat_entry_autopause` (default true) gates it; it rides the
  tactical_autopause setting (one user-facing switch).


## Phase 29 — r51 (2026-12-10): the game-feel pass — reticle, dialogue, collision, instant Tab, input map

**The user's six reports, each diagnosed and fixed:**

- **E-204 THE QUICKBAR'S SLOT INDEX (the deepest find):** the router's
  `quickbar_slot.emit(int(action.substr(-1)) - 1)` — Godot's
  `substr(-1)` strips the FIRST char ("uickbar_1"), `int()` -> 0, slot
  **-1**: every quickbar press since the D-68 unification read the null
  7th slot. This was the real "queue up actions" breakage (and why the
  r50 paused-quickbar check could never pass). The digit is now read as
  the trailing char; `press_quickbar` also guards i < 0.
- **E-205 THE RETICLE, re-verified by pixel scan:** the r50 outline fix
  already rendered (2276 mint pixels, tight 214x182 block at screen
  center, probe-verified) — the user's build predates r50. This pass
  adds the missing polish: hostile display names resolve through the
  TLK store (`cre.boarder_raider` -> "Boarder Raider" on the target
  frame, the quickbar notes, and the ticker); `spawn_hostile` now seeds
  `display` from the data's name_key.
- **E-206/D-154 THE WITCH SOFT-LOCK:** a no-option node can never be
  advanced — the balloon shows nothing to confirm and the world hangs
  frozen. Every node now appends the generic KotOR exit ("I'll be going
  now." / dlg.generic_exit) when it authors no options; choosing it ends
  the conversation (ESCAPED). Authored options are never replaced.
- **E-207/D-155 COLLISION IS HARD:** the phase-through window is deleted
  (see DECISIONS D-155). The selftest's congestion wording updated.
- **E-202 INSTANT TAB (and every party-state intent):** Tab/stance/solo/
  stealth/untarget rode the bus to the next tick boundary (up to 3 s) —
  the switch felt dead. IntentBus now carries an immediate sink: party-
  state kinds resolve the MOMENT they're emitted (the same out-of-tick
  ingest path as a paused order), and are consumed so the next tick
  never re-ingests them (no double cycle per press).
- **E-203 THE INPUT MAP:** the project had NO [input] section — the
  router hand-registered everything at runtime and the arrows worked
  only where raw-key handlers happened to catch them. project.godot now
  authors the six movement/camera actions with BOTH spellings (WASD +
  arrows; Z/C strafe, A/D orbit — the r48 ruling), the router's _map_key
  AUGMENTS existing actions instead of overwriting (a blind map would
  have stripped the arrow events), and the demo's command-focus toggle
  moved C -> K (C is strafe; the old binding fired focus on every
  strafe tick). RUNNING.md and the in-game legend updated.

**Selftest:** 64/64 (the paused-quickbar check now asserts
queue-OR-honest-refusal — the gates ruling a press out is correct
behavior, the ticket being the answer per RUNNING.md; the run-cap check
reads the whole-window average — per-window maxima catch llvmpipe's
physics catch-up bursts, which are not FB-MOV-02 violations).


## Phase 30 — r52 (2026-12-10): the boot pass — errors, errors, errors

**The user's three reports, each root-caused:**

- **E-210 PLAY.SH "DIDN'T LOAD AS EXPECTED":** a fresh checkout has no
  .godot cache — running the game directly makes the FIRST invocation do
  a cold import inline (class_name resolution order spools dozens of
  parse errors and the main scene can fail to load on that same run).
  play.sh now detects the missing cache, imports headlessly, then
  launches. (The r51 zip deleted .godot, forcing every user down this
  path — the cache is now shipped in the zip.)
- **E-209 CAPSULE_SETUP_ORPHAN:** crew.setup() is called BEFORE
  add_child() — global_position is empty outside the tree (the editor's
  capsule_actor.gd:72 error). setup() seeds the local transform and
  never reads a global.
- **E-208 BTPLAYER_ORPHAN_INIT:** LimboAI's _initialize_bt() resolves
  agent paths via get_path() — on a node outside the tree that is the
  companion_bt.gd:73 error the editor printed on every tick. The policy
  now owns an off-stage host node under the scene root; each player
  enters it for init, then leaves (headless driver, never rendered).
  dispose() frees the host.
- **E-211 THE VERIFICATION GAP (the process bug beneath all of it):**
  the CI lanes and the selftest wrapper judged by EXIT CODE and the
  suite's own summary — Godot's runtime E-lines (and SCRIPT ERRORs in
  lane logs) never failed anything. The r51 "green" shipped two runtime
  errors and a broken first-run. The lanes and the suite verdict now
  fail on any E-line in their logs.

**D-156 (target anyone) + D-157 (the off-screen edge marker):** see
DECISIONS.md. The targeting probe now walks the REAL flow (fresh boot,
select the door, R walks and opens it, real combat entry) — no
teleports, no autopause toggles — and verifies by pixel scan: the
reticle renders on-screen (6,513 px on the raider) AND the edge marker
fires off-screen (58 px at the border beside the Witch).

**Selftest: 64/64 with zero E-lines.** Gate: see HANDOFF for the final
verdict (the lanes are now E-line-hardened).


## Phase 30 — r53 (2026-12-10): the interaction pass — cycle, brackets, the menu

**The user's three rulings, all root-caused and pixel-verified:**

- **D-158 (cycle everything):** the cycle read creatures only. ONE list
  now: hostiles (by distance) + friendlies + companions + every discovered
  non-CREATURE interactable. The object half lands in a new select_object
  path (frame label + brackets + the R two-step). The crew prop carries
  the interact_id meta the room builder gives authored instances; the
  node lookup falls back to the capsule registry.
- **D-159 (corner brackets):** the inverted-hull silhouette (a grown
  duplicate with front faces culled) read as a giant brightly colored
  capsule. Retired. The highlight is now thin L-marks at the four
  vertical corners of the target's own box — world-space segments that
  ride the target, plus a HUD-side pair (selection_brackets.gd) that
  projects the box each frame and clamps to the viewport edge off-view.
  Pixel-verified HOLLOW: 0 amber pixels in the box centers on both
  probe shots (the old silhouette was a filled wrap).
- **D-160 (the overhead actions menu):** Ch9 §6/AC-9.6 spec'd the
  "overhead target icons" from day one; nothing ever shipped. New
  overhead_menu.gd: the panel floats above the selected hostile — name,
  head-of-queue ability, pre-spend odds from Rules, elite battery pips.
  First run drew nothing: the widget read its own 0x0 rect for the
  viewport bounds, so the on-screen guard rejected everything; it now
  reads the viewport (and the widget is FULL_RECT anchored).
- **D-161 (the frame's elite pips):** six segments at the target
  frame's right edge, live count, elite-gated.

**E-212 (the r50 entry-placement item, closed):** after a door
transition the party landed mid-corridor instead of at the linked entry
mark. THREE stacked causes, all fixed in _enter_area: (1) the door
consumer re-entered the area with entry_point="" (a second transition
that re-placed the party at a fallback entry) — now the route's
transition is authoritative and the consumer rebuilds the presentation
only (sim_done); (2) a live click-walk's nav target survived the swap in
the OLD area's coords — cancelled and nulled for the whole party;
(3) the queued move STAMPS (the r49 drift, resurfacing across a
boundary) kept applying after the nav clear — sim.movement.cancel_moves
per party member. Probe-verified: the leader stands at the entry mark
(0,0,4.5), nav null, combat engages naturally.

**Verification:** probe53 P1/P3 PASS (pixel-scanned: brackets hollow,
the menu above the raider at 807 mint px); entry probe PASS; selftest
64/64 zero E-lines.


## Phase 30 — r54 (2026-12-10): the bracket placement fix + the map/portrait pass

**The user's report:** "the selection box gets stuck at 0,0 on multiple
targets, SOMETIMES it will find the correct one."

**E-213 — root cause, confirmed:** the r53 bracket code read
mesh-LOCAL `get_aabb()` values (centered on each child mesh, at the
child's local position) and used them as WORLD coordinates — attached
to the target's PARENT. Every box landed around the parent's origin:
targets idling near the scene origin (the party in the bunk room)
looked right; everything else got a box at (0,0). "Sometimes correct"
was the tell. The verification gap that let it ship: my r53 pixel
scans asserted PRESENCE and HOLLLOWNESS, never POSITION.

**The fix (D-162):** ONE box source — `selection_brackets.box_local`
(the wrapped box in the TARGET's own frame, full child local
transforms, bracket meshes excluded). Both renderers use it: the world
L-marks are authored in that frame and attached to the TARGET (they
ride it wherever it walks), the HUD pair projects it through
`global_transform`. Godot 4.7 note: AABB transforms use the `*`
operator (`t * aabb`) — `Transform3D.xform(AABB)` is not a method;
`xform(Vector3)` is.

**Verification hardened:** probe54 asserts POSITION, not presence —
segment attachment to the selected node (16/16), XZ-center error
(<0.7m; measured 0.00-0.08m), body-column containment, and the
projected rect center vs the target's own projection (3-83px). The
selftest gained the attachment assert (65 checks now).

**D-163 — the corner minimap (Ch9 §7, AC-9.7; spec'd day one, never
shipped):** one datasource with the full map (map_service.snapshot).
North-up player arrow, visited-only fog — the OLD feed marked every
room of an area visited ON ENTRY (the fog was a lie); now the room the
party STANDS IN becomes visited, per frame (containment test). Hostile
dots ride the phase-3 perceived maps (mutual perception — no radar
through walls). Demo caveat: both demo areas are single-nav-room
(corridor_run is one 3x10 box), so multi-room hiding can't be probed
in-game; the code path only marks the containment room.

**D-164 — portrait click-to-target (Ch9 §4, never shipped):** the
party bars expose portrait hit rects (local frame → global rect
mapping); the click pipeline asks the widget BEFORE the world pick;
one selection authority. Clicking the currently-targeted member's
portrait passes to the next (the targeted one is excluded from the
hit list).

**Verification:** probe54 full PASS (brackets ×4 kinds, minimap,
portrait click), zero E-lines; selftest 65/65 zero E-lines.
