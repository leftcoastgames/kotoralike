extends Node
var pg: Node
func _ready() -> void:
	pg = get_tree().root.get_node("Playground")
	await _f(30)
	print("E0 party at ", pg.leader_actor().position)
	pg.select_object("bulkhead_to_corridor")
	pg.press_interact()
	var g := 0
	while pg.ws.world.current_area != "spire.corridor" and g < 2400:
		await _f(1); g += 1
	await _f(10)
	print("E1 after door: leader at ", pg.leader_actor().position,
		" (entry_from_bunk mark is (0,0,4.5))")

	var ok := absf(pg.leader_actor().position.z - 4.5) < 0.6 and absf(pg.leader_actor().position.x) < 0.6
	print("E1 ", "PASS" if ok else "FAIL", " — the party lands at the linked entry mark")
	get_tree().quit(0 if ok else 1)
func _f(n: int) -> void:
	for i in range(n): await get_tree().process_frame
