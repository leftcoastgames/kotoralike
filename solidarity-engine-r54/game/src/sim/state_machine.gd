# state_machine.gd — the WORLD sub-state machine (Ch1 §7; Ch5 §2 D-67)
# EXPLORATION / COMBAT / DIALOG / CUTSCENE / MENU / TACTICAL — with the one
# property that matters: does SimClock run? Pause engages ONLY between ticks
# (a tick always completes). Transitions emit sim_state_changed. Combat entry
# atomicity is the director's (Phase 1); this machine owns Dialog/Cutscene/
# menu/tactical enter/exit and the pause-tree composition (menu + tactical
# compose — the world stays frozen until EVERY source clears).
extends RefCounted

const STATES := ["EXPLORATION", "COMBAT", "DIALOG", "CUTSCENE", "MENU", "TACTICAL"]
const CLOCK_RUNNING := {"EXPLORATION": true, "COMBAT": true, "DIALOG": false,
                        "CUTSCENE": false, "MENU": false, "TACTICAL": false}

var state: String = "EXPLORATION"
var pause_sources: Dictionary = {}      # source -> true (menu/tactical compose)

func transition(sim, to: String) -> Array:
    # Emits sim_state_changed and applies freeze semantics on the sim.
    # E-186: the sim's `state` mirror is kept in lockstep — the auto-pause
    # writes sim.state directly, and the old split (machine TACTICAL vs
    # sim EXPLORATION) made Space's resume a silent no-op forever.
    if not STATES.has(to):
        return []
    var from := state
    state = to
    sim.state = to
    sim.frozen = not CLOCK_RUNNING.get(to, true)
    sim.events_emit("sim_state_changed", {"from": from, "to": to})
    return sim._last_events()

func enter_combat(sim, reason: String) -> Array:
    # combat entry rides the director's atomicity (Phase 1)
    var from := state
    state = "COMBAT"
    sim.state = "COMBAT"
    sim.frozen = false
    sim.events_emit("sim_state_changed", {"from": from, "to": "COMBAT"})
    return sim._last_events()

func push_pause(sim, source: String) -> Array:
    # menu/tactical pause sources COMPOSE (Ch9 §2): frozen until all clear
    pause_sources[source] = true
    if not sim.frozen:
        return transition(sim, "TACTICAL" if source == "tactical" else "MENU")
    return []

func pop_pause(sim, source: String) -> Array:
    pause_sources.erase(source)
    if pause_sources.is_empty() and (state == "MENU" or state == "TACTICAL") and not sim.dialogue_active:
        return transition(sim, "EXPLORATION")
    return []

func clock_runs() -> bool:
    return CLOCK_RUNNING.get(state, true)
