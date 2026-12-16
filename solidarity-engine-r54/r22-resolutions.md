# R22 Resolutions — Phase B + C execution record (2026-11-24)

The r22 revision executed the Phase A audit's worklist (W-1…W-9) under the
user's rulings of 2026-11-24 (both rounds — verbatim in
`analysis/user-rulings-2026-11-24.md`). This register maps every finding of
the r20 gap analysis to its disposition and **who decided it** — the
distinction the precedence model (D-152) turns on. Disposition codes:
**RULED** (person ruling, quoted), **KEPT** (resolved earlier, verified),
**REVISED** (spec text changed), **ADOPTED** (engine ruling absorbed into
spec), **MECH** (mechanical fix), **REBASED** (toolchain), **DEFERRED**
(open item). Where it landed: chapter §section or file.

Status: **spec corpus r22 verified — `spec_check.py` 0 errors / 0 warnings /
25 PASS families; full CI gate GREEN on 9 lanes (suite 228/228 + corpus).**

## The rulings that drove this round (round 1 + round 2, 2026-11-24)

| Ruling | Disposition |
|---|---|
| D-03 rev 2 — vendor the addons (hand-rolled are placeholders) | REBASED+REVISED — pins verified (DM v4.2.0 / LimboAI 1.8.x / PC v0.12, all on 4.7.2); TOOLCHAIN.md + research §3 + Ch5 §3 |
| D-147 — four stances (melee/ranged/grenadier/support) | RULED — Ch2 §7, Ch4 §6, Ch7 §8, FB-CBT-30, FB-CBT-28 re-scoped |
| D-148 — full stealth, user's roll formula | RULED — Ch2 §4.6 + §4.3 row, Ch7 §7 (generator), Ch8 §7, bible/stream registry |
| D-149 — disengage + zone-transition break + unbounded pursuit | RULED — Ch2 §2/§9/§10, Ch8 §4/§9, Ch13 §8, FB-INP-18 |
| D-150 — movement & input authority (envelope) | RULED — Ch1 §6.1 + §3/§4/§11, bible FB-CLK-10 |
| D-151 — Godot-native navigation + LOS | RULED — Ch8 §3, Ch4 §8 (avoidance off), research §3 |
| D-152 — precedence model v2 (pillars are user-designed) | RULED — DECISIONS.md R22; deviations table (research §2) |
| Stance mapping: four REPLACE the old set (Hold deleted) | RULED (round 2) — S-06, D-39 rev 2, Ch4 §6/AC-4.5 |
| Movement envelope: proposed confirmed | RULED (round 2) — D-150 |
| Stranded combat: chase forever; zone break (party gathered); reset on re-entry | RULED (round 2) — D-149; the living-only reading flagged as O-10 |
| Navigation: Godot-native wherever possible | RULED (round 2) — D-151 (overrode the audit's authored-graph recommendation) |

## Per-finding dispositions (F-01…F-57)

| ID | Disposition | Where |
|---|---|---|
| F-01 | RULED (D-150) | Ch1 §6.1 — the movement & input authority; AC-1.15 |
| F-02 | REVISED (completes the ratified half) | Ch1 §3 — latency semantics + per-step ingest |
| F-03 | KEPT (R21, verified) | bible FB-DLG-01 |
| F-04 | MECH | Ch3 §1 — level-up paragraph corrected |
| F-05 | REVISED (deviation labeled) | FB-CBT-11 + research §2 deviations table; second-attack tier deferred → O-11 |
| F-06 | RULED (D-147) | Ch2 §7 + Ch4 §6 + Ch7 §8 + FB-CBT-30 |
| F-07 | RULED (D-148) | Ch2 §4.6; stealth generator Ch7 §7 |
| F-08 | RULED (D-151) | Ch8 §3 (navmesh, LOS raycasts, room graph) |
| F-09 | RULED (D-151) | Ch8 §3 — AreaNavMesh/NavigationRegion3D replaces the nonexistent-API claim |
| F-10 | REVISED | Ch4 §8 — continuous following; FB-MOV-10 1.5 s |
| F-11 | REVISED (KotOR precedence) | Ch2 §7 — leader auto-basics; AC-2.19 |
| F-12 | RULED (D-149) | Ch2 §2/§9 — disengage, exits, unbounded pursuit; O-10 flags the re-entry scope |
| F-13 | MECH (documented) | Ch8 §5 — ambush interrupts authored-only, queue-until-unfreeze |
| F-14 | KEPT (R21, person-ratified) | Ch13 §8/§9 |
| F-15 | MECH+REVISED | Ch12 §6 — memory-fold rule stated; citation → cutscene_service.gd |
| F-16 | REVISED | Ch14 §5 — windup/contact anchoring stated; E-116 adopted |
| F-17 | ADOPTED (E-119) | Ch12 §7 — travel-to-mark through the one locomotion system |
| F-18 | REVISED | Ch12 §4 — sound/music/vfx step kinds; cutscene_data.gd KNOWN_KINDS |
| F-19 | REVISED (agent design, surfaced) | Ch10 §12 — the narration queue policy |
| F-20 | MECH | research §2 — per-engine attribution + kDuration path fixed |
| F-21 | REBASED (D-03 rev 2) | Ch5 §3 — DM v4.2.0 + v4 syntax verified; research §3; TOOLCHAIN |
| F-22 | REBASED | research §3 + TOOLCHAIN — gdUnit4 v7.0.0 vendored |
| F-23 | REVISED (D-03 rev 2) | Ch4 §5 — update_mode = MANUAL, asserted in CI (AC-4.7) |
| F-24 | RULED (D-150) | Ch1 §6.1 — the envelope subsumes it |
| F-25 | KEPT+DOC (pillar) | research §2 deviations + Ch2 §4.4 (the harness cells stand) |
| F-26 | KEPT+DOC (KotOR verdict: keep) | FB-CBT-23 — save-for-half intent documented |
| F-27 | MECH | FB-CLK-09 — combat-local parity formula |
| F-28 | MECH | Ch1 §8 + Ch4 §2 — ON_COOLDOWN + cooldown vocabulary deleted; D-144 rev 2 |
| F-29 | MECH | research §1/§2 — OpenAEO, Andastra, checked-on dates; FB-DLG-04's BBC figure |
| F-30 | RULED (D-150) | Ch1 §6.1 + Ch8 §7 — per-step perception sweep |
| F-31 | ADOPTED (E-107) | FB-DLG-06 + Ch1 §6 — bark stream + sim-proxied cooldown |
| F-32 | REVISED (KotOR precedence) | Ch2 §5 + Ch8 §10 — resolving-action killer; AC-2.6/8.7 |
| F-33 | MECH | FB-MOV-06 — half-rate distance rename |
| F-34 | MECH | bible §4 + research — both speed tables cited |
| F-35 | MECH | research §2 — not-located constants marked assumed/M-08 |
| F-36 | MECH+RULED (F = D-149) | FB-INP-15…18 — X/T/F4-F5/F added |
| F-37 | REVISED (corpus assembled) | README r22, DECISIONS.md in-tree, spec_check.py ported + scoped; corpus lane GREEN |
| F-38 | KEPT (R21, verified) | examples/ (37 files) |
| F-39 | KEPT (R21, verified) | examples/ (buggy seeds dropped in re-derivation) |
| F-40 | MECH (completed) | Ch13 §12 fixture — materials/licenses removed, combat:{} added, bought 30/30 (the R21 file was an illegal character — fixed by r22_corpus_fixes.py) |
| F-41 | KEPT (verified) | examples/party/companion_roster.json |
| F-42 | MECH | Ch1 §6 + Ch2 §4.2 — enum-name stream keys |
| F-43 | COMPLETE+ADOPTED (E-113) | Ch1 §8 catalog-closure rule; spec_check runs the closure |
| F-44 | MECH | DECISIONS.md D-94 rev 2 — tier-effects clause struck |
| F-45 | KEPT (person-backed) | Ch1 §2 projection family (D-139/D-140 rev 2) |
| F-46 | MECH (completed) | FB-CBT-03 removed (§0 rule 2 loses it); FB-CBT-04 scoped live |
| F-47 | MECH | Ch14 §8 — slot-hooks vs Odyssey model hooks mapped |
| F-48 | MECH | README r22 — cross-refs corrected (replays §6, streams D-143) |
| F-49 | DEFERRED (tuning) | Ch3 §3 exemplar Musical — content-pass item, not r22 scope |
| F-50 | MECH | Ch8 §12 — quartermaster + revoked license replaces the shopkeeper |
| F-51 | MECH | Ch1 §8 + Ch13 — IN_COMBAT, PACK_TOO_OLD, CARRY_CAP/LICENSE_REQUIRED; D-144 rev 2 |
| F-52 | KEPT (R21) | Ch2 §4.3 citation |
| F-53 | MECH | Ch7 §4/§5 — expected-damage-per-swing metric named |
| F-54 | RULED (D-148 + D-90) | Ch2 §4.3 — stealth row replaced, environmental row deleted |
| F-55 | MECH | Ch7 §4 — one canonical slot id; Ch14 §8 |
| F-56 | MECH | Ch2 §4.4 — 3.5× |
| F-57 | MECH | Ch3 §7 — on-kill rider reworded |

## New defects found and fixed at r22 (the audit's N-1…N-4)

| ID | Disposition |
|---|---|
| N-1 history corruption | REVISED — `scripts/r22_history_repair.py`: every chapter sorted by date, renumbered monotone; duplicate rev rows gone; README re-synced |
| N-2 corpus incomplete | REVISED — README/DECISIONS/spec_check ported in-tree; corpus lane runs in ci_gate (E-133 honored at last) |
| N-3 fixture drift | MECH — Ch13 §12 ↔ §4 reconciled (r22_corpus_fixes.py) |
| N-4 dangling citation | MECH — Ch12 §6 → cutscene_service.gd; KNOWN_KINDS restored to cutscene_data.gd |

## Interpretations an agent made under a ruling — ruled on 2026-11-24 (round 3)

1. **O-10 (D-149's edge):** reset-on-re-entry applies to the encounter's
   *living* combatants; destroyed hostiles and looted containers persist per
   the world diff. **CONFIRMED** ("everything else looks good") — O-10 closed.
2. **Default stance (D-147's open detail):** weapon-appropriate on join /
   switch-away (ranged weapon → RANGED, else MELEE) — KotOR's Default Attack
   behavior; GRENADIER/SUPPORT are always explicit choices. **CONFIRMED.**
3. **Leader auto-basic (F-11):** the idle leader auto-fills the basic against
   their current target (KotOR Default Attack applies to the player character
   too); a switched-away ex-leader takes the default stance. **CONFIRMED.**
4. **Stealth detection cadence (D-148's open detail):** ~~one check per
   (observer, hider) pair per tick~~ **RULED (D-148 rev 2): one roll per
   check — the stealther's, compared against each observer's lower-of DC;
   ambient cadence 6 ticks / 18 s (3 rounds, the battery-recharge length,
   FB-CLK-11); noise events force an immediate off-cadence check.** A
   per-tick cadence would guarantee spotting a committed hider.
5. **Combat-saver ordering:** `combat_ended{AREA_TRANSITION}` publishes
   before the transition's autosave trigger — the escape is a saved
   checkpoint (Ch13 §8). **CONFIRMED** (unchanged, stands with the round).

## Engine conformance — Phase D queue — CLOSED (items 1–8 and 10 DONE: r36–r39 passes I–IV + r40–r42; item 9 — the cutscene audio steps — is the remaining flank)

Ordered queue, with the r36 status (phase15-report.md, E-134…E-143):

1. **DONE (r37, pass II)** — the movement layer: per-step movement
   (analytic blocks, E-144), input at the movement edge, quantized
   positions, movement records in the replay, the 30/60/144 matrix
   (AC-1.15, 9 tests), stealth's RUNNING break and the walk-mode cap.
   phase16-report.md; E-144…E-149.
2. **DONE (r36; vendored r40)** — the four-policy BT (D-147) on the
   hand-rolled engine (semantics-identical, 14 tests). r40: LimboAI
   1.8.1 VENDORED + boot-verified (the GDExtension loads live on 4.7.2,
   VENDORED.md records the pin/checksum); the `update_mode = MANUAL`
   PORT remains engine work.
3. **DONE (r36)** — stealth (D-148 rev 2): mode, generator item, the
   one-roll-per-window detection, breaks, perception filtering. RUNNING
   break deferred to item 1.
4. **DONE (r36)** — the disengage + AREA_TRANSITION exit + the
   party-gathered gate (PARTY_NOT_GATHERED) + reset-on-re-entry.
5. **DONE (r36)** — kill credit (attacker-first, ledger fallback,
   SELF_KILL) + the reason-enum sync (ON_COOLDOWN removed;
   PACK_TOO_OLD/CARRY_CAP/LICENSE_REQUIRED/PARTY_NOT_GATHERED added).
6. **DONE (r36)** — the leader auto-basic (F-11) + weapon-appropriate
   default stance on switch-away.
7. **DONE (r38, pass III — phase17-report.md, E-150…E-155)** — Godot-native
   nav/LOS (D-151): NavigationRegion3D per area,
   map_get_path, raycast LOS (supersedes E-105's authored blockers,
   semantics preserved).
8. **DONE (r39, pass IV — phase18-report.md, E-156…E-158)** — the narration
   queue policy's consumer (priority classes + per-subject coalescing).
9. **OPEN — cutscene sound/music/vfx steps** (the vocabulary is spec'd;
   the engine's step parser gains the kinds).
10. **DONE (r41, pass V — the ports, E-162/163/164)**: LimboAI drives
    the companion policy (tree .tres, MANUAL BTPlayers, claims
    byte-identical); Dialogue Manager compiles+walks the conversations
    (DM-syntax cold open, the state adapter routes mutations through the
    bridge); Phantom Camera renders the D-98 stack (camera_host.gd,
    layer priorities, FRAMED follow, INV-01 hash-proven). Remaining on
    the vendors' flank: the DM choice-list balloon (ours to build) and
    the game scenes wiring camera_host in — DONE (r42): the slice +
    interact rooms render the balloon and the PCam stack, the mocks
    deleted; the DM choice-list balloon LANDED with them (E-165).

Plus the r36 bonus the fork corpus forced: four save round-trip fixes
(E-137/E-138 — queue/current_target/initiative/telegraphs/grant_fired ride
the sheets and combat section; out-of-combat restores rebuild the
arbitration order).

r40 also closed the content notes: the 60 tree abilities authored
([P] placeholders, E-160), the support battery pipeline live, the spire
nav/rooms authored, FB-MOV-01/02 placeholder rows (M-01 pending).

— End of register. Every row is traceable: finding → disposition → landing
spot → decider. The corpus is the working copy (`specs/` + root files); the
r20 originals remain untouched evidence.
