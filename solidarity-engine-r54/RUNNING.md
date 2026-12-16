# RUNNING.md — how to PLAY the engine (the human-runnable demo, Phase 23)

## Launch

```
./play.sh
```

That boots `game/demo/playground.tscn` (the project's main scene): the real
simulation — combat, party AI, stealth, dialogue, interaction, saves — in the
three Spire rooms with grey-box props. Everything on screen is engine
geometry (D-137); the game has no art assets yet, by design.

Other launches:

```
./play.sh --editor                                   # open the editor
./play.sh --scene res://tests/spire_bunk_room.tscn   # the old CI smoke room
./play.sh -- --selftest                              # scripted keyboard walk
```

`play.sh` finds Godot 4.7.2 via `$GODOT`, `tools/bin/`, the Godots version
manager, then `PATH`. The same autodetect runs `tools/ci_gate.sh` (the one
CI run) with no arguments.

## Keys (the FB-INP table; also drawn in-game, top right)

| Keys | System |
|---|---|
| W/S or ↑/↓ forward-back · Z/C strafe · A/D or ←/→ orbit the camera (SHIFT walks) | movement (the arrows mirror WASD everywhere, r51/E-203) (D-150; run 6 m/s is the default, FB-MOV-01/02 r47) |
| Click a person / locker / door | SELECTS it (any distance — E-187) |
| R | walks to the selection and uses it; no selection = nearest prompt |
| Click an enemy | targets it · an empty click clears the selections |
| A/D orbit | camera (r49 swap: D orbits right; the zoom is removed; the camera moves with you, E-179) |
| (layer switches CUT — into/out of dialogue is a hard cut, E-185; the HUD scales to any window size) | presentation |
| Q / E | hostile target cycle (FB-INP-14) |
| 1–7 | quickbar immediate-invoke (FB-INP-06/07) |
| R | interact / talk / confirm dialogue (FB-INP-08) |
| Space | pause / advance dialogue (FB-INP-03) — the fight also auto-pauses each round (FB-CLK-09, spec default ON); SPACE resumes |
| Tab / V / F / G | leader cycle, solo, disengage, stealth |
| Esc / M | the eight-tab hub / the fog-of-war map |
| F4 / F5 | quick save / quick load (FB-INP-17) |
| K, then Ctrl+1–4 | command focus + stance (or click a party bar) — r51: C is strafe |
| X / T | weapon twirl (the wedge spins — E-181; the real flourish is a Ch14 asset) / tooltips (not rendered yet) |

The bottom-right ticker prints every sim event, including rejection reasons —
if a key "does nothing", the reason (BATTERY_NOT_READY, NOT_ARMED,
STAT_TOO_LOW, OUT_OF_RANGE, PARTY_NOT_GATHERED…) is the answer.

## What to test, system by system

- **The start room is safe** — no creatures spawn there. Movement, the
  camera (A/D orbit, wheel zoom), clicking the crew to talk, clicking the
  lockers, and the save/load chain are all testable before any fight.
- **Click-to-interact:** click a person to talk, a locker to open, a door
  to walk through. Out of reach, the party walks there first. Clicking the
  floor walks the party (KotOR-style). Clicking an enemy selects it.
- **Combat:** the raider waits in the CORRIDOR behind the door — opening
  it starts the fight (perception, 12 m sight, LOS-gated). Rounds are 3 s
  ticks; the action queue (top-left) and the combat log narrate. Watch the
  battery (binary cost, 18 s recharge) and arming (sparking_iron starts
  armed; reignition arms on a miss). The fight also auto-pauses each round
  (FB-CLK-09's default) — SPACE resumes.
- **Party:** Tab switches the leader (camera + quickbar page follow); V is
  solo mode; Ctrl+1–4 or clicking a party bar sets MELEE/RANGED/GRENADIER/
  SUPPORT; companions fight on their own policies.
- **Stealth:** G hides you while the belt generator is equipped (it is, on
  the Captain). One roll per 6 s window per observer; attack to break.
- **Interaction:** R or clicks on lockers (loot), doors (area
  transitions), the corridor's medprinter (a LOGICAL 12 gate), and the
  crew member (the mutiny conversation, keyboard-driven). The armory
  bulkhead is a SPATIAL/LOGICAL 14 gate — the Captain fails it; Tab to the
  Engineer, who passes. The armory's elite waits behind it.
- **Items:** slot 5 is a medpac (heals out of combat through the world
  services), slot 6 a grenade (Q/E a target first; friendly fire is ON).
- **Saves:** F4 quick-saves through the real save chain (hash + packs);
  F5 rebuilds the session from it. Saves live in `saves/` next to this file.
- **HUD/menus:** Esc opens the hub's eight tabs (read-only in combat);
  M shows the visited-only fog map.

## The verification harness

```
./tools/ci_gate.sh              # suite + lint + balance + slice + corpus
./play.sh -- --selftest         # the keyboard walk (needs a display or Xvfb)
```

The selftest presses real keys and asserts the sim answered; screenshots
land in `screenshots/`.
