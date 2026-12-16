extends Node
# probe53: Q cycles objects; brackets are corners not a filled silhouette;
# the overhead menu appears above the selected enemy.
var pg: Node
func _ready() -> void:
	pg = get_tree().root.get_node("Playground")
	_run()
func _run() -> void:
	await _f(30)
	print("P0 area=", pg.ws.world.current_area)
	# --- P1: the cycle covers the room's objects ---
	var objects: Array = pg._object_ids()
	print("P1 object ids=", objects)
	# Q until an OBJECT is selected (skip actor hits)
	var guard := 0
	while String(pg.hud.selection) == "" or pg._actor_by_id(String(pg.hud.selection)) != null:
		pg.cycle_selection(1)
		await _f(1)
		guard += 1
		if guard > 20: break
	var obj_sel: String = String(pg.hud.selection)
	var is_obj: bool = pg._actor_by_id(obj_sel) == null and obj_sel != ""
	print("P1 landed='", obj_sel, "' frame='", pg._target_frame.target_display,
		"' brackets-tracked=", pg._brackets._has_box)
	print("P1 ", "PASS" if is_obj and pg._target_frame.target_display != "" else "FAIL")
	await _shot("p1_object_q")
	# --- P2: walk to the corridor and enter combat ---
	pg.select_object("bulkhead_to_corridor")
	pg.press_interact()
	var g2 := 0
	while pg.ws.world.current_area != "spire.corridor" and g2 < 2400:
		await _f(1); g2 += 1
	var dl := Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < dl and not pg.sim.director.in_combat:
		await _f(1)
	print("P2 area=", pg.ws.world.current_area, " combat=", pg.sim.director.in_combat)
	# --- P3: Q onto the raider; the overhead menu must track it ---
	guard = 0
	while String(pg.hud.selection) == "" or pg._actor_by_id(String(pg.hud.selection)) == null \
			or pg._actor_by_id(String(pg.hud.selection)).is_party():
		pg.cycle_selection(1)
		await _f(1)
		guard += 1
		if guard > 20: break
	print("P3 sel='", pg.hud.selection, "' overhead tracked=", pg._overhead._sel_id != "",
		" frame='", pg._target_frame.target_display, "'")
	print("P3 ", "PASS" if String(pg.hud.selection) != "" and pg._overhead._sel_id == String(pg.hud.selection) else "FAIL")
	await _f(5)
	await _shot("p3_overhead")
	get_tree().quit(0)
func _shot(name: String) -> void:
	var img := pg.get_viewport().get_texture().get_image()
	img.save_png("res://screenshots/%s.png" % name)
	print("SHOT ", name)
func _f(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame
