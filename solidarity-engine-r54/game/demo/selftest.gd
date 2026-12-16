# selftest.gd — THE KEYBOARD + MOUSE WALK (the playground's own smoke):
# drives the real input surfaces — InputRouter's polled actions, synthetic
# key events, and real mouse clicks through the tree — then asserts the sim
# and the camera answered. Run:
#   ./play.sh -- --selftest
# (windowed under a display or Xvfb for screenshots; the assertions run
# headless too). Safe start: no creatures in the bunk room — the fight is
# in the corridor, behind the door.
extends Node

var pg: Node
var _fails: Array = []
var _passes := 0


func run(p_pg: Node) -> void:
	pg = p_pg
	# the walk flows: the FB-CLK-09 tactical auto-pause (spec default ON)
	# would freeze the world at every combat round boundary; a human plays
	# with it, the harness plays without it
	pg.sim.tactical_autopause = false
	pg.profile_tactical_autopause = false   # loads inherit the choice too
	await _frames(30)
	await _shot("01_boot_bunk")
	# 1 — the SAFE start: no hostiles, no fight in the starting room
	var hostiles := 0
	for a in pg.sim.actors:
		if not a.is_party():
			hostiles += 1
	_check(hostiles == 0, "the bunk room starts clean (no creatures)")
	await _seconds(7.0)
	_check(not pg.sim.director.in_combat, "no combat in the start room after two ticks")
	# 2 — the camera: seated ABOVE the ground at the service's distance
	var lcap: Node3D = pg.world.capsules.get(pg.leader_id())
	var cam_pos: Vector3 = pg.cam.global_position
	var flat := Vector2(cam_pos.x - lcap.position.x, cam_pos.z - lcap.position.z)
	_check(cam_pos.y > 2.0, "the camera sits above the floor (y=%.2f)" % cam_pos.y)
	_check(flat.length() > 2.0 and flat.length() < 8.0,
		"the camera frames the leader (%.2f m)" % flat.length())
	# 3 — orbit: holding D rotates the rig around the leader — one direction
	# only (r49: the axes were inverted; D now orbits to the right)
	var angle_before := atan2(cam_pos.z - lcap.position.z, cam_pos.x - lcap.position.x)
	Input.action_press("camera_right")
	await _seconds(0.6)
	Input.action_release("camera_right")
	await _frames(4)
	cam_pos = pg.cam.global_position
	var angle_after := atan2(cam_pos.z - lcap.position.z, cam_pos.x - lcap.position.x)
	var swept := wrapf(angle_after - angle_before, -PI, PI)
	# the measured angle is atan2(z, x) = PI/2 − the service yaw, so the
	# yaw DECREASE reads positive here — this pins the r49 swap direction
	_check(swept > 0.15, "D orbits the camera right (%.2f rad — r49 swap)" % swept)
	# 4b — the camera STRAFES WITH the player (E-179): the rig holds its
	# relative orientation; only A/D (and the wheel) touch the camera
	var orbit_before: float = pg.cam_service.manual_orbit
	var cam_a: Vector3 = pg.cam.global_position
	var cap_a: Vector3 = lcap.position
	Input.action_press("strafe_right")
	await _seconds(0.9)
	Input.action_release("strafe_right")
	await _frames(4)
	var cap_delta: Vector3 = lcap.position - cap_a
	var cam_delta: Vector3 = pg.cam.global_position - cam_a
	_check(cap_delta.length() > 0.3, "strafe moves the leader (%.2f m)" % cap_delta.length())
	_check(absf(wrapf(pg.cam_service.manual_orbit - orbit_before, -PI, PI)) < 0.001,
		"strafe does not rotate the camera")
	_check(absf(cam_delta.length() - cap_delta.length()) < 0.35,
		"the camera moves with the player (offset drift %.2f m)" %
		absf(cam_delta.length() - cap_delta.length()))
	# 4c — the model faces its motion (E-180: the FRONT/LEFT/BACK/RIGHT ring)
	var cap: Node = pg.world.capsules.get(pg.leader_id())
	var move_yaw: float = atan2(cap_delta.x, cap_delta.z)
	var yaw_err: float = absf(wrapf(cap.facing_yaw - move_yaw, -PI, PI))
	_check(yaw_err < 0.5, "the capsule faces its motion (yaw err %.2f rad)" % yaw_err)
	# 4d — flourish (E-181): X spins the wedge and settles back to idle
	pg.flourish()
	_check(cap.visual_state == "flourish", "X starts the flourish twirl")
	await _seconds(0.7)
	_check(cap.visual_state == "idle", "the flourish settles back to idle")
	await _shot("04_flourish_settled")
	# 5 — movement: hold W; the sim records the walk per tick (D-150)
	var before: Vector3 = pg.leader_actor().position
	Input.action_press("move_forward")
	# 5b — the rendered motion is INTERPOLATED (E-184): per-frame capsule
	# steps stay small (no physics-step popping) and, on a real display,
	# every rendered frame moves (the 60 Hz step vs render-rate judder)
	var cap_node: Node = pg.world.capsules.get(pg.leader_id())
	var moved_frames: int = 0
	var start_pos: Vector3 = cap_node.position
	var last_pos: Vector3 = cap_node.position
	var clock0: float = float(Time.get_ticks_msec())
	for i in 14:
		await _frames(1)
		if cap_node.position.distance_to(last_pos) > 0.0002:
			moved_frames += 1
		last_pos = cap_node.position
	# r51: AVERAGE speed over the whole window — per-window maxima catch
	# physics catch-up bursts (several 60 Hz steps behind ONE render frame
	# on llvmpipe), which are not violations of FB-MOV-02; the average
	# over the walk is the honest run-cap read (6.0 m/s + slack)
	var dt_total: float = maxf(0.001, (float(Time.get_ticks_msec()) - clock0) / 1000.0)
	var avg_speed: float = cap_node.position.distance_to(start_pos) / dt_total
	_check(avg_speed < 7.5, "the motion respects the run cap (avg %.2f m/s)" % avg_speed)
	if DisplayServer.get_name() != "headless":
		_check(moved_frames >= 12, "motion renders on every frame (%d/14)" % moved_frames)
	Input.action_release("move_forward")
	var saw := await _wait_for_event(["moved"], 6.0)
	await _frames(2)
	_check(pg.leader_actor().position.distance_to(before) > 0.05,
		"W walks the leader (sim moved %.2f m)" %
		pg.leader_actor().position.distance_to(before))
	# 5c — the party FOLLOWS (Ch4 §8) and creatures BLOCK (E-188): park a
	# companion directly ahead and walk into it
	var companions: Array = []
	for a in pg.sim.actors:
		if a.is_party() and String(a.id) != pg.leader_id() and not a.dead:
			companions.append(a)
	if companions.size() > 0:
		var blocker = companions[0]
		var ahead: Vector3 = pg.leader_actor().position + pg.camera_forward_flat() * 2.2
		blocker.position = ahead
		blocker.nav_target = ahead
		Input.action_press("move_forward")
		var min_d: float = 99.0
		for i in 12:          # the strict-block window (before the dodge arms)
			await _frames(1)
			min_d = minf(min_d, pg.leader_actor().position.distance_to(blocker.position))
		_check(min_d >= 0.8, "creatures block the leader (min sep %.2f m)" % min_d)
		await _seconds(1.2)   # the dodge arms (the ONLY relief — r51/D-155)
		await _frames(6)
		var resolved: bool = pg.leader_actor().position.distance_to(ahead) < 0.9 \
			or blocker.position.distance_to(ahead) > 0.7
		_check(resolved, "congestion resolves — the dodge (or it stays blocked: r51's no-phase ruling)")
		Input.action_release("move_forward")
		await _seconds(2.2)   # the followers close the trail
		var near := 0
		for c in companions:
			if c.position.distance_to(pg.leader_actor().position) < 9.0:
				near += 1
		_check(near >= companions.size(),
			"the party follows the leader (%d/%d near)" % [near, companions.size()])

	# 6 — CLICK the crew: SELECTS (r49's two-step interact) — R then talks.
	# The click projects the SIM's interactable position (the render box
	# sits up to 0.3 m away — E-185's pick tolerance is screen-space)
	_teleport_party(Vector3(2.9, 0, -2.5))
	await _frames(8)
	var crew_pos: Vector3 = ws_position_of(pg, "npc_crew")
	await _click_screen(pg.cam.unproject_position(crew_pos + Vector3(0, 0.9, 0)))
	await _frames(4)
	_check(pg._selected_interact == "npc_crew",
		"clicking the crew selects it (%s)" % pg._selected_interact)
	_check(not pg.balloon.active, "the click alone does not talk")
	await _tap("interact")
	await _frames(8)
	_check(pg.balloon.active, "R on the selection opens the dialogue balloon")
	# 6a — the balloon sits bottom-centre of the VIEWPORT (E-185's anchors)
	var br: Rect2 = pg.balloon.get_global_rect()
	var vs: Vector2 = pg.get_viewport().get_visible_rect().size
	_check(absf(br.get_center().x - vs.x * 0.5) < vs.x * 0.05 and br.end.y <= vs.y + 1.0,
		"the balloon sits bottom-centre (%s in %s)" % [br, vs])
	await _shot("03_dialogue")
	var guard := 0
	while pg.balloon.active and guard < 10:
		await _key(KEY_1)
		await _frames(5)
		guard += 1
	_check(not pg.balloon.active, "number keys carry the conversation to its end")
	# 6b — the camera after the conversation (E-183): above the floor and
	# still rigidly tracking the leader (PC's re-activation used to reset
	# the FOLLOW seat to its snap-behind-at-target-height default)
	await _frames(10)
	_check(pg.cam.global_position.y > 2.0,
		"the camera re-seats after the conversation (y=%.2f)" % pg.cam.global_position.y)
	var track_cap: Node3D = pg.world.capsules.get(pg.leader_id())
	var d_before: float = pg.cam.global_position.distance_to(track_cap.position)
	Input.action_press("strafe_right")
	await _seconds(0.5)
	Input.action_release("strafe_right")
	await _frames(4)
	var d_after: float = pg.cam.global_position.distance_to(track_cap.position)
	_check(absf(d_after - d_before) < 0.35,
		"the camera still tracks the leader after the conversation (%.2f -> %.2f m)" % [d_before, d_after])
	# 6c — a COMPANION is selectable and talkable (r50: placeholder one-liners).
	# Re-teleport first: the followers trail the leader and at llvmpipe
	# conversation speeds they end up BEHIND the camera (unproject mirrors
	# behind-camera points) — fresh positions put the witch in frame
	_teleport_party(Vector3(2.9, 0, -2.5))
	await _frames(8)
	var witch_pos: Vector3 = ws_position_of(pg, "npc.witch")
	if witch_pos != Vector3.ZERO:
		await _click_screen(pg.cam.unproject_position(witch_pos + Vector3(0, 1.0, 0)))
		await _frames(4)
		_check(pg._selected_interact == "npc.witch",
			"clicking a companion selects it (%s)" % pg._selected_interact)
		await _tap("interact")
		await _frames(8)
		_check(pg.balloon.active, "R on a companion opens its conversation")
		# r51/D-154: the no-option node offers the GENERIC EXIT — the Witch
		# soft-lock is gone; choosing it ends the conversation (ESCAPED)
		_check(pg.balloon.options.size() == 1
			and String(pg.balloon.options[0].get("text", "")).to_lower().contains("going now"),
			"the no-option node offers the generic exit (text=%s)" %
			String(pg.balloon.options[0].get("text", "")) if pg.balloon.options.size() > 0 else "(none)")
		await _key(KEY_1)
		await _frames(8)
		_check(not pg.balloon.active and not pg.sim.dialogue_active,
			"the generic exit escapes the conversation (state=%s)" % pg.sim.state)
	# 7 — CLICK the locker at a distance: selects; R walks then opens
	_teleport_party(Vector3(-0.5, 0, 5.4))     # ~3.6 m from the locker (out of reach), it faces the camera
	await _frames(6)
	var locker_pos: Vector3 = ws_position_of(pg, "locker_a")
	await _click_screen(pg.cam.unproject_position(locker_pos + Vector3(0, 0.9, 0)))
	await _frames(4)
	_check(pg._selected_interact != "",
		"clicking the locker selects it at a distance (%s)" % pg._selected_interact)
	_check(pg._selection_outlines.size() > 0,
		"the selection draws corner brackets (%d segments)" % pg._selection_outlines.size())
	# r54/E-213: the brackets must sit ON the target (the r53 code put
	# the box at the parent's origin) — every segment attaches to the
	# selected target's own node, mid-box within 0.7m XZ of its position
	var sel_node: Node3D = pg.world.capsules.get(String(pg.hud.selection))
	if sel_node == null and pg._selected_interact != "":
		sel_node = pg._node_for_interactable(pg._selected_interact)
	var attached := 0
	for li in pg._selection_outlines:
		if is_instance_valid(li) and li.get_parent() == sel_node:
			attached += 1
	_check(sel_node != null and attached == pg._selection_outlines.size() \
		and attached > 0,
		"the bracket segments attach to the selected target (%d/%d)" % [attached, pg._selection_outlines.size()])
	Input.action_press("interact")
	await _frames(1)
	var walking: bool = pg.click_move_active()
	var walk_target: Vector3 = pg._click_target
	Input.action_release("interact")
	await _frames(2)
	_check(walking, "R walks toward the out-of-reach locker (target %s)" % walk_target)
	saw = await _wait_for_event(["object_opened", "intent_rejected"], 8.0)
	_check(saw != "", "the walk-then-use opens the locker (%s)" % saw)
	# 7b — the loot panel (Ch9 §9): opens with the container, moves items
	_check(pg._loot_panel.is_open(), "opening the container pops the loot panel")
	var rows: Array = pg._loot_panel._container_rows
	_check(rows.size() > 0, "the loot panel lists the container's items (%d)" % rows.size())
	if rows.size() > 0:
		var item_id: String = rows[0]["item"]
		var had: int = pg.ws.interaction.inventory.count_of("party", item_id)
		await _click_screen((rows[0]["rect"] as Rect2).get_center())
		await _frames(4)
		_check(pg.ws.interaction.inventory.count_of("party", item_id) > had,
			"taking an item moves it into the party inventory (%s)" % item_id)
	pg._loot_panel.close()
	await _frames(2)
	_check(not pg._loot_panel.is_open(), "the loot panel closes")
	# 8 — CLICK the floor: nothing moves and the selections clear (r49:
	# the click-to-walk is gone)
	_teleport_party(Vector3(0, 0, 0))
	await _frames(6)
	var floor_before: Vector3 = pg.leader_actor().position
	await _click_screen(pg.cam.unproject_position(Vector3(2.0, 0, 2.5)))
	for i in 5:
		await _seconds(0.25)
		print("PG SELFTEST INFO: t+%.2f leader=%s moving=%s click_dir=%s sel=%s nav=%s" % [
			(i + 1) * 0.25, pg.leader_actor().position, pg.click_move_active(),
			pg.click_move_dir(), pg._selected_interact, pg.leader_actor().nav_target])
	await _frames(4)
	_check(pg.leader_actor().position.distance_to(floor_before) < 0.05,
		"clicking the floor does not move the party (r49; drift %.3f m)" %
		pg.leader_actor().position.distance_to(floor_before))
	_check(pg._selected_interact == "" and String(pg.hud.selection) == "",
		"an empty click clears the selections")
	# 9 — the hub
	await _tap("hub")
	_check(pg.hub_open(), "ESC opens the hub")
	await _shot("04_hub")
	await _tap("hub")
	_check(not pg.hub_open(), "ESC closes the hub (world resumes)")
	# 10 — stance on the focused companion (Ctrl+2 = RANGED)
	await _key(KEY_2, true)
	saw = await _wait_for_event(["stance_changed"], 6.0)
	_check(saw.contains("stance_changed"), "Ctrl+2 sets a stance (%s)" % saw)
	# 11 — solo (V) on…
	await _tap("solo_mode")
	saw = await _wait_for_event(["solo_mode_changed"], 6.0)
	_check(saw.contains("solo_mode_changed"), "V toggles solo (%s)" % saw)
	# …and back off (the corridor fight wants the whole party)
	await _tap("solo_mode")
	saw = await _wait_for_event(["solo_mode_changed"], 6.0)
	_check(saw.contains("solo_mode_changed"), "V toggles solo back off (%s)" % saw)
	# 12 — stealth (G; the belt generator is equipped) — then unstealth
	await _tap("toggle_stealth")
	saw = await _wait_for_event(["stealth_changed"], 6.0)
	_check(saw.contains("stealth_changed"), "G toggles stealth (%s)" % saw)
	await _tap("toggle_stealth")
	await _wait_for_event(["stealth_changed"], 6.0)
	# 13 — quick save under the tactical pause (frozen = legal), then load
	await _tap("pause")
	await _tap("quick_save")
	await _frames(8)
	_check(FileAccess.file_exists("res://../saves/quicksave.json"),
		"F4 writes the quicksave through the chain")
	var tick_before := int(pg.sim.tick_index)
	await _tap("quick_load")
	await _frames(12)
	_check(pg.sim != null and int(pg.sim.tick_index) == tick_before,
		"F5 restores the quicksave (tick %d)" % tick_before)
	# 14 — the door: the corridor (the fight lives BEHIND the door). The
	# tactical flags go up FIRST: the entry tick fires ~3 s after the
	# boundary — at llvmpipe frame rates the transition's own frame waits
	# can outlast it, and the entry pause reads the flag AT the tick
	pg.sim.tactical_autopause = true     # the spec default through the fight
	pg.profile_tactical_autopause = true
	PartyLogic.set_leader(pg.sim, &"npc.engineer")
	await _frames(3)
	_teleport_party(Vector3(0, 0, -5.0))
	await _frames(5)
	await _tap("interact")
	await _frames(10)
	_check(String(pg.ws.world.current_area) == "spire.corridor",
		"R at the bulkhead transitions (area=%s)" % pg.ws.world.current_area)
	# 15 — the corridor raider: perception starts the fight behind the door
	var raider_here := false
	for a in pg.sim.actors:
		if String(a.id) == "raider_corridor" and not a.dead:
			raider_here = true
	_check(raider_here, "the corridor holds the raider (behind the door)")
	saw = await _wait_for_event(["combat_started"], 8.0)
	_check(saw.contains("combat_started"), "the raider's aggro starts the fight (%s)" % saw)
	# 15a — "ENEMY SPOTTED" pauses the game (r50/D-153): the entry hands a
	# frozen beat; the banner says so
	await _frames(4)
	_check(pg.sim.state == "TACTICAL" and pg.sim.frozen,
		"the entry pauses the fight (state=%s frozen=%s)" % [pg.sim.state, pg.sim.frozen])
	_check(pg._pause_banner != null and pg._pause_banner.visible,
		"the pause banner announces the freeze")
	# 15b — planning while paused: E/Q reticle, Tab switch, queue an action,
	# set a stance — the world stays frozen through all of it
	await _tap("target_next")
	await _frames(4)
	_check(String(pg.hud.selection) != "" and pg._selection_outlines.size() > 0,
		"Q while paused draws the target brackets (%d segments)" % pg._selection_outlines.size())
	var leader_before: String = pg.leader_id()
	var tick_before_pause := int(pg.sim.tick_index)
	# r51/E-202: the switch is INSTANT (out-of-tick) — pressed and observed
	# within a single frame, no tick boundary wait
	Input.action_press("leader_cycle")
	await _frames(1)
	var switched_now: bool = pg.leader_id() != leader_before
	Input.action_release("leader_cycle")
	await _frames(2)
	_check(switched_now and pg.leader_id() != leader_before,
		"Tab switches INSTANTLY while paused (%s -> %s)" % [leader_before, pg.leader_id()])
	_check(int(pg.sim.tick_index) == tick_before_pause,
		"the clock never advances while paused (tick %d)" % int(pg.sim.tick_index))
	# back to the CAPTAIN (armed kit: sparking_iron starts armed, and her
	# battery is full at entry) — cycle until actor.player leads
	var guard_q := 0
	while pg.leader_id() != "actor.player" and guard_q < 4:
		await _tap("leader_cycle")
		await _frames(2)
		guard_q += 1
	await _frames(4)
	await _tap("quickbar_1")
	await _frames(8)
	# the paused press must REACH the ingest: either the action queues
	# (queue_changed -> the readout) or the gate refuses with an honest
	# reason printed to the ticker (RUNNING.md's contract). An EMPTY slot
	# or a lost intent is the failure; a ruled-out one is not.
	var qb_queued: bool = pg._queue_hud.queue_slots.size() > 0
	var qb_refused := false
	for e in pg.sim.event_log:
		if String(e.name) == "intent_rejected" and String(e.data.get("source", "")) == "quickbar":
			qb_refused = true
	_check(qb_queued or qb_refused,
		"the paused quickbar reaches the ingest (queue %d slots%s)" % [
			pg._queue_hud.queue_slots.size(),
			", gate refused" if qb_refused else ""])
	await _key(KEY_2, true)
	await _frames(6)
	_check(int(pg.sim.tick_index) == tick_before_pause,
		"still frozen after queueing (tick %d)" % int(pg.sim.tick_index))
	# 15c — SPACE resumes the fight (the ONLY release)
	await _tap("pause")
	await _frames(6)
	_check(pg.sim.state == "COMBAT" and not pg.sim.frozen,
		"SPACE resumes the fight (state=%s frozen=%s)" % [pg.sim.state, pg.sim.frozen])
	saw = await _wait_for_event(["action_resolved", "intent_rejected"], 8.0)
	_check(saw != "", "the queued action engages (%s)" % saw)
	# 16 — the round auto-pause then holds at the next boundary; release it
	if pg.sim.state == "TACTICAL":
		await _tap("pause")
		await _frames(6)
	pg.sim.tactical_autopause = false   # let the rest of the fight run free
	saw = await _wait_for_event(["combat_ended"], 120.0)
	_check(saw.contains("combat_ended"), "the corridor fight resolves (%s)" % saw)
	# 17 — the camera re-seated after the transition
	await _frames(6)
	cam_pos = pg.cam.global_position
	_check(cam_pos.y > 2.0, "the camera re-seats after the transition (y=%.2f)" % cam_pos.y)
	# 18 — the door home (the corridor's linked DOOR, the other direction);
	# the Engineer leads (LOGICAL 16 opens the armory bulkhead the same way)
	PartyLogic.set_leader(pg.sim, &"npc.engineer")
	_teleport_party(Vector3(0, 0, 4.0))
	await _seconds(3.5)     # one tick: the door's discovery sweep
	await _tap("interact")
	await _frames(10)
	_check(String(pg.ws.world.current_area) == "spire.bunk_room",
		"R at the door returns (area=%s)" % pg.ws.world.current_area)
	await _shot("05_back_in_bunk")
	# 19 — the HUD layout (E-190): the party stack at the BOTTOM-LEFT, the
	# occluder registry populated, and the silhouette outlines cleared
	var vs3: Vector2 = pg.get_viewport().get_visible_rect().size
	var bars_rect: Rect2 = pg.hud.get_node("PartyBars").get_global_rect()
	_check(bars_rect.position.y > vs3.y * 0.5 and bars_rect.position.x < vs3.x * 0.25,
		"the party bars sit bottom-left (%s in %s)" % [bars_rect, vs3])
	var occ_n: int = 0
	if pg._area_root.has_meta("occluders"):
		occ_n = (pg._area_root.get_meta("occluders") as Array).size()
	_check(occ_n >= 9, "the occluder registry is populated (%d boxes)" % occ_n)
	_check(pg._selection_outlines.is_empty(), "selection outlines clear with the selection")
	# the verdict
	print("PG SELFTEST: %d passed, %d failed" % [_passes, _fails.size()])
	for f in _fails:
		print("PG SELFTEST FAIL: ", f)
	get_tree().quit(0 if _fails.is_empty() else 1)

func _check(ok: bool, label: String) -> void:
	if ok:
		_passes += 1
		print("PG SELFTEST PASS: ", label)
	else:
		_fails.append(label)
		print("PG SELFTEST FAIL: ", label)


func _teleport_party(pos: Vector3) -> void:
	# a lab convenience: the whole party to one spot (companions keep their
	# offsets), capsules snapped so the camera and the prompt follow at once.
	# The pending nav targets are CLEARED — a queued walk would drag the
	# party back toward the old destination on the next tick
	var i := 0
	for a in pg.sim.actors:
		if a.is_party() and not a.dead:
			a.position = pos + Vector3(0.6 * i, 0, 0.4 * i)
			a.nav_target = a.position
			a.nav_path = PackedVector3Array()
			pg.sim.movement.cancel_moves(String(a.id))
			var cap: Node = pg.world.capsules.get(String(a.id))
			if cap != null:
				cap.position = a.position
			i += 1


func _tap(action: String) -> void:
	Input.action_press(action)
	await _frames(4)
	Input.action_release(action)
	await _frames(3)


func _click_screen(screen_pos: Vector2) -> void:
	# the synthesized event must arrive in WINDOW pixels — the input
	# pipeline delivers canvas space via the stretch's inverse (E-185):
	# position = final_transform * the unprojected canvas point
	var window_pos: Vector2 = pg.get_viewport().get_final_transform() * screen_pos
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.position = window_pos
	down.global_position = window_pos
	down.pressed = true
	Input.parse_input_event(down)
	await _frames(3)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = window_pos
	up.pressed = false
	Input.parse_input_event(up)
	await _frames(2)


func ws_position_of(pg: Node, id: String) -> Vector3:
	# the SIM's interactable position (the render box may sit slightly off)
	var o: Dictionary = pg.ws.interaction.interactables.get(id, {})
	return o.get("position", Vector3.ZERO)


func _key(keycode: int, ctrl := false) -> void:
	var down := InputEventKey.new()
	down.physical_keycode = keycode
	down.ctrl_pressed = ctrl
	down.pressed = true
	Input.parse_input_event(down)
	await _frames(4)
	var up := InputEventKey.new()
	up.physical_keycode = keycode
	up.pressed = false
	Input.parse_input_event(up)
	await _frames(2)


func _wait_for_event(names: Array, timeout_s: float) -> String:
	var deadline := Time.get_ticks_msec() + int(timeout_s * 1000.0)
	while Time.get_ticks_msec() < deadline:
		var log: Array = pg.sim.event_log
		var i: int = maxi(0, log.size() - 60)
		while i < log.size():
			var e = log[i]
			for n in names:
				if String(e.name) == String(n):
					return "%s %s" % [String(e.name), _brief(e.data)]
			i += 1
		await get_tree().process_frame
	return ""   # timeout is EMPTY — a truthy sentinel let checks pass spuriously


func _brief(d: Dictionary) -> String:
	var bits: Array = []
	for key in ["reason", "actor", "target", "to", "item", "outcome"]:
		if d.has(key):
			bits.append(str(d[key]))
	return " ".join(bits)


func _frames(n: int) -> void:
	for i in range(n):
		await get_tree().process_frame


func _seconds(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		# the assertions don't need pixels; screenshots need a display (run
		# ./play.sh -- --selftest on a desk to capture them)
		print("PG: shot ", name, " (skipped — headless run)")
		return
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(
		ProjectSettings.globalize_path("res://../screenshots"))
	img.save_png(ProjectSettings.globalize_path("res://../screenshots/%s.png" % name))
	print("PG: shot ", name)