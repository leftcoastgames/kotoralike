# room_builder.gd — the playground's area geometry (engine-generated
# primitives per D-137; a HUMAN-facing host, not CI content). One area's
# visible room builds from the WORLD SERVICE's registered area data, so what
# you see is what the sim believes: containers, doors, stations and the
# crate-wall blockers render at their authored positions.
extends RefCounted

const TINTS := {"spire.bunk_room": Color(0.17, 0.16, 0.15),
		"spire.corridor": Color(0.12, 0.14, 0.2),
		"spire.armory": Color(0.18, 0.19, 0.22)}


static func clear(root: Node3D) -> void:
	for c in root.get_children():
		root.remove_child(c)
		c.queue_free()


static func build(root: Node3D, area_id: String, area_data: Dictionary) -> void:
	clear(root)
	root.add_child(_box(Vector3(12, 0.2, 12), Vector3(0, -0.1, 0),
		Color(TINTS.get(area_id, Color(0.16, 0.17, 0.2)))))
	for w in _walls():
		root.add_child(w)
	# r50: indoor rooms have CEILINGS (the user's KotOR note) — the camera
	# occlusion pass fades whatever sits between it and the party
	root.add_child(_box(Vector3(12.4, 0.3, 12.4), Vector3(0, 3.4, 0),
		Color(0.13, 0.14, 0.17)))
	for inst in area_data.get("instances", []):
		var node: Node3D = _instance_node(inst)
		if node != null:
			node.set_meta("interact_id", String(inst.get("id", "")))
			root.add_child(node)
	for b in area_data.get("nav_graph", {}).get("blockers", []):
		root.add_child(_blocker(b))
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.7, 0.4, 0)
	sun.light_energy = 1.1
	root.add_child(sun)
	# the occluder registry (r50): every rendered box's world AABB + its
	# material — the camera fade/pull-in reads this per frame
	var occ: Array = []
	_collect_occluders(root, occ)
	root.set_meta("occluders", occ)


static func _collect_occluders(node: Node, out: Array) -> void:
	for c in node.get_children():
		_collect_occluders(c, out)
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var local := mi.get_aabb()
		var xform := mi.global_transform
		var world_pos := xform.origin + local.position
		out.append({"node": mi, "aabb": AABB(world_pos, local.size),
			"mat": mi.material_override})


# the walkable bounds (the nav rooms, inset a hair) — the demo clamps move
# TARGETS here; the sim's nav pathing does the real routing around blockers
static func rooms_of(area_data: Dictionary) -> Array:
	var out: Array = []
	for r in area_data.get("nav_graph", {}).get("rooms", []):
		out.append({"center": r["center"], "size": r["size"]})
	if out.is_empty():
		out.append({"center": Vector3.ZERO, "size": Vector3(12, 4, 12)})
	return out


static func clamp_to_rooms(pos: Vector3, rooms: Array) -> Vector3:
	var best: Dictionary = rooms[0]
	var best_d: float = 1e12
	for r in rooms:
		var d: float = pos.distance_to(r["center"])
		if d < best_d:
			best_d = d
			best = r
	var half: Vector3 = best["size"] * 0.5 - Vector3(0.4, 0, 0.4)
	return Vector3(
		clampf(pos.x, best["center"].x - half.x, best["center"].x + half.x),
		pos.y,
		clampf(pos.z, best["center"].z - half.z, best["center"].z + half.z))


static func _box(size: Vector3, pos: Vector3, color: Color,
		emissive: Color = Color(0, 0, 0)) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	m.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if emissive != Color(0, 0, 0):
		mat.emission_enabled = true
		mat.emission = emissive
		mat.emission_energy_multiplier = 1.1
	m.material_override = mat
	m.position = pos
	return m


static func _walls() -> Array:
	var out: Array = []
	for wz in [-6.0, 6.0]:
		out.append(_box(Vector3(12.4, 3.2, 0.4), Vector3(0, 1.6, wz), Color(0.2, 0.21, 0.25)))
		out.append(_box(Vector3(0.4, 3.2, 12.4), Vector3(wz, 1.6, 0), Color(0.2, 0.21, 0.25)))
	return out


static func _instance_node(inst: Dictionary) -> Node3D:
	var pos: Vector3 = inst.get("position", Vector3.ZERO)
	match String(inst.get("kind", "")):
		"DOOR":
			# amber when open-able, red-striped when locked (the requirement
			# is the interact prompt's business — this is the world hint)
			var col := Color(0.75, 0.55, 0.2) if not inst.has("lock") else Color(0.75, 0.25, 0.15)
			return _box(Vector3(2.4, 3.0, 0.35), pos + Vector3(0, 1.5, 0),
				Color(0.1, 0.12, 0.16), col)
		"CONTAINER":
			return _box(Vector3(0.9, 1.8, 0.6), pos + Vector3(0, 0.9, 0), Color(0.3, 0.33, 0.4))
		"STATION":
			return _box(Vector3(1.2, 1.4, 0.8), pos + Vector3(0, 0.7, 0),
				Color(0.12, 0.2, 0.22), Color(0.2, 0.55, 0.5))
		"CREATURE":
			# the spawn pad — the creature itself is a capsule (sync_actors)
			return _box(Vector3(1.2, 0.05, 1.2), pos + Vector3(0, 0.03, 0),
				Color(0.35, 0.12, 0.12), Color(0.5, 0.15, 0.1))
		_:
			return null


static func _blocker(b: Dictionary) -> Node3D:
	# the crate wall: crates along the blocker segment (p1->p2 on the XZ plane)
	var p1: Vector3 = b["p1"]
	var p2: Vector3 = b["p2"]
	var root := Node3D.new()
	var span: float = p1.distance_to(p2)
	var n: int = maxi(1, int(span / 0.8))
	for i in range(n):
		var t := (float(i) + 0.5) / float(n)
		var pos := p1.lerp(p2, t) + Vector3(0, 0.6, 0)
		root.add_child(_box(Vector3(0.7, 1.2, 0.7), pos,
			Color(0.32, 0.27, 0.2) if i % 2 == 0 else Color(0.28, 0.24, 0.18)))
	return root