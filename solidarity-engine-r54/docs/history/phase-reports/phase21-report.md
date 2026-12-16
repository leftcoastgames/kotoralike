# Phase 21 Report — r42: the choice-list balloon (ours, per D-62)

**Date:** 2026-11-24 · **Tree:** r42 · **Spec:** r22 ·
**Gate:** CI GREEN, 9/9 lanes · **Suite:** 307/307 (297 + 10 new) ·
**Verdict:** the dialogue presentation contract is real — the KotOR
balloon exists as a component, the canonical scenes render it and the
Phantom Camera stack, and the valve held (INV-01 hash-proven).

## What landed

### The balloon (E-165)

`src/presentation/dialogue/dialogue_balloon.gd` — D-62's ruling,
rendered:

- **Numbered full-sentence options** (FB-DLG-03): 1–9, TLK-resolved
  (D-63 — a missing key is the coverage gate's business, never a raw
  key on screen); D-pad/click navigation with wrap; number keys select.
- **Gates** (D-65 rev 2): below-threshold options render locked +
  dimmed with the requirement visible ("INTERPERSONAL 16"); selection
  still routes — the bridge's pure-threshold rejection answers, the
  lock stays on the list.
- **Presence-hidden options** (Ch5 §9) simply never appear — the
  bridge's `visible_options()` already excludes them.
- **Pacing presentation-side** (FB-DLG-02): the duration rides the
  line_shown payload (the bridge's max() already computed); `# wait`
  holds the line open; `press_to_continue` flips auto-advance off
  globally (D-21's accessibility setting); the expired hook fires the
  ROOM, never the sim.
- **Reading-first linger**: the terminal node's line plays, THEN the
  conversation completes — the completion never erases a line
  mid-read; the room hides the balloon when it moves on.
- **The valve discipline**: the balloon routes `dialog_advance`
  INTENTS through the world services and reads the bridge's public
  surface. INV-01 with teeth: the same mutiny conversation driven
  through the balloon vs routed directly — the event-log hashes are
  byte-identical.

**The gap it flushed out:** the balloon is the first REAL TLK consumer
— and the cold open's `mutiny_opt_stand_down` + the three closer keys
never existed in any table (nothing resolved them until now). Both
locales and the CSV carry the canonical strings.

### The canonical scenes (E-166)

- **`slice_room.gd`** — the conversation leg runs the real balloon and
  the Phantom Camera rig: DIALOG's PCam owns the frame (layer 4) with
  the BOTH two-shot through `dialog_shot`; the choice routes through
  the balloon's intent path; the hand-rolled conversation panel and
  its hand-placed camera are deleted.
- **`spire_interact_room.gd`** — its mock Balloon class (the same
  contract, stubbed) is deleted; the session opens and refreshes the
  real balloon with the canonical TLK strings (the smoke placeholders
  are gone); the reading-first linger carries the closer's line into
  the next beat.

## Acceptance criteria (tests/test_ac_phase21.gd, 10 cases)

- The balloon renders the contract (speaker + resolved subtitle, 3
  numbered full-sentence options, selection lands on 1); select(1)
  routes one intent — choice_made, the closer's line, COMPLETED, the
  mutation lands, the balloon clears; locked options dim with the
  requirement and survive rejection; presence-hidden options absent
- Pacing: FB-DLG-01 floor ≥ 10 s, the expired hook fires once,
  press-to-continue and `# wait` both hold; D-pad navigation wraps
  (locked options highlight)
- INV-01: the balloon-driven conversation hashes byte-identical to
  direct routing
- The camera host renders the CLOSE family within its framing budget
  and DIALOG owns at layer 4
- The rooms: the slice's conversation leg carries the balloon (3
  options, resolved text) + the DIALOG PCam layer + completion through
  the intent route; the interact room's balloon is the real component
  with canonical strings and the linger

## Verification

```
tools/ci_gate.sh --quick (SPEC_ROOT=…)   → GREEN, 9/9 lanes
  gdUnit suite: 307/307 (297 + 10 balloon/room proofs; 0 err / 0 fail)
  lint gate: 30 sets · balance: in band · feel projection: byte-identical
  golden ratchet: PASS · corpus: 0 errors / 0 warnings
```

## What remains

- The HUD/menu shell for the full game flow (the rooms carry the
  pattern; the real scenes come with the chapter content).
- Cutscene audio steps (Ch12), M-01's walk/run measurement, the
  content finals (the [P] names/tuning, the hybrid heal-on-attack
  pipeline), and the DM translation-export lane for the second locale
  (the pirate table exists; the export wiring is authoring workflow —
  Ch16).
