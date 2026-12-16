# dm_state_adapter.gd — the DM expression surface routed to the bridge's
# mutation vocabulary (D-03 rev 2's port, E-163). Dialogue Manager evaluates
# `do set_choice(...)` against the game states we hand it; THIS adapter is
# the state: every method is one mutation, applied through the bridge's
# _apply_mutation (the same writes, the same events, the same ChoiceMemory
# the hand-rolled runtime made — nothing in DM touches the sim directly).
class_name DMStateAdapter
extends RefCounted

var bridge: Variant     # the DialogueBridge (owns _apply_mutation)
var sim: Variant        # the sim (the mutation target)

func _init(p_bridge = null, p_sim = null) -> void:
    bridge = p_bridge
    sim = p_sim

# --- the mutation vocabulary (mirrors the bridge's _apply_mutation) --------------
func set_choice(scope: String, id: String, token: String) -> void:
    bridge._apply_mutation(sim, {"set_choice": {"scope": scope, "id": id, "token": token}})

func set_flag(scope: String, id: String, value: bool) -> void:
    bridge._apply_mutation(sim, {"set_flag": {"scope": scope, "id": id, "value": value}})

func counter(scope: String, id: String, delta: int) -> void:
    bridge._apply_mutation(sim, {"counter": {"scope": scope, "id": id, "delta": delta}})

func quest(quest: String, entry: int) -> void:
    bridge._apply_mutation(sim, {"quest": {"quest": quest, "entry": entry}})
