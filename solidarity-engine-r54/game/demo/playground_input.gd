# playground_input.gd — the human input host (Phase 23). Connects the
# InputRouter's signals to intents and routes raw keys by UI mode. It is a
# CHILD OF THE WORLD SCENE on purpose: its _process runs after the world's,
# so the leader's dead-reckon offset applies AFTER the capsule lerp and the
# tick-edge reset reads the settled frame. Zero sim writes: everything rides
# IntentBus or ws.route (INV-01).
extends Node

var pg: Node = null               # the playground (the composition root)
var _seen_tick: int = -1
var _was_moving := false


func bind(p_pg: Node) -> void:
	pg = p_pg
	InputRouter.pause_requested.connect(func(): pg.toggle_tactical_pause())
	InputRouter.hub_requested.connect(func(): pg.toggle_hub())
	InputRouter.map_requested.connect(func(): pg.toggle_map())
	InputRouter.selection_cycle.connect(func(d: int): pg.cycle_selection(d))
	InputRouter.quickbar_slot.connect(func(i: int): pg.press_quickbar(i))
	InputRouter.interact_requested.connect(func(): pg.press_interact())
	InputRouter.solo_requested.connect(func():
		if not pg.ui_blocks_world():
			IntentBus.emit({"kind": "toggle_solo", "source": "player"}))
	InputRouter.stealth_requested.connect(func():
		if not pg.ui_blocks_world():
			IntentBus.emit({"kind": "toggle_stealth",
				"actor": pg.leader_id(), "source": "player"}))
	InputRouter.disengage_requested.connect(func():
		if not pg.ui_blocks_world():
			IntentBus.emit({"kind": "untarget",
				"actor": pg.leader_id(), "source": "player"})
			pg.clear_selection())
	InputRouter.flourish_requested.connect(func(): pg.flourish())
	InputRouter.tooltips_requested.connect(func():
		pg.note("tooltips (T): not rendered in the playground yet"))
	InputRouter.quick_save_requested.connect(func(): pg.quick_save())
	InputRouter.quick_load_requested.connect(func(): pg.quick_load())


func _physics_process(delta: float) -> void:
	if pg.ui_blocks_world():
		return
	var sim = pg.sim
	if sim == null:
		return
	# r50/E-196: the pause tree owns movement too — a TACTICAL pause with
	# the sim still advancing physics steps made the party glide while the
	# world was "frozen" (the clock held, the legs didn't). Everything the
	# input host drives stops here; _was_moving resets so a held key
	# doesn't ghost-step on resume.
	if sim.frozen or sim.state == "TACTICAL" or sim.state == "MENU" \
			or sim.state == "DIALOG" or sim.state == "CUTSCENE":
		_was_moving = false
		return
	var leader = pg.leader_actor()
	if leader == null or leader.dead or leader.downed:
		return
	# LIVE MOVEMENT (E-178): advance one physics step per frame — the sim's
	# position is continuous, exactly what you see; the tick only snapshots
	if sim.movement.live:
		sim.movement.advance_steps(sim, 1)
	# the movement direction: keys (camera-relative, FB-INP-01) or a live
	# click-walk — BOTH stamp the same move port (D-150's movement edge)
	var keys: Vector2 = InputRouter.move_vector()
	var dir := Vector3.ZERO
	var walk: bool = Input.is_key_pressed(KEY_SHIFT)   # SHIFT walks (r47: run is the default)
	var moving := false
	if keys != Vector2.ZERO:
		pg.cancel_click()          # keys own the movement again
		var fwd: Vector3 = pg.camera_forward_flat()
		var right: Vector3 = fwd.cross(Vector3.UP)
		dir = fwd * -keys.y + right * keys.x
		moving = true
	elif pg.click_move_active():
		dir = pg.click_move_dir()
	if dir.length_squared() >= 0.0001:
		dir = dir.normalized()
		# a SHORT horizon: the actor stops within a step of release (the
		# old 100 m lookahead made the sim walk on after the key went up)
		var target: Vector3 = pg.clamp_to_area(leader.position + dir * 0.5)
		sim.move_input(String(leader.id), target, "walk" if walk else "run")
	elif _was_moving:
		# released: hold position — arrival is immediate at this step
		sim.move_input(String(leader.id), leader.position, "walk")
	_was_moving = moving
	# the approach's arrival poll (r49: click_arrived had NO caller — the
	# walk-then-use never completed; the leader stalled at the approach
	# point with the selection armed forever)
	pg.click_arrived(leader.position)

func _process(delta: float) -> void:
	var sim = pg.sim
	if sim == null:
		return
	# camera pan (A/D — FB-INP-02; r48: the user ruled the axes were
	# inverted — D now orbits the world to the right, A to the left)
	if not pg.ui_blocks_world():
		if Input.is_action_pressed("camera_left"):
			pg.orbit(1.8 * delta)
		if Input.is_action_pressed("camera_right"):
			pg.orbit(-1.8 * delta)
	# the tick edge: the ticker + the queue readout + the camera feed
	if int(sim.tick_index) != _seen_tick:
		_seen_tick = int(sim.tick_index)
		pg.on_tick_advanced(sim.tick_events)
	# the balloon's reading pacing (FB-DLG-02 — presentation-side)
	if pg.balloon != null:
		pg.balloon.tick(delta)
		pg.balloon.visible = pg.balloon.active


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		# the wheel zoom is GONE (r48 user ruling: remove the zoom
		# capability); the left click selects
		if event.button_index == MOUSE_BUTTON_LEFT:
			pg.click_at(event.position)
			get_viewport().set_input_as_handled()
		return
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var k: int = int(event.physical_keycode)
	# r50/E-194: ESC is the ROUTER's (the polled hub action fired
	# toggle_hub; this handler fired it a second time in the same frame —
	# open then instantly close: the hub "couldn't be backed out of".
	# The router owns ESC; the arrows below are hub-convenience keys the
	# router's closed map doesn't carry.
	if pg.hub_open():
		if k == KEY_LEFT:
			pg.hub_tab(-1)
		elif k == KEY_RIGHT:
			pg.hub_tab(1)
		get_viewport().set_input_as_handled()
		return
	if pg.balloon != null and pg.balloon.active:
		# the balloon owns the number keys, arrows and confirm (FB-DLG-03)
		if k >= KEY_1 and k <= KEY_9:
			pg.feed_events(pg.balloon.select(k - KEY_1 + 1))
		elif k == KEY_UP:
			pg.balloon.move_selection(-1)
		elif k == KEY_DOWN:
			pg.balloon.move_selection(1)
		elif k == KEY_SPACE or k == KEY_ENTER or k == KEY_R:
			pg.feed_events(pg.balloon.confirm())
		get_viewport().set_input_as_handled()
		return
	# world-mode raw keys the router's closed map doesn't carry (demo
	# affordances; the spec bindings all ride InputRouter's actions).
	# r51/E-203: command focus moved C -> K — C is STRAFE in the FB-INP
	# map (Z/C), and the old binding fired focus on every strafe tick
	if k == KEY_K:
		pg.cycle_command_focus()
	elif event.ctrl_pressed and k >= KEY_1 and k <= KEY_4:
		pg.set_stance_on_focus(k - KEY_1)
