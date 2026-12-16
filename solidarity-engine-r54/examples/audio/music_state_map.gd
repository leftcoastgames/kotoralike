# music_state_map.gd — per-area music states, schema seed (spec Chapter 15 §4; D-127)
# Game-repo home: src/data/music_state_map.gd. Music is STATE DATA, never
# scripts: an area's AreaData names this map (Chapter 8's ref, resolved here),
# wrapping one AudioStreamInteractive whose states are the area's emotional
# vocabulary. The two core transitions are BUS-DRIVEN and engine-guaranteed —
# combat_started crossfades any state to "combat" within FB-AUD-01;
# combat_ended releases back on the same ramp — no scene code, no cutscene
# flag, no camera read (ducking follows the bus; so does music).
class_name MusicStateMap
extends Resource

var id: StringName                    # e.g. &"music.first_planet"

# State -> stream refs inside the AudioStreamInteractive (explore, combat,
# plus authored extras — tension, triumph). "explore" and "combat" are the
# two reserved names the bus-driven transitions target.
var states: Dictionary = {}           # {&"explore": <stream>, &"combat": <stream>, ...}

# Authored extras may declare their own entry transitions; the explore↔combat
# pair always uses FB-AUD-01 and is NOT authored per area (engine-guaranteed).
var extra_transition_s: Dictionary = {}   # {&"tension": 2.0, ...} — extras only

# Stingers are one-shot cues on the Music bus (SfxCue, §6), NOT state
# changes: the victory sting is a response to combat_ended{outcome: VICTORY}.
var stingers: Dictionary = {}         # {&"victory": &"sfx.victory_sting", ...}

# Cutscene steps may name a state change (the timeline says WHEN); skip
# re-runs the cursor's pure function (D-106) — music state after a skip
# equals music state at the terminator, both functions of the same data.
func state_after_skip(terminator_state: StringName) -> StringName:
	return terminator_state
