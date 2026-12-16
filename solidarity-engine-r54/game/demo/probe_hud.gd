extends Node

func _ready() -> void:
	var db = (load("res://autoload/data_db.gd") as GDScript).new()
	db._ready()
	var SimC2 = load("res://src/sim/sim.gd")
	var ActorC2 = load("res://src/sim/sim_actor.gd")
	var s2 = SimC2.new(9, db)
	var p2 = ActorC2.new()
	p2.id = &"actor.player"
	p2.faction = &"party"
	p2.is_leader_flag = true
	p2.init_vitality()
	s2.add_actor(p2)
	var w2 = ActorC2.new()
	w2.id = &"npc.witch"
	w2.faction = &"party"
	w2.init_vitality()
	s2.add_actor(w2)
	var bridge = s2.dialogue_bridge()
	var convo := {"id": "comp_witch_chat", "source": """
~ root
npc.witch: comp_witch_line
"""}
	var evs: Array = bridge.start_dialogue(s2, convo, &"npc.witch")
	print("PROBE dialogue_active=%s evs=%d" % [s2.dialogue_active, evs.size()])
	for e in evs:
		print("PROBE ev: %s %s" % [e.name, str(e.data).substr(0, 120)])
	# the container: open + what lands where
	var inv = load("res://src/sim/items/inventory_service.gd").new()
	inv.declare_container("test_box", {"fixed": [{"item": "item.medpac", "count": 1}]})
	var oevs: Array = inv.open_container("test_box", "party", s2)
	print("PROBE open evs=%d" % oevs.size())
	print("PROBE container_state=%s" % [inv.container_state("test_box")])
	print("PROBE records_of(test_box)=%s" % [inv.records_of("test_box")])
	print("PROBE party has medpac=%d" % inv.count_of("party", "item.medpac"))
	# transfer container -> party
	var tevs: Array = inv.transfer("test_box", "party", "item.medpac", 1, s2)
	print("PROBE transfer evs=%d party_medpac=%d records=%s" % [
		tevs.size(), inv.count_of("party", "item.medpac"), inv.records_of("test_box")])
	get_tree().quit()
