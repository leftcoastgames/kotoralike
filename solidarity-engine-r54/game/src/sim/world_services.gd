# world_services.gd — the Phase 3 service spine bound to a sim (Ch1 §9:
# the four world/item services are scene-scoped, NOT autoloads — this is the
# per-area composition that binds them and routes intents).
# Owns: InventoryService, EquipmentService, InteractionService, the mutiny
# conversation + watches, and the intent routing between the state machine's
# states (explore intents -> interaction; dialog intents -> the bridge).
extends RefCounted

const _INV := preload("res://src/sim/items/inventory_service.gd")
const _EQP := preload("res://src/sim/items/equipment_service.gd")
const _INT := preload("res://src/sim/interaction/interaction_service.gd")
const _WATCHES := preload("res://src/sim/watches.gd")
const _CONTENT := preload("res://src/data/item_content.gd")
const _WORLD := preload("res://src/data/interaction_content.gd")
const _MUTINY := preload("res://src/data/conv_mutiny_cold_open.gd")
const _WORLD_SERVICE := preload("res://src/sim/world/world_service.gd")
const _ENCOUNTER := preload("res://src/sim/world/encounter_service.gd")
const _CUTSCENE := preload("res://src/sim/cutscene/cutscene_service.gd")
const _DECK := preload("res://src/data/spire_deck.gd")

var inventory
var equipment
var interaction
var watch_rules
var world                          # Ch8 areas/transitions/diff/triggers
var encounters                     # Ch8 §9 placement/leash/waves
var cutscenes                      # Ch12 sequencer (the pure cursor)

func bind(sim, db) -> void:
    # db is the live DataDB autoload (or test instance): register the dict
    # content, then build the services against it.
    db.register_dictionary(_CONTENT.ITEMS)
    inventory = _INV.new(db, sim.rng)
    equipment = _EQP.new(inventory, db)
    interaction = _INT.new(inventory, equipment, db)
    watch_rules = _WATCHES.new()
    sim.watches = watch_rules
    # Phase 7: the injected stores — src/sim never touches autoload globals
    # by bare identifier (script-mode compile safety; the lint gate loads
    # these files with -s where autoloads don't exist).
    sim.choice_memory = ChoiceMemory
    # Ch5 §6's four consumers include REPLAY: every ChoiceMemory write
    # journals into the sim's event log (choice_flag_set). Restore-path
    # writes are exempt (they rebuild what the log already contains — the
    # hook detaches during ChoiceMemory.restore by the save flow itself).
    ChoiceMemory.sim_emit_hook = Callable(self, "_cm_journal")
    # ChoiceMemory enums declared at authoring (D-64 rev 3 — lint surface)
    ChoiceMemory.declare_enum(_MUTINY.MUTINY_ENUM.id, _MUTINY.MUTINY_ENUM.options)
    watch_rules.load_rules(_MUTINY.WATCHES)
    # the room's containers + interactables (Phase 3 legacy surface — kept
    # for the bunk-room fixture; the deck areas own the world now)
    for cid in _WORLD.CONTAINER_CONTENTS:
        inventory.declare_container(cid, _WORLD.CONTAINER_CONTENTS[cid])
    for obj in _WORLD.INTERACTABLES:
        var data: Dictionary = obj.duplicate(true)
        if data.has("contents"):
            data.erase("contents")
        interaction.declare(data)
    for obj in _WORLD.INTERACTABLES:
        if String(obj.get("kind", "")) == "CONTAINER":
            var target := String(obj.get("id", ""))
            var ccontents: Dictionary = _WORLD.CONTAINER_CONTENTS.get(String(obj.get("contents", "")), {})
            if not ccontents.is_empty():
                inventory.declare_container(target, ccontents)
    # Phase 4: the world spine — areas, encounters, cutscenes
    world = _WORLD_SERVICE.new()
    world.ws_services = self          # corpse declarations route back through the composition
    sim.world_ref = world             # the director reads nav blockers through this (Phase 10)
    world.register_reactions(_WORLD.REACTIONS)   # D-87: NPC reactions from content
    for area in _DECK.AREAS:
        world.register_area(area)
    encounters = _ENCOUNTER.new()
    for enc in _DECK.ENCOUNTERS:
        encounters.register(enc)
    cutscenes = _CUTSCENE.new()
    # the sim's hooks (the composition sets them — the sim never imports this)
    sim.world_hook = Callable(self, "tick_world")
    sim.kill_hook = Callable(self, "record_kill")
    set_sim_ref(sim)

func route(sim, intent: Dictionary) -> Array:
    # the intent router by kind — the closed Phase 3 vocabulary:
    # interact | equip | unequip | use_item | transfer | print | craft |
    # affix_upgrade | start_dialogue | dialog_advance | dialog_skip_line
    var kind := String(intent.get("kind", ""))
    match kind:
        "interact":
            return interaction.interact(sim, intent)
        "equip":
            return equipment.equip(String(intent.get("actor", "")),
                String(intent.get("item", "")), String(intent.get("slot", "")), sim)
        "unequip":
            return equipment.unequip(String(intent.get("actor", "")),
                String(intent.get("slot", "")), sim)
        "use_item":
            return inventory.use_item(String(intent.get("actor", "")),
                String(intent.get("item", "")), sim, sim.director.in_combat)
        "transfer":
            return inventory.transfer(String(intent.get("from", "party")),
                String(intent.get("to", "")), String(intent.get("item", "")),
                int(intent.get("count", 1)), sim)
        "print":
            return inventory.print_item(String(intent.get("station", "")),
                String(intent.get("item", "")), int(intent.get("count", 1)), "party", sim)
        "craft":
            for r in _CONTENT.RECIPES:
                if String(r.get("id", "")) == String(intent.get("recipe", "")):
                    return inventory.craft(String(intent.get("station", "")), r, "party", sim)
            return [sim._stub_event("intent_rejected", {"source": "craft",
                "ability": String(intent.get("recipe", "")), "reason": "UNRESOLVED_ID"})]
        "affix_upgrade":
            return inventory.affix_upgrade(String(intent.get("station", "")),
                String(intent.get("item", "")), String(intent.get("upgrade", "")), "party", sim)
        "dialog_advance":
            return sim.dialogue_bridge().dialog_advance(sim, int(intent.get("option_index", -1)))
        "use_door":
            # a DOOR's linked_to routes through the D-80 transition contract;
            # the interaction service already validated the lock (GATE pass
            # recorded). Combat transitions never happen: enemies end at the
            # boundary (the wipe handoff is Ch2 §2's, not a walk).
            var door: Array = world.areas.get(world.current_area, {}).get("instances", [])
            for inst in door:
                if String(inst.get("id", "")) == String(intent.get("door", "")) and inst.has("linked_to"):
                    var link: Dictionary = inst["linked_to"]
                    world.record_door(sim, String(intent.get("door", "")), true)
                    return world.transition_to(sim, self, String(link.get("area", "")),
                        String(link.get("entry_point", "")))
            return [sim._stub_event("intent_rejected", {"source": "use_door",
                "ability": String(intent.get("door", "")), "reason": "UNRESOLVED_ID"})]
        "cutscene_start":
            # sim passed through (Phase 7): start() freezes the clock and
            # publishes sim_state_changed — the CUTSCENE state is real now
            return cutscenes.start(intent.get("cutscene", _DECK.COLD_OPEN),
                String(intent.get("from", "ROUTE")), {}, sim)
        "cutscene_advance":
            return _cutscene_step(sim, intent)
        "cutscene_skip":
            var r: Dictionary = cutscenes.skip(sim, self, intent.get("cutscene", _DECK.COLD_OPEN))
            return r.get("events", [])
        "dialog_skip_line":
            return []      # pacing is presentation (FB-DLG)
        "start_dialogue":
            # spelling per Phase 0 lint key routing_effect_spelling (Ch5 §2)
            return sim.dialogue_bridge().start_dialogue(sim,
                intent.get("convo", _MUTINY.CONVO), StringName(String(intent.get("npc", ""))))
        _:
            return []

func _cutscene_step(sim, intent: Dictionary) -> Array:
    # one sequencer step: apply its effects, advance the cursor; terminators
    # route (advance_state is the flow edge — COLD_OPEN → CHAR_GEN legal)
    var cut: Dictionary = intent.get("cutscene", _DECK.COLD_OPEN)
    var nxt: Dictionary = cutscenes.advance(cut, ChoiceMemory if sim.choice_memory == null else sim.choice_memory)
    var evs: Array = []
    if nxt["type"] == "ended":
        return evs
    if nxt["type"] == "terminator":
        var term: Dictionary = cutscenes.terminate(sim, self, cut, evs)
        sim.events_emit("cutscene_terminated", {"exit": String(term.get("exit", ""))})
        evs.append_array(sim._last_events())
        return evs
    cutscenes.apply_step(sim, self, nxt["step"], evs)
    return evs

func record_kill(sim, actor_id: String) -> void:
    # the world-diff side of a hostile death: the director's phase-6 emits;
    # the composition records. Events stay the single truth — this is a
    # projection, not a second source.
    if world != null:
        world.record_kill(sim, actor_id)

func tick_world(sim) -> Array:
    # the per-tick world pass: heartbeats (sim-time cadence), leashes at
    # boundaries, reinforcement waves (initiative joins, never mid-tick)
    var evs: Array = []
    if world == null:
        return evs
    # r22 pass III (D-151, E-152): the nav host's commit check — until the
    # servers answer, LOS runs on the authored segment math (identical
    # results; the swap is unobservable in the stream)
    world.nav_pump()
    evs.append_array(world.heartbeat_sweep(sim))
    # D-87: reactions evaluate every world pass (once-rules self-consume;
    # barks under FB-DLG-06's cooldown)
    evs.append_array(world.reaction_sweep(sim, sim.choice_memory))
    if encounters != null:
        evs.append_array(encounters.leash_check(sim, world))
        evs.append_array(encounters.wave_check(sim, world))
    # Ch10: the discovery sweep rides the world pass (the spec's per-step
    # sweep, folded at the tick's flush) — discovered{object, kind} exactly
    # once per object; the prompt projection reads it (r44: the sweep had
    # NO live caller — doors and stations never prompted in play)
    var leader_pos: Vector3 = Vector3.ZERO
    var leader_sheet: Dictionary = {}
    for a in sim.actors:
        if a.is_party() and a.is_leader_flag and not a.dead and not a.downed:
            leader_pos = a.position
            leader_sheet = a.stats
            break
    if interaction != null and leader_sheet.size() > 0:
        evs.append_array(interaction.discovery_sweep(sim, leader_pos,
            {"leader": leader_sheet}))
    return evs

func volume_event(sim, event_name: String, leader_position: Vector3) -> Array:
    if world == null:
        return []
    return world.volume_event(sim, self, event_name, leader_position, ChoiceMemory)

func dump() -> Dictionary:
    var d: Dictionary = {"inventory": inventory.dump(), "equipment": equipment.dump(),
            "interaction": interaction.dump(), "watches": watch_rules.dump(),
            "choice_memory": ChoiceMemory.dump()}
    if world != null:
        d["world"] = world.dump()
    if encounters != null:
        d["encounters"] = encounters.dump()
    if cutscenes != null:
        d["cutscene"] = cutscenes.dump()
    return d

func restore(state: Dictionary) -> void:
    inventory.restore(state.get("inventory", {}))
    equipment.restore(state.get("equipment", {}))
    interaction.restore(state.get("interaction", {}))
    watch_rules.restore(state.get("watches", {}))
    # the journal hook detaches during ChoiceMemory restore (rebuild writes
    # would duplicate what the log already contains — Ch13 §5's principle)
    var saved_hook: Callable = ChoiceMemory.sim_emit_hook
    ChoiceMemory.sim_emit_hook = Callable()
    ChoiceMemory.restore(state.get("choice_memory", {}))
    ChoiceMemory.sim_emit_hook = saved_hook
    if world != null:
        world.restore(state.get("world", {}), _sim_ref, self)
    if encounters != null:
        encounters.restore(state.get("encounters", {}))
    if cutscenes != null:
        cutscenes.restore(state.get("cutscene", {}))

func _cm_journal(scope: StringName, id: StringName, value: Variant) -> void:
    # the sim-log side of choice_flag_set (Ch5 §6: replay is a consumer)
    if _sim_ref != null:
        _sim_ref.events_emit("choice_flag_set",
            {"scope": String(scope), "id": String(id), "value": value})

var _sim_ref = null

func set_sim_ref(sim) -> void:
    _sim_ref = sim
