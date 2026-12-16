# playground.gd — THE HUMAN-RUNNABLE PLAYGROUND (Phase 23). One scene that
# boots the REAL engine (sim, world services, HUD, dialogue balloon, Phantom
# Camera rig, Esc hub, save chain) into the three Spire areas and wires the
# FB-INP key map to it. The sim stays untouched and authoritative: keys emit
# intents or route through the world services; the presentation reads events
# (INV-01). Run it with play.sh (or: godot --path game), or with
# `-- --selftest` for the scripted keyboard walk.
extends Node3D

const WorldScene := preload("res://src/presentation/world_scene.gd")
const HudRoot := preload("res://src/presentation/hud/hud_root.gd")
const PartyBars := preload("res://src/presentation/hud/party_bars.gd")
const TargetFrame := preload("res://src/presentation/hud/target_frame.gd")
const QueueHud := preload("res://src/presentation/hud/action_queue_hud.gd")
const CombatLog := preload("res://src/presentation/hud/combat_log.gd")
const FloatingText := preload("res://src/presentation/hud/floating_text.gd")
const QuickbarService := preload("res://src/presentation/hud/quickbar_service.gd")
const Balloon := preload("res://src/presentation/dialogue/dialogue_balloon.gd")
const TLKStore := preload("res://src/presentation/tlk_store.gd")
const CamService := preload("res://src/presentation/camera/camera_service.gd")
const CamHost := preload("res://src/presentation/camera/camera_host.gd")
const EscHub := preload("res://src/presentation/menus/esc_hub.gd")
const HubTabs := preload("res://src/presentation/menus/hub_tabs.gd")
const MapService := preload("res://src/presentation/hud/map_service.gd")
const JournalService := preload("res://src/presentation/hud/journal_service.gd")
const SettingsProfile := preload("res://src/presentation/menus/settings_profile.gd")
const WS := preload("res://src/sim/world_services.gd")
const Deck := preload("res://src/data/spire_deck.gd")
const Mutiny := preload("res://src/data/conv_mutiny_cold_open.gd")
const CapsuleActor := preload("res://src/presentation/anim_bridge/capsule_actor.gd")
const Widgets := preload("res://demo/demo_widgets.gd")
const RoomBuilder := preload("res://demo/room_builder.gd")
const InputHost := preload("res://demo/playground_input.gd")

const QUICK_PATH := "res://../saves/quicksave.json"
const STANCE_NAMES := ["MELEE", "RANGED", "GRENADIER", "SUPPORT"]
# r49 feel ruling (user: "the camera is too high"): the reference style's
# 0.55 rad + 2.2 m sat the rig ~4.5 m up; these sit ~2.4 m up, ~4.3 m back
const DEMO_CAMERA_STYLES := {
	"style.bunk_indoor": {"distance": 4.5, "pitch": 0.32, "height": 1.0, "viewangle": 0.0},
	"style.corridor_tight": {"distance": 3.6, "pitch": 0.36, "height": 0.9, "viewangle": 0.0},
	"style.armory_wide": {"distance": 5.4, "pitch": 0.30, "height": 1.2, "viewangle": 0.2},
}
# r50 companion placeholder chats (single lines; Ch5 content replaces them)
const CONVO_WITCH := {"id": "comp_witch_chat", "source": """
~ root
npc.witch: comp_witch_line
"""}
const CONVO_ENGINEER := {"id": "comp_engineer_chat", "source": """
~ root
npc.engineer: comp_engineer_line
"""}
const LEGEND := [
	"MOVE  W/S forward-back · Z/C strafe (SHIFT walks)",
	"CAMERA  A/D orbit",
	"TARGET  Q / E cycle (reticle + frame)   PAUSE  Space",
	"WHILE PAUSED  Tab switch · 1-7 queue · Ctrl+1-4 stance",
	"QUICKBAR  1-7 (items use a safe demo route)",
	"INTERACT / TALK  R (click selects, R walks+uses)",
	"LEADER  Tab    SOLO  V    STEALTH  G    DISENGAGE  F",
	"STANCES  click a party bar · K focus · Ctrl+1-4",
	"HUB  Esc (left/right switch tabs)   MAP  M",
	"SAVE / LOAD  F4 / F5     X flourish · T n/a",
]

var sim: Sim
var db: Node
var ws: RefCounted
var world: Node3D
var hud: CanvasLayer
var balloon: Control
var cam_service: RefCounted
var cam_host: Node
var cam: Camera3D
var sm: RefCounted                    # the pause-tree state machine
var map_svc: RefCounted
var profile: RefCounted
var input_host: Node
var profile_tactical_autopause := true   # the FB-CLK-09 choice (survives loads)

var _area_root: Node3D
var _legend: Control
var _ticker: Control
var _prompt: Control
var _qbar: Control
var _map_overlay: Control
var _queue_hud: Control
var _target_frame: Control
var _bars_hud: Control = null           # r54/D-164: the party bars (portrait click-to-target)
var _brackets: Control = null        # r53/D-159: screen-space corner brackets
var _overhead: Control = null       # r53/D-160: the actions menu above the selected hostile
var _minimap: Control = null          # r54/D-163: the corner minimap
var _hub: Control
var _command_focus := 0
var _click_target: Vector3 = Vector3.ZERO
var _click_interact := ""
var _click_moving := false
var _selected_interact := ""          # the click-selected interactable (r49: click = select, R = walk+use)
var _selection_outlines: Array = []   # the live bracket segments (r54: children of the target)
var _outline_mat: StandardMaterial3D = null
var _occ_alpha: Dictionary = {}       # occluder node -> current fade alpha (r50)
var _pull_cur := 1.0                  # the pull-in fraction (r50)
var _loot_panel: Control = null
var _dialog_cam_on := false
var _letterbox_ctrl: Control
var tlk: RefCounted = null      # r51: the TLK store (display names, prompts)
var _map_open := false
var _pause_banner: Control = null
var _selftest := false


func _ready() -> void:
	_selftest = OS.get_cmdline_user_args().has("--selftest")
	_compose(true)
	if _selftest:
		var st: Node = preload("res://demo/selftest.gd").new()
		st.name = "Selftest"
		add_child(st)
		st.run(self)
	elif OS.get_cmdline_user_args().has("--probe54"):
		var p54: Node = preload("res://demo/probe54.gd").new()
		p54.name = "Probe54"
		add_child(p54)
	elif OS.get_cmdline_user_args().has("--probe-entry"):
		var pe: Node = preload("res://demo/entry_probe.gd").new()
		pe.name = "EntryProbe"
		add_child(pe)
	elif OS.get_cmdline_user_args().has("--probe53"):
		var pr: Node = preload("res://demo/probe53.gd").new()
		pr.name = "Probe53"
		add_child(pr)

# ---------------------------------------------------------------- composition
func _compose(fresh: bool, payload: Dictionary = {}, saved_area: String = "",
		saved_entry: String = "") -> void:
	for c in get_children():
		if c.name == "Selftest":
			continue          # the keyboard walk outlives a reload (F5)
		remove_child(c)
		c.queue_free()
	var db_script: GDScript = load("res://autoload/data_db.gd")
	db = db_script.new()
	db._ready()
	sim = Sim.new(20261125, db)
	sim.movement.live = true          # the real-time movement mode (E-178):
	                                  # one physics step per frame from the
	                                  # input host; the tick only snapshots
	ws = WS.new()
	ws.bind(sim, db)
	# the PLAYGROUND's area variants (demo content; the engine's spire_deck
	# data is untouched — tests and the ratchet read it as authored): the
	# bunk room is the SAFE start (no creatures — exploration and the crew
	# live here), and the raider waits in the corridor behind the door (the
	# armory's elite stays behind the locked bulkhead). Hostiles are
	# area-local and perception is LOS-gated, so nothing aggroes through a
	# door (D-151's walled-pair rule).
	var bunk: Dictionary = ws.world.areas["spire.bunk_room"].duplicate(true)
	var kept: Array = []
	for inst in bunk.get("instances", []):
		if String(inst.get("kind", "")) != "CREATURE":
			kept.append(inst)
	bunk["instances"] = kept
	ws.world.areas["spire.bunk_room"] = bunk
	var corridor: Dictionary = ws.world.areas["spire.corridor"].duplicate(true)
	corridor["instances"] = corridor.get("instances", []) + [{
		"id": "raider_corridor", "kind": "CREATURE",
		"ref_id": "cre.boarder_raider", "position": Vector3(0, 0, -3.6),
		"spawn_flags": {"faction": "hostile"}, "heartbeat_cadence": 3}]
	ws.world.areas["spire.corridor"] = corridor
	# the demo's talkable crew — a REAL NPC interactable in the START room,
	# so R/click routes through the one interaction grammar (the bridge owns
	# the conversation). Plain sight: discovered without a sweep
	ws.interaction.declare({"id": "npc_crew", "kind": "NPC",
		"prompt_key": "prompt_open", "position": Vector3(3.2, 0, -2.8),
		"convo": Mutiny.CONVO, "npc_id": "npc.crew"})
	ws.interaction.discovered["npc_crew"] = true
	# r50: the COMPANIONS are talkable too — their interactables track their
	# live positions every frame (placeholder one-line chats; Ch5 content
	# replaces them)
	for cid in ["npc.witch", "npc.engineer"]:
		# r50/E-200: party_member marks the companions' chat spots — the
		# R-prompt NEVER auto-picks them (the leader standing on a companion
		# used to open a self-conversation and freeze the world DIALOG); the
		# two-step click-select still talks to them on purpose (6c's flow)
		ws.interaction.declare({"id": cid, "kind": "NPC",
			"prompt_key": "prompt_open", "position": Vector3.ZERO,
			"convo": (CONVO_WITCH if cid == "npc.witch" else CONVO_ENGINEER),
			"npc_id": cid, "party_member": true})
		ws.interaction.discovered[cid] = true
	if fresh:
		_build_party()
		_outfit_party()
	else:
		# the restored diff lands BEFORE the transition spawns (killed
		# creatures stay dead); the sheets land after it (AC-9.1's order)
		ws.restore(payload.get("world_services", {}))
	hud = HudRoot.new()
	hud.name = "HUD"
	add_child(hud)
	hud.journal = JournalService.new()
	map_svc = MapService.new()
	profile = SettingsProfile.new()
	# FB-CLK-09's default rides this member (the profile's field in a real
	# frontend): the sim reads the flag and loads inherit the choice
	sim.tactical_autopause = profile_tactical_autopause
	_hud_widgets()
	world = WorldScene.new()
	add_child(world)
	world.bind_sim(sim, hud)
	_wire_quickbar()
	cam_service = CamService.new()
	cam_service.orbit_ease_back = false   # E-179: the orbit persists until the player orbits again
	# the PhantomCamera manager is an AUTOLOAD (project.godot — PC's own
	# ship mode): it exists at /root from boot, so every PCam that enters
	# the tree registers through its node_added hook and the host binds
	# (r44/E-175: the manager landing late was the floor camera's root cause)
	cam_host = CamHost.new(cam_service)
	add_child(cam_host)
	cam_host.setup()
	cam = cam_host.camera
	var overlay := CanvasLayer.new()
	overlay.layer = 6
	overlay.name = "Overlay"
	add_child(overlay)
	_overlays(overlay)
	# the dialogue balloon (D-62): ONE instance, opened by interactions; the
	# reading pacing auto-confirms through the room hook (never the sim)
	balloon = Balloon.new(TLKStore.new())
	balloon.name = "DialogueBalloon"
	# bottom-centre of the VIEWPORT by anchors (E-185): the 1600x400 design
	# box, 40 px off the bottom — independent of the window size (the old
	# fixed pixels only fitted a 1920x1080 canvas)
	balloon.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	balloon.grow_horizontal = Control.GROW_DIRECTION_BOTH
	balloon.grow_vertical = Control.GROW_DIRECTION_BEGIN
	balloon.offset_left = -800.0
	balloon.offset_right = 800.0
	balloon.offset_top = -440.0
	balloon.offset_bottom = -40.0
	balloon.mouse_filter = Control.MOUSE_FILTER_IGNORE   # keyboard-driven
	overlay.add_child(balloon)
	balloon.visible = false
	balloon.on_line_expired = func(): _balloon_confirm()
	var hub_layer := CanvasLayer.new()
	hub_layer.layer = 10
	hub_layer.name = "HubLayer"
	add_child(hub_layer)
	_hub = EscHub.new()
	_hub.name = "EscHub"
	hub_layer.add_child(_hub)
	_hub.tabs = HubTabs.new(sim, map_svc, profile, hud.journal)
	_hub.visible = false
	sm = preload("res://src/sim/state_machine.gd").new()
	input_host = InputHost.new()
	world.add_child(input_host)
	input_host.bind(self)
	_enter_area(saved_area if saved_area != "" else "spire.bunk_room",
		saved_entry, not fresh)
	if not payload.is_empty():
		sim.restore(payload)
		# the capsules were built at spawn positions — re-seat at the
		# restored sheet positions (the party actor OBJECTS are new)
		for id in world.capsules:
			world.capsules[id].queue_free()
		world.capsules.clear()
	world.sync_actors()
	_seed_selection()


func _build_party() -> void:
	var player := SimActor.new()
	player.id = &"actor.player"
	player.display = "The Captain"
	player.faction = &"party"
	player.is_leader_flag = true
	player.stats = {"PHYSICAL": 14, "SPATIAL": 12, "INTRAPERSONAL": 10,
		"INTERPERSONAL": 12, "LOGICAL": 13, "NATURAL": 16,
		"MUSICAL": 10, "LINGUISTIC": 10}
	player.learned = []
	player.weapon_id = &"item.torchsword"
	player.init_vitality()
	sim.add_actor(player)
	Progression.grant_starting_abilities(sim, player, [
		"ability.sparking_iron", "ability.bulkhead_cut",
		"ability.scientist_t3_x_soldier", "ability.reignition"])
	PartyLogic.companion_join(sim, &"npc.witch")
	PartyLogic.companion_join(sim, &"npc.engineer")
	for pair in [["npc.witch", "The Witch"], ["npc.engineer", "The Engineer"]]:
		var a := _actor_by_id(String(pair[0]))
		if a != null:
			a.display = String(pair[1])


func _outfit_party() -> void:
	# quiet boot-time intents (the valve, not sheet edits): gear arrives
	# through acquire -> equip, and the composition injects the equipment
	# service onto the actors (the stealth gate reads the ACTOR's
	# equipment reference — the tests' own pattern)
	ws.inventory.acquire("party", "item.torchsword", 1, "demo", sim)
	ws.inventory.acquire("party", "item.stealth_field_generator", 1, "demo", sim)
	ws.inventory.acquire("party", "item.plating_vest", 1, "demo", sim)
	ws.inventory.acquire("party", "item.medpac", 3, "demo", sim)
	ws.inventory.acquire("party", "item.frag_grenade", 2, "demo", sim)
	ws.route(sim, {"kind": "equip", "actor": "actor.player",
		"item": "item.torchsword", "slot": "right_weapon"})
	ws.route(sim, {"kind": "equip", "actor": "actor.player",
		"item": "item.stealth_field_generator", "slot": "belt"})
	ws.route(sim, {"kind": "equip", "actor": "actor.player",
		"item": "item.plating_vest", "slot": "body"})
	ws.route(sim, {"kind": "equip", "actor": "npc.engineer",
		"item": "item.torchsword", "slot": "right_weapon"})
	for a in sim.actors:
		if a.is_party():
			a.equipment = ws.equipment


func _wire_quickbar() -> void:
	hud.quickbar = QuickbarService.new()
	hud.quickbar.set_active("actor.player")
	var kit := [["actor.player", 0, "ability", "ability.sparking_iron"],
		["actor.player", 1, "ability", "ability.scientist_t3_x_soldier"],
		["actor.player", 2, "ability", "ability.bulkhead_cut"],
		["actor.player", 3, "ability", "ability.reignition"],
		["actor.player", 4, "item", "item.medpac"],
		["actor.player", 5, "item", "item.frag_grenade"],
		["npc.witch", 0, "ability", "ability.overload_sheath"],
		["npc.engineer", 0, "ability", "ability.sparking_iron"]]
	for k in kit:
		hud.quickbar.assign(k[0], k[1], {"kind": k[2], "id": k[3]})

func _enter_area(area_id: String, entry_point: String = "", restore: bool = false,
		sim_done: bool = false) -> void:
	# r53/E-212: cancel any live approach BEFORE the swap — the click-walk's
	# nav target is in the OLD area's coords and kept walking the party to a
	# phantom door after the transition (the r50 entry-placement item: the
	# party landed at the linked entry mark, then drifted to (0,0,-2.7)).
	# sim_done: the ROUTE already ran the transition (the door consumer);
	# this call only rebuilds the presentation — the old code re-entered
	# with entry_point="" and re-placed the party at a fallback entry.
	cancel_click()
	for a in sim.actors:
		if a.is_party():
			a.nav_target = null
			a.nav_path = null
			# r53/E-212: invalidate the queued move STAMPS too — the walk's
			# last frames stamped targets in the OLD area's coords and the
			# live steps kept applying them after the swap (the r49 drift,
			# resurfacing across a boundary; the party landed at the entry
			# mark then walked to a phantom door)
			sim.movement.cancel_moves(String(a.id))
	if not sim_done:
		var evs: Array = ws.world.transition_to(sim, ws, area_id, entry_point, restore)
		feed_events(evs, true)
	clear_interactable_selection()
	clear_selection()
	if _area_root == null or not is_instance_valid(_area_root) \
			or _area_root.get_parent() == null:
		_area_root = Node3D.new()
		_area_root.name = "AreaRoot"
		add_child(_area_root)
	RoomBuilder.build(_area_root, area_id, ws.world.areas[area_id])
	cam_service.apply_area_style(DEMO_CAMERA_STYLES.get(ws.world.current_area_style_ref(),
	Deck.CAMERA_STYLES[ws.world.current_area_style_ref()]))
	# the crew prop renders only in the bunk room (its interactable is
	# demo-declared; the world's own instances render from the area data)
	if area_id == "spire.bunk_room":
		var crew: Node3D = CapsuleActor.new()
		crew.setup("npc.crew", "Crew (talk)", Vector3(3.2, 0, -2.8), false)
		# r53/D-158: tag the prop with its interactable id — Q's object
		# path and the click's pick both resolve the node through the
		# same meta the room builder gives authored instances
		crew.set_meta("interact_id", "npc_crew")
		_area_root.add_child(crew)
	# r54/D-163: VISITED-ONLY fog is honest now — the OLD code marked
	# every room of the area visited on entry, so the minimap (and the
	# full map) showed the whole area at once. The party marks the room
	# it actually STANDS IN, per frame; the fog keeps the rest hidden
	# until the party walks there (AC-9.7: unexplored rooms never render)
	_tick_map_feed()


const SelectionBrackets = preload("res://src/presentation/hud/selection_brackets.gd")


func _hud_widgets() -> void:
	var bars := _bars()
	_bars_hud = bars
	var frame := _frame()
	var queue := _queue()
	var log_w := _log()
	var float_w := _float()
	for w in [bars, frame, queue, log_w, float_w]:
		if w.name != "FloatingText":
			w.hud = hud
		w.mouse_filter = Control.MOUSE_FILTER_IGNORE   # draw-only: the
		hud.add_child(w)                               # world gets the clicks
	_target_frame = frame
	_queue_hud = queue
	# r53/D-159/D-160: the HUD-side pair that rides the selection — the
	# screen-space brackets (off-screen edge clamp) and the overhead
	# actions menu over the selected hostile (Ch9 §6, never shipped)
	_brackets = preload("res://src/presentation/hud/selection_brackets.gd").new()
	_brackets.name = "SelectionBrackets"
	_brackets.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_brackets.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.add_child(_brackets)
	_overhead = preload("res://src/presentation/hud/overhead_menu.gd").new()
	_overhead.name = "OverheadMenu"
	_overhead.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overhead.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.add_child(_overhead)
	# r54/D-163: the corner minimap (Ch9 §7/AC-9.7 — spec'd from day
	# one; only the full overlay ever shipped). ONE datasource with the
	# full map (map_service.snapshot): north-up, visited-only fog,
	# perceived-only hostile dots
	_minimap = preload("res://src/presentation/hud/minimap_hud.gd").new()
	_minimap.name = "Minimap"
	_minimap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_minimap.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.add_child(_minimap)


func _bars() -> Control:
	var w := PartyBars.new()
	w.name = "PartyBars"
	w.size = Vector2(300, 260)
	# E-190: the user's KotOR layout ruling — the party stack lives at the
	# BOTTOM-LEFT (M-04/FB-UI-01's placement settled by ruling)
	w.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	return w


func _frame() -> Control:
	var w := TargetFrame.new()
	w.name = "TargetFrame"
	w.set_anchors_preset(Control.PRESET_FULL_RECT)
	return w


func _queue() -> Control:
	var w := QueueHud.new()
	w.name = "QueueHud"
	# E-190: bottom-centre, ABOVE the quickbar — the controlled member's
	# queue only (the user's ruling)
	w.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return w


func _log() -> Control:
	var w := CombatLog.new()
	w.name = "CombatLog"
	w.set_anchors_preset(Control.PRESET_FULL_RECT)
	w.size = Vector2(1920, 1080)
	return w


func _float() -> Control:
	var w := FloatingText.new()
	w.name = "FloatingText"
	w.set_anchors_preset(Control.PRESET_FULL_RECT)
	return w


func _overlays(overlay: CanvasLayer) -> void:
	for w in [_legend_widget(), _ticker_widget(), _prompt_widget(),
			_qbar_widget(), _map_overlay_widget(), _letterbox_widget(),
			_pause_banner_widget()]:
		# FULL_RECT by anchors (E-185): follow the viewport under the
		# canvas_items stretch — no fixed 1920x1080 assumption
		w.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		w.mouse_filter = Control.MOUSE_FILTER_IGNORE   # draw-only overlays
		overlay.add_child(w)
	_legend = overlay.get_child(overlay.get_child_count() - 7)
	_ticker = overlay.get_child(overlay.get_child_count() - 6)
	_prompt = overlay.get_child(overlay.get_child_count() - 5)
	_qbar = overlay.get_child(overlay.get_child_count() - 4)
	_map_overlay = overlay.get_child(overlay.get_child_count() - 3)
	_letterbox_ctrl = overlay.get_child(overlay.get_child_count() - 2)
	_pause_banner = overlay.get_child(overlay.get_child_count() - 1)
	_legend.lines = LEGEND
	_qbar.hud = hud
	_map_overlay.visible_flag = false
	_pause_banner.visible = false
	# r50: the loot panel (Ch9 §9) — created last, above the other overlays
	_loot_panel = Widgets.ContainerPanel.new()
	_loot_panel.name = "LootPanel"
	_loot_panel.pg = self
	_loot_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_loot_panel.mouse_filter = Control.MOUSE_FILTER_STOP   # the open panel owns the clicks
	_loot_panel.visible = false
	overlay.add_child(_loot_panel)


func _legend_widget() -> Control:
	var w := Widgets.KeyLegend.new()
	w.name = "KeyLegend"
	return w


func _ticker_widget() -> Control:
	var w := Widgets.EventTicker.new()
	w.name = "EventTicker"
	return w


func _prompt_widget() -> Control:
	var w := Widgets.PromptRing.new()
	w.name = "PromptRing"
	return w


func _qbar_widget() -> Control:
	var w := Widgets.QuickbarStrip.new()
	w.name = "QuickbarStrip"
	return w


func _map_overlay_widget() -> Control:
	var w := Widgets.MapOverlay.new()
	w.name = "MapOverlay"
	return w


func _letterbox_widget() -> Control:
	var w := Widgets.Letterbox.new()
	w.name = "Letterbox"
	return w


func _pause_banner_widget() -> Control:
	var w := Widgets.PauseBanner.new()
	w.name = "PauseBanner"
	return w


# ---------------------------------------------------------------- every frame
func _process(delta: float) -> void:
	if sim == null or cam_host == null:
		return
	_refresh_selection_widgets()
	var leader := leader_actor()
	var lcap: Node = world.capsules.get(leader_id()) if leader != null else null
	if leader == null or lcap == null:
		return
	var moving: bool = InputRouter.move_vector() != Vector2.ZERO
	var framing: Dictionary = cam_service.follow_target(lcap.position, moving, delta)
	cam_service.tick_blend(delta)
	# the service SEATS the FOLLOW rig every frame (glued follow — the deck
	# room's proven behavior; the D-99 dead-zone hold is inert here, noted
	# in the phase report). Orbit/zoom flow through the service's manual
	# layer, combat widen through its feed.
	var pull_t := _occluder_pull_t(lcap.global_position + Vector3(0, 1.2, 0),
		framing.get("camera_position", lcap.global_position))
	_pull_cur = lerpf(_pull_cur, pull_t, clampf(delta * 10.0, 0.0, 1.0))
	if _pull_cur < 0.999:
		# r50 pull-in (the user's ruling): the camera never sits INSIDE a
		# wall — it seats just outside the entry face, toward the leader
		var head: Vector3 = lcap.global_position + Vector3(0, 1.2, 0)
		framing["camera_position"] = head.lerp(
			framing["camera_position"], maxf(_pull_cur, 0.12))
	cam_host.apply_follow(framing)
	_update_dialog_cam()
	_update_occluders(delta, lcap)
	_update_prompt(leader)
	_tick_map_feed()
	# r50: the companions' interactables track their live positions
	for cid in ["npc.witch", "npc.engineer"]:
		var a := _actor_by_id(cid)
		var obj: Dictionary = ws.interaction.interactables.get(cid, {})
		if a != null and not obj.is_empty():
			obj["position"] = a.position


func _update_occluders(delta: float, lcap: Node) -> void:
	# r50/E-190: whatever geometry sits between the camera and the party
	# fades (walls, ceilings, crates — anything room_builder rendered), so
	# the action reads through it; the sim is untouched
	if _area_root == null or not _area_root.has_meta("occluders") or cam == null:
		return
	var cam_pos: Vector3 = cam.global_position
	var targets: Array = []
	if lcap != null:
		targets.append(lcap.global_position + Vector3(0, 1.2, 0))
	for cid in ["npc.witch", "npc.engineer"]:
		var cap: Node = world.capsules.get(cid)
		if cap != null:
			targets.append(cap.global_position + Vector3(0, 1.0, 0))
	for occ in _area_root.get_meta("occluders"):
		var node: MeshInstance3D = occ.get("node")
		if not is_instance_valid(node):
			continue
		var aabb: AABB = occ["aabb"]
		var mat: StandardMaterial3D = occ.get("mat")
		if mat == null:
			continue
		var blocked := false
		for t in targets:
			if _segment_hits_aabb(cam_pos, t, aabb):
				blocked = true
				break
		var cur: float = float(_occ_alpha.get(node, 1.0))
		cur = move_toward(cur, 0.14 if blocked else 1.0, delta * 5.0)
		_occ_alpha[node] = cur
		if cur < 0.999:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			var c := mat.albedo_color
			c.a = cur
			mat.albedo_color = c
		elif mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED


func _occluder_pull_t(head: Vector3, cam_pos: Vector3) -> float:
	# 1.0 = no pull; otherwise the fraction along head→cam_pos just outside
	# the first wall the camera currently sits inside
	if _area_root == null or not _area_root.has_meta("occluders"):
		return 1.0
	var t := 1.0
	for occ in _area_root.get_meta("occluders"):
		var aabb: AABB = occ["aabb"]
		if not aabb.has_point(cam_pos):
			continue
		var hit := _segment_aabb_t(head, cam_pos, aabb)
		if hit >= 0.0:
			t = minf(t, maxf(0.12, hit - 0.03))
	return t


func _segment_hits_aabb(p0: Vector3, p1: Vector3, box: AABB) -> bool:
	return _segment_aabb_t(p0, p1, box) >= 0.0


func _segment_aabb_t(p0: Vector3, p1: Vector3, box: AABB) -> float:
	# the slab test: the ENTRY fraction along p0→p1 into the box (-1 = miss)
	var d := p1 - p0
	var tmin := 0.0
	var tmax := 1.0
	for ax in 3:
		var di: float = d[ax]
		var o: float = p0[ax]
		var mn: float = box.position[ax]
		var mx: float = box.end[ax]
		if absf(di) < 0.000001:
			if o < mn or o > mx:
				return -1.0
		else:
			var t1 := (mn - o) / di
			var t2 := (mx - o) / di
			if t1 > t2:
				var tmp: float = t1
				t1 = t2
				t2 = tmp
			tmin = maxf(tmin, t1)
			tmax = minf(tmax, t2)
			if tmin > tmax:
				return -1.0
	return tmin


func orbit(amount: float) -> void:
	# the service's MANUAL layer owns orbit — the playground never holds a
	# private yaw
	cam_service.manual_orbit = wrapf(cam_service.manual_orbit + amount, -PI, PI)


func _update_dialog_cam() -> void:
	# the DIALOG layer owns the camera while the balloon is up (D-98's
	# family shot); closing returns to FOLLOW
	var talking: bool = balloon != null and balloon.active
	if talking and not _dialog_cam_on:
		_dialog_cam_on = true
		cam_service.dialog_active = true
		cam_host.apply_owner(cam_host.L_DIALOG)
		var crew: Dictionary = ws.interaction.interactables.get("npc_crew", {})
		var cpos: Vector3 = crew.get("position", Vector3(-3.2, 0, -2.6))
		var l := leader_actor()
		var shot: Dictionary = cam_service.dialog_shot("BOTH", "npc.crew", {
			"npc.crew": cpos + Vector3(0, 1.5, 0),
			"leader": (l.position if l != null else cpos) + Vector3(0, 1.5, 0)})
		cam_host.apply_dialog_shot(shot)
		letterbox(true)
	elif not talking and _dialog_cam_on:
		_dialog_cam_on = false
		cam_service.dialog_active = false
		# r50/E-195: the bridge wrote sim.state DIALOG->EXPLORATION
		# directly; the MACHINE never saw the exit - sm.state stuck at
		# DIALOG while the sim fought on, and Space's pause/resume then
		# wrote frozen states through the stale machine. Converge here,
		# every conversation close.
		if sm != null and not sim.dialogue_active and sm.state == "DIALOG":
			sm.state = sim.state
		# back to FOLLOW explicitly (E-183): the service's table would hand
		# the owner to MANUAL/AREA/COMBAT layers the playground never seats
		# (the manual PCam sits at the origin — with the E-179 persistent
		# orbit this used to fire after EVERY conversation)
		cam_host.apply_owner(cam_host.L_FOLLOW)
		letterbox(false)


func letterbox(on: bool) -> void:
	# the DIALOG/CUTSCENE bars (Ch5 §10 rides BOTH edges) — presentation-only
	if _letterbox_ctrl != null:
		_letterbox_ctrl.visible = on


func _update_prompt(leader: SimActor) -> void:
	# a click-selected interactable owns the prompt (r49's two-step
	# interact): "[R] verb" in reach, "[R] Walk to X" out of reach
	if _selected_interact != "":
		var sel: Dictionary = ws.interaction.interactables.get(_selected_interact, {})
		if not sel.is_empty():
			var in_reach: bool = leader.position.distance_to(sel.get("position", Vector3.ZERO)) <= PROMPT_RANGE
			_prompt.visible_flag = true
			_prompt.prompt = _label_of(sel) if in_reach else "Walk to " + _plain_label_of(sel)
			_prompt.requirement = ""
			return
		clear_interactable_selection()
	var prompt: Dictionary = ws.interaction.nearest_prompt(sim, leader.position)
	tlk = TLKStore.new()
	if prompt.is_empty():
		_prompt.visible_flag = false
		return
	_prompt.visible_flag = true
	_prompt.prompt = String(tlk.resolve(String(prompt.get("prompt_key", "")))) \
		if tlk.has(String(prompt.get("prompt_key", ""))) else String(prompt.get("prompt_key", ""))
	_prompt.requirement = ""
	if prompt.has("lock"):
		_prompt.requirement = "locked"

# ---------------------------------------------------------------- commands
func ui_blocks_world() -> bool:
	return (balloon != null and balloon.active) or hub_open() \
		or (_loot_panel != null and _loot_panel.is_open())


func hub_open() -> bool:
	return _hub != null and _hub.open


func toggle_tactical_pause() -> void:
	if ui_blocks_world():
		return
	# r50/E-195: converge the machine BEFORE branching (the dialogue paths
	# bypassed the machine; sm.state stuck at DIALOG while the sim fought —
	# Space's resume then "released" a pause that was never pushed, frozen
	# forever). The machine mirrors sim.state; only the pause sources the
	# machine owns stay.
	if sm.state != sim.state and sm.pause_sources.is_empty():
		sm.state = sim.state
	if sim.state == "TACTICAL" or sm.state == "TACTICAL":
		# resume BOTH truths (E-186): the manual pause lives in the machine,
		# the combat auto-pause writes the sim's state directly — releasing
		# only one left frozen forever
		sm.pop_pause(sim, "tactical")
		if sim.state == "TACTICAL":
			sim.state = "COMBAT" if sim.director.in_combat else "EXPLORATION"
			sim.frozen = false
			sim.events_emit("sim_state_changed",
				{"from": "TACTICAL", "to": sim.state, "released_by": "input"})
		if sm.state != sim.state:
			sm.state = sim.state      # converge the machine without re-emitting
		if sim.director.in_combat and sm.state == "EXPLORATION":
			sm.transition(sim, "COMBAT")   # a mid-fight pause returns to the fight
		note("resumed")
	else:
		sm.push_pause(sim, "tactical")
		note("tactical pause — SPACE resumes")


func toggle_hub() -> void:
	# r50/E-194: the loot panel closes FIRST (Esc over an open panel), then
	# the balloon (never in a conversation), then the hub itself. While
	# TACTICAL the hub COMPOSES (menu+tactical pause sources, Ch9 §2): the
	# world stays frozen until BOTH clear - closing the hub mid-pause
	# returns to TACTICAL, not to a running fight.
	if _loot_panel != null and _loot_panel.is_open():
		_loot_panel.close()   # Esc over the loot panel closes it first
		return
	if balloon != null and balloon.active:
		return
	if _hub.open:
		_hub.close_hub()
		sm.pop_pause(sim, "menu")
		# converge: a fight in progress returns to TACTICAL if the tactical
		# source still holds, else to the fight; exploration stays frozen
		# only while a source remains (the pause tree clears to running)
		if sm.pause_sources.is_empty():
			if sim.director.in_combat and sim.state == "TACTICAL":
				sim.frozen = true     # the auto-pause still holds (round boundary)
				note("hub closed — still paused (SPACE resumes)")
				return
			if sim.director.in_combat:
				sm.transition(sim, "COMBAT")
			elif sm.state != sim.state:
				sm.state = sim.state
			if not sim.dialogue_active and not _map_open:
				sim.frozen = (sim.state == "DIALOG" or sim.state == "CUTSCENE"
					or sim.state == "MENU" or sim.state == "TACTICAL")
	else:
		_hub.open_hub(hud.in_combat, sim.state == "TACTICAL")
		sm.push_pause(sim, "menu")
		note("hub — left/right switch tabs, ESC resumes")


func hub_tab(d: int) -> void:
	_hub.active_tab = wrapi(_hub.active_tab + d, 0, _hub.TABS.size())


func toggle_map() -> void:
	_map_open = not _map_open
	_map_overlay.visible_flag = _map_open
	if _map_open:
		_map_overlay.area_name = String(ws.world.current_area).replace("spire.", "")
		_tick_map_feed()


func cycle_selection(d: int) -> void:
	# r53/D-158 (the user's ruling, "cycle through everything
	# interactable in the environment"): ONE list, everything the area
	# offers — every living actor (hostiles first by distance, then
	# friendly NPCs, then companions) AND every discovered environment
	# interactable (doors, lockers, bunks, the medprinter, the crew's
	# talk spot). One Q/E loop covers the room; the selection path splits
	# by what the id IS (actor -> hostile/friendly, interactable ->
	# object), so every kind draws brackets + the frame and gets an R
	# action where it has one.
	if ui_blocks_world():
		return
	var ids := _hostile_ids() + _friendly_ids() + _object_ids()
	if ids.is_empty():
		clear_selection()
		return
	var idx := ids.find(_cycle_id())
	var nid := String(ids[wrapi(idx + d, 0, ids.size())])
	if _actor_by_id(nid) != null:
		select_hostile(nid)
	else:
		select_object(nid)

func _cycle_id() -> String:
	return String(hud.selection) if String(hud.selection) != "" \
		else _selected_interact

func _object_ids() -> Array:
	# r53/D-158: the environment half of the cycle — every DISCOVERED
	# interactable in the current area that is not itself a sim actor
	# (creature actors ARE the hostile half; the crew's talk spot and the
	# companions' chat spots are interactables, the lockers/doors/medprinter
	# the objects). Sorted for a stable loop order.
	var out: Array = []
	for iid in ws.interaction.interactables.keys():
		var obj: Dictionary = ws.interaction.interactables[iid]
		if not bool(ws.interaction.discovered.get(iid, false)):
			continue
		if _actor_by_id(String(iid)) != null:
			continue
		if String(obj.get("kind", "")) == "CREATURE":
			continue
		out.append(String(iid))
	out.sort()
	return out


func clear_selection() -> void:
	hud.selection = StringName("")
	_selected_interact = ""
	_target_frame.set_target("", 1)
	_target_frame.set_odds_line("", {})
	_clear_outlines()


func _refresh_selection_widgets() -> void:
	# r53/D-159/D-160: the per-frame selection ride-alongs. Runs after the
	# camera/lerp settle so the projected brackets don't lag a frame.
	if _brackets == null:
		return
	var sel := String(hud.selection)
	var node: Node3D = null
	if sel != "":
		node = world.capsules.get(sel)
	if node == null and _selected_interact != "":
		node = _node_for_interactable(_selected_interact)
	_brackets.track(sel, node, cam as Camera3D, leader_actor())
	if _overhead != null:
		_overhead.track(sel, _actor_by_id(sel), leader_actor(),
			_head_queue_of(), cam as Camera3D, Rules if has_node("/root/Rules") else null)


func _head_queue_of() -> Dictionary:
	# the leader's head-of-queue slot (the overhead menu's "next" read):
	# the live actor queue, not the HUD mirror
	var l := leader_actor()
	if l == null or l.queue == null:
		return {}
	var slots: Array = l.queue.dump()
	return slots[0] if not slots.is_empty() else {}


func _seed_selection() -> void:
	# r50: the seed is EMPTY - a reticle with nothing targeted draws nothing
	# (the seeded first-hostile frame was a false "enemy spotted" indicator)
	clear_selection()


func _update_target_frame() -> void:
	var t := _actor_by_id(String(hud.selection))
	if t == null:
		# r53/D-158: an OBJECT selection keeps its frame label; the actor
		# frame redraws only for actors
		if _selected_interact != "":
			var obj: Dictionary = ws.interaction.interactables.get(_selected_interact, {})
			_target_frame.set_target(_object_frame_label(obj), 1)
			_target_frame.set_edge_marker(Vector2.ZERO)
		else:
			_target_frame.set_target("", 1)
			_target_frame.set_edge_marker(Vector2.ZERO)
		return
	_target_frame.set_target(_display_of(t), t.max_vp)
	# r53/D-161: the frame's elite battery pips (Ch9 §6; D-32's telegraph
	# language) — elite only, the live segment count
	_target_frame.target_is_elite = t.elite
	_target_frame.elite_battery_segments = t.battery.dump() if t.battery != null else 0
	# r52/D-157: the off-screen edge marker — project the target's
	# capsule onto this frame's camera; off-view (or behind) clamps to
	# the border with an arrow pointing the way
	var cap: Node = world.capsules.get(String(hud.selection))
	if cap == null or cam == null:
		_target_frame.set_edge_marker(Vector2.ZERO)
		return
	var c3d := cam as Camera3D
	var p3: Vector3 = cap.global_position + Vector3(0, 0.9, 0)
	if c3d.is_position_behind(p3):
		var flat: Vector3 = (c3d.global_position - p3)
		flat.y = 0.0
		_target_frame.set_edge_marker(Vector2(
			get_viewport().get_visible_rect().size.x * (0.5 if absf(flat.x) < 0.01 else (0.12 if flat.x > 0.0 else 0.88)),
			get_viewport().get_visible_rect().size.y * 0.5))
		return
	var sp: Vector2 = c3d.unproject_position(p3)
	var vs: Vector2 = get_viewport().get_visible_rect().size
	if sp.x < 30.0 or sp.x > vs.x - 30.0 or sp.y < 70.0 or sp.y > vs.y - 30.0:
		var cx: float = clampf(sp.x, 30.0, vs.x - 30.0)
		var cy: float = clampf(sp.y, 70.0, vs.y - 30.0)
		var border: Vector2 = Vector2(cx, cy)
		var ex: float = cx <= 30.0 or cx >= vs.x - 30.0
		var ey: float = cy <= 70.0 or cy >= vs.y - 30.0
		if ex and not ey:
			border = Vector2(cx, vs.y * 0.5)
		elif ey and not ex:
			border = Vector2(vs.x * 0.5, cy)
		_target_frame.set_edge_marker(border)
	else:
		_target_frame.set_edge_marker(Vector2.ZERO)
	var leader := leader_actor()
	if leader == null:
		return
	# D-72's odds line: REQUESTED from Rules (the HUD never computes)
	var atk: int = RulesMath.best_of(leader.stats, [&"PHYSICAL", &"NATURAL"])
	var def: int = RulesMath.best_of(t.stats, [&"PHYSICAL", &"SPATIAL"])
	var rules := get_node("/root/Rules")
	_target_frame.set_odds_line("basic_strike", rules.odds_for(atk, def, 0))


func press_quickbar(i: int) -> void:
	if ui_blocks_world():
		return
	var leader := leader_actor()
	if leader == null:
		return
	var page: Array = hud.quickbar.page_of(leader_id())
	if i < 0 or i >= page.size() or page[i] == null or (page[i] as Dictionary).is_empty():
		note("slot %d is empty" % (i + 1))
		return
	var entry: Dictionary = page[i]
	if String(entry["kind"]) == "item":
		_use_item(String(entry["id"]))
		return
	# r50/E-193: the full action intent - the director's ingest REQUIRES
	# ability_data + target (the bare {kind,actor,ability} the quickbar
	# service emits rejected UNRESOLVED_ID silently). The target fills from
	# the E/Q selection, else the leader's current_target, else nothing
	# (the auto-basics pick their own at the tick).
	var target := String(hud.selection)
	if target == "":
		target = String(leader.current_target)
	if target == "" or _actor_by_id(target) == null:
		# nothing aimed: fall back to the nearest hostile (KotOR's default
		# attack at the selected enemy)
		var ids := _hostile_ids()
		if not ids.is_empty():
			target = String(ids[0])
			select_hostile(target)
	if target == "":
		note("no target (Q/E or click an enemy first)")
		return
	hud.quickbar.invoke(i, leader_id(), IntentBus, {"target": target})
	note("queued %s -> %s (resolves at the next tick)" %
		[String(entry["id"]).replace("ability.", ""), target.replace("cre.", "")])


func _use_item(item_id: String) -> void:
	# the quickbar item-slot gap (recorded in HANDOFF): invoke() emits
	# {kind: "action", item} which the director's ingest cannot read, so the
	# demo routes items explicitly — grenades ride the throw intent, the
	# rest the world services' use_item
	var data: Variant = db.resolve(StringName(item_id))
	var klass := String(data.get("class", "")) if data is Dictionary else ""
	if klass == "GRENADE":
		var target := String(hud.selection)
		if target == "":
			note("a grenade needs a target (Q/E first)")
			return
		IntentBus.emit({"kind": "throw", "actor": leader_id(), "item": item_id,
			"target": target, "source": "player"})
		note("grenade thrown at %s" % target.replace("cre.", ""))
	else:
		feed_events(ws.route(sim, {"kind": "use_item",
			"actor": leader_id(), "item": item_id}))


func press_interact() -> void:
	if ui_blocks_world():
		return
	var leader := leader_actor()
	if leader == null:
		return
	if _selected_interact != "":
		# the two-step interact (r49): R on a selection walks then uses
		var obj: Dictionary = ws.interaction.interactables.get(_selected_interact, {})
		if obj.is_empty():
			clear_interactable_selection()
			return
		var opos: Vector3 = obj.get("position", Vector3.ZERO)
		if leader.position.distance_to(opos) <= PROMPT_RANGE:
			interact_with(_selected_interact)
		else:
			# out of reach: the approach point is pulled toward the leader
			# so the stop lands inside the prompt range
			var pull: Vector3 = opos + (leader.position - opos).normalized() * 1.6
			_click_target = clamp_to_area(pull)
			_click_interact = _selected_interact
			_click_moving = true
			note("walking to %s…" % _plain_label_of(obj))
		return
	var prompt: Dictionary = ws.interaction.nearest_prompt(sim, leader.position)
	if prompt.is_empty():
		note("nothing in reach (R near a container, door, station or the crew)")
		return
	interact_with(String(prompt["id"]))


func interact_with(target_id: String) -> void:
	# THE interact path — R (nearest prompt) and clicks route here alike
	var leader := leader_actor()
	if leader == null:
		return
	var evs: Array = ws.route(sim, {"kind": "interact",
		"actor": leader_id(), "target": target_id})
	feed_events(evs)
	if sim.dialogue_active and balloon != null and not balloon.active:
		balloon.open(ws, sim, evs)
		balloon.visible = true
		note("conversation — number keys answer, SPACE confirms")
	var refused := false
	for e in evs:
		if String(e.name) == "intent_rejected":
			refused = true
	if not refused:
		_try_door(leader, target_id)


func _try_door(leader: SimActor, from_id: String) -> void:
	# the door the interact pointed at (its linked_to owns the transition,
	# D-80); the legacy + instance registries overlap near doorways, so an
	# in-range linked door answers too
	for inst in ws.world.areas.get(ws.world.current_area, {}).get("instances", []):
		if String(inst.get("kind", "")) != "DOOR" or not inst.has("linked_to"):
			continue
		if String(inst["id"]) == from_id or \
				leader.position.distance_to(inst.get("position", Vector3.ZERO)) <= 3.0:
			var devs: Array = ws.route(sim, {"kind": "use_door",
				"door": String(inst["id"])})
			feed_events(devs)
			for e in devs:
				if String(e.name) == "area_loaded":
					# r53/E-212: the route ALREADY transitioned (party
					# placed at the linked entry mark). The OLD code
					# re-entered the area HERE — a second transition with
					# entry_point="" re-placed the party at a zero/fallback
					# entry and re-fired the area build (the r50 item: the
					# party landed mid-corridor, not at the mark). Rebuild
					# the PRESENTATION only; the sim state is already right.
					_enter_area(ws.world.current_area,
						String(inst["linked_to"].get("entry_point", "")), true, true)
					cancel_click()
					note("transition -> %s" %
						String(ws.world.current_area).replace("spire.", ""))
					return

# ---- the mouse: pick, click-to-interact, click-to-walk -----------------------

const PROMPT_RANGE := 3.0      # FB-INT-01 (interaction_service's own range)


func click_at(screen_pos: Vector2) -> void:
	if ui_blocks_world():
		return
	# the delivered event position is in the STRETCHED canvas space — the
	# same space Camera3D.unproject_position speaks (both are the viewport's
	# expanded design rect), so the pick compares directly (E-185; the r49
	# final_transform hop was wrong — it maps canvas→window)
	# r54/D-164: the portrait hit rects FIRST (Ch9 §4: "Click a portrait
	# to target that member — friendly targeting for heals/inspection").
	# The bars are draw-only (MOUSE_FILTER_IGNORE), so the world's click
	# pipeline asks the widget before the world pick — ONE selection
	# authority, the same select_hostile path Q/E uses for friendlies
	if _bars_hud != null and _bars_hud.portrait_rects != null:
		# the rects are in the bars' LOCAL frame; the click speaks the
		# canvas space — offset by the control's global rect
		var gr: Rect2 = _bars_hud.get_global_rect()
		var local := screen_pos - gr.position
		for pid in _bars_hud.portrait_rects:
			if _bars_hud.portrait_rects[pid].has_point(local):
				clear_interactable_selection()
				select_hostile(String(pid))
				note("portrait target: %s" % _display_of(_actor_by_id(String(pid))))
				return
	var pick := click_pick(screen_pos)
	match String(pick.get("kind", "")):
		"interact":
			# r49: CLICK = SELECT (any distance) — R walks then uses
			select_interactable(String(pick["id"]))
		"hostile":
			clear_interactable_selection()
			select_hostile(String(pick["id"]))
		_:
			# empty space: the click-to-walk is GONE (r49) — clear selections
			clear_interactable_selection()
			clear_selection()


func select_interactable(id: String) -> void:
	# r49's two-step interact: the click SELECTS; R walks then uses
	select_object(id)

func select_object(id: String) -> void:
	# r53/D-158: the INTERACTABLE selection path (Q/E's object half and
	# the click's landing). Draws the brackets on the object's node and
	# the frame with its label; keeps the R two-step (walk then use) so
	# the whole interaction grammar survives unchanged.
	_selected_interact = id
	hud.selection = StringName(id)
	var obj: Dictionary = ws.interaction.interactables.get(id, {})
	_target_frame.set_target(_object_frame_label(obj), 1)
	_target_frame.set_odds_line("", {})
	_apply_selection_outlines(_node_for_interactable(id))
	var l := leader_actor()
	var in_reach: bool = l != null and l.position.distance_to(obj.get("position", Vector3.ZERO)) <= PROMPT_RANGE
	note("selected %s — R to %s" % [_plain_label_of(obj),
		"use it" if in_reach else "walk there"])
	_update_prompt(l)


func clear_interactable_selection() -> void:
	_selected_interact = ""
	_clear_outlines()


func _apply_selection_outlines(target: Node3D) -> void:
	# r53/D-159 + r54/E-213 (the user's report: the bracket box was
	# "stuck at 0,0 on multiple targets, sometimes the correct one"):
	# the r53 code computed the box from MESH-LOCAL get_aabb() values and
	# attached the segments to the parent — so every target's box landed
	# around the parent's origin (the party idles near the scene origin
	# in the bunk room, which is why it was "sometimes" right). ONE
	# source now: selection_brackets.box_local (the target's own box in
	# ITS local frame, bracket meshes excluded), the L-marks authored in
	# that same frame and attached to the TARGET itself — they wrap it
	# and ride it wherever it walks (a walking selection carries its
	# brackets; occlusion stays honest).
	_clear_outlines()
	if target == null:
		return
	var local: AABB = SelectionBrackets.box_local(target)
	var segs := _box_lines_for_aabb(local)
	for seg in segs:
		var li := MeshInstance3D.new()
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([seg[0], seg[1]])
		arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1])
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arr)
		li.mesh = m
		li.material_override = _bracket_material()
		li.set_meta("selection_bracket", true)
		# identity local transform: the vertices are target-local already
		target.add_child(li)
		_selection_outlines.append(li)

func _box_lines_for_aabb(aabb: AABB) -> Array:
	# the four vertical corner L-marks (KotOR brackets), 22% of the box
	# height each, at the aabb's corners; authored in the SAME frame the
	# caller's box came from (target-local for the world marks)
	var h := aabb.size.y
	var l := h * 0.22
	var x0 := aabb.position.x
	var x1 := aabb.position.x + aabb.size.x
	var y0 := aabb.position.y
	var y1 := aabb.position.y + aabb.size.y
	var z0 := aabb.position.z
	var z1 := aabb.position.z + aabb.size.z
	var segs: Array = []
	for cx in [x0, x1]:
		for cz in [z0, z1]:
			segs.append([Vector3(cx, y0 + 0.02, cz), Vector3(cx, y0 + l, cz)])
			segs.append([Vector3(cx, y1 - 0.02, cz), Vector3(cx, y1 - l, cz)])
			segs.append([Vector3(cx, y0 + 0.02, cz), Vector3(cx + (0.28 if cx == x0 else -0.28), y0 + 0.02, cz)])
			segs.append([Vector3(cx, y1 - 0.02, cz), Vector3(cx + (0.28 if cx == x0 else -0.28), y1 - 0.02, cz)])
	return segs

func _bracket_material() -> StandardMaterial3D:
	if _outline_mat == null:
		_outline_mat = StandardMaterial3D.new()
		_outline_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_outline_mat.albedo_color = Color(1.0, 0.86, 0.25)
		_outline_mat.cull_mode = BaseMaterial3D.CULL_BACK
	return _outline_mat


func _clear_outlines() -> void:
	for n in _selection_outlines:
		if is_instance_valid(n):
			n.queue_free()
	_selection_outlines.clear()

func _node_for_interactable(id: String) -> Node3D:
	# the rendered node a sim interactable id belongs to (room_builder tags
	# each instance with its id; demo props like the crew and the
	# companions' chat spots carry the same meta)
	if _area_root == null:
		return null
	for n in _area_root.find_children("*", "Node3D", true, false):
		if n.has_meta("interact_id") and String(n.get_meta("interact_id")) == id:
			return n
	var cap: Node = world.capsules.get(id)
	if cap != null:
		return cap
	return null


func _object_frame_label(o: Dictionary) -> String:
	# r53/D-158: the target frame's label for an OBJECT selection — the
	# plain label without the verb prefix ("Crew" not "Talk: Crew"; the
	# lockers keep their authored label)
	var lbl := _label_of(o)
	var colon := lbl.find(":")
	return lbl.substr(colon + 2) if colon >= 0 else lbl


func _plain_label_of(o: Dictionary) -> String:
	# "Talk: Crew" -> "Crew" (the walk-to prompt wording)
	var lbl := _label_of(o)
	var colon := lbl.find(":")
	return lbl.substr(colon + 2) if colon >= 0 else lbl


func cancel_click() -> void:
	_click_moving = false
	_click_interact = ""


func click_move_active() -> bool:
	return _click_moving


func click_move_dir() -> Vector3:
	# the walk direction toward the click target (the input host stamps the
	# SAME move port the keys use — one movement authority, D-150)
	var l := leader_actor()
	if l == null:
		return Vector3.ZERO
	var out: Vector3 = _click_target - l.position
	out.y = 0.0
	return out.normalized() if out.length() > 0.05 else Vector3.ZERO


func click_arrived(leader_pos: Vector3) -> void:
	# called each physics frame while a click-walk is live: arrival either
	# stops the walk (floor clicks) or fires the pending interact
	if not _click_moving:
		return
	var stop_at: float = 1.0 if _click_interact != "" else 0.45
	# 1.0 m from the approach point (1.6 m from the object) — the stop lands
	# inside PROMPT_RANGE (3.0); 2.4 could stop the party out of reach
	if leader_pos.distance_to(_click_target) <= stop_at:
		var id := _click_interact
		cancel_click()
		if id != "":
			note("arrived — using %s" % id)
			interact_with(id)


func select_hostile(id: String) -> void:
	# r50/E-192: ONE selection path (click and E/Q both land here): the
	# target frame, the RETICLE outline (the silhouette around the capsule
	# - the missing reticle was the user's first report), and the leader's
	# current_target so quickbar/attack intents aim at the cycle's target.
	# The retarget is PRESENTATION-side state until an action intent lands
	# (the director's ingest sets actor.current_target on queueing) - the
	# E/Q cycle feeds the quickbar's target fill below.
	hud.selection = StringName(id)
	_selected_interact = ""
	_update_target_frame()
	_apply_selection_outlines(world.capsules.get(id))
	var a := _actor_by_id(id)
	if a != null:
		note("target: %s" % _display_of(a))
		# D-156: only a HOSTILE becomes the leader's attack target; a
		# friendly cycled for inspection targets NOTHING for attack
		if not a.is_party() and not a.dead:
			var leader := leader_actor()
			if leader != null and not leader.dead:
				leader.current_target = StringName(id)


func click_pick(screen_pos: Vector2) -> Dictionary:
	# screen-space pick (no physics bodies on the grey boxes): project the
	# interactables' and hostiles' positions, take the nearest candidate
	# under the cursor; the ground plane answers otherwise (click-to-walk)
	var cam3d: Camera3D = cam
	if cam3d == null:
		return {}
	var best: Dictionary = {}
	var best_px := 52.0
	var ids: Array = ws.interaction.interactables.keys()
	ids.sort()
	for id in ids:
		var o: Dictionary = ws.interaction.interactables[id]
		var pos: Vector3 = o.get("position", Vector3.ZERO) + Vector3(0, 0.9, 0)
		var d_px: float = _px_dist(cam3d, pos, screen_pos)
		if d_px >= 0.0 and d_px <= best_px:
			best = {"kind": "interact", "id": String(id), "px": d_px,
				"pos": o.get("position", Vector3.ZERO), "label": _label_of(o)}
			best_px = d_px
	for a in sim.actors:
		if a.is_party() or a.dead:
			continue
		var cap: Node = world.capsules.get(String(a.id))
		if cap == null:
			continue
		var d_px: float = _px_dist(cam3d, cap.position + Vector3(0, 1.0, 0), screen_pos)
		if d_px >= 0.0 and d_px <= best_px:
			best = {"kind": "hostile", "id": String(a.id), "px": d_px,
				"pos": cap.position, "label": "Attack: " + _display_of(a)}
			best_px = d_px
	if best.is_empty():
		var origin: Vector3 = cam3d.project_ray_origin(screen_pos)
		var normal: Vector3 = cam3d.project_ray_normal(screen_pos)
		if normal.y < -0.05:
			var t: float = -origin.y / normal.y
			if t > 0.0:
				best = {"kind": "floor", "pos": origin + normal * t}
	return best


func _px_dist(cam3d: Camera3D, world_pos: Vector3, screen_pos: Vector2) -> float:
	if cam3d.is_position_behind(world_pos):
		return -1.0
	return cam3d.unproject_position(world_pos).distance_to(screen_pos)


func _label_of(o: Dictionary) -> String:
	var id := String(o.get("id", ""))
	match String(o.get("kind", "")):
		"NPC":
			return "Talk: Crew"
		"CONTAINER":
			return "Search " + id.replace("corpse.", "").replace("_", " ")
		"DOOR":
			if o.has("lock"):
				var gates := preload("res://src/sim/interaction/world_gates.gd")
				return "Locked — %s" % gates.requirement_line(o["lock"])
			return "Door"
		"STATION":
			return "Use " + id.replace("_", " ")
		_:
			return id.replace("_", " ")

func cycle_command_focus() -> void:
	var companions := _companions()
	if companions.is_empty():
		note("no companion to command (solo?)")
		return
	_command_focus = wrapi(_command_focus, 0, companions.size())
	var a: SimActor = companions[_command_focus]
	note("command focus: %s — Ctrl+1-4 sets the stance (or click a bar)" %
		_display_of(a))


func set_stance_on_focus(stance: int) -> void:
	var companions := _companions()
	if companions.is_empty():
		note("no companion to command")
		return
	_command_focus = clampi(_command_focus, 0, companions.size() - 1)
	var a: SimActor = companions[_command_focus]
	IntentBus.emit({"kind": "set_stance", "actor": String(a.id),
		"stance": stance, "source": "player"})
	note("%s -> %s (at the next tick)" % [_display_of(a), STANCE_NAMES[stance]])


func party_bar_click(screen_pos: Vector2) -> bool:
	# the party bars draw at (16,16), 260x46 per row, 10 px apart — row 0 is
	# the leader (no stance, D-57); rows 1-2 cycle the companions' stances
	var r := Rect2(Vector2(16, 16), Vector2(260, 168))
	if not r.has_point(screen_pos):
		return false
	var row := int((screen_pos.y - 16.0) / 56.0)
	var companions := _companions()
	if row <= 0 or row > companions.size():
		return true
	var a: SimActor = companions[row - 1]
	IntentBus.emit({"kind": "set_stance", "actor": String(a.id),
		"stance": (int(a.stance) + 1) % 4, "source": "player"})
	note("%s -> %s" % [_display_of(a), STANCE_NAMES[(int(a.stance) + 1) % 4]])
	return true


func flourish() -> void:
	var cap: Node = world.capsules.get(leader_id())
	if cap != null:
		cap.set_visual_state("flourish")
	note("flourish (X) — grey-box weapon twirl (Ch14 asset pending)")


func _balloon_confirm() -> void:
	# the reading-pacing hook (FB-DLG-02): the expired line confirms — the
	# ROOM's beat, never the sim's
	if balloon == null or not balloon.active:
		return
	feed_events(balloon.confirm())


func quick_save() -> void:
	if ui_blocks_world():
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://../saves"))
	var meta := {"save_id": "quicksave", "kind": "MANUAL", "trigger": "quick_save",
		"slot": "slot_1", "area": ws.world.current_area,
		"entry": _first_mark_of(ws.world.current_area)}
	var r: Dictionary = SaveService.save_to_file_checked(sim, meta, QUICK_PATH, ws)
	if bool(r.get("ok", false)):
		note("quicksave written (F5 loads it)")
	else:
		note("save refused: %s" % String(r.get("reason", "?")))


func quick_load() -> void:
	var lr: Dictionary = SaveService.load_from_file(QUICK_PATH)
	if not bool(lr.get("ok", false)):
		note("load refused: %s" % String(lr.get("reason", "?")))
		return
	var doc: Dictionary = lr["doc"]
	note("loading quicksave...")
	_rebuild.call_deferred(doc["payload"], doc["meta"])


func _rebuild(payload: Dictionary, meta: Dictionary) -> void:
	_compose(false, payload, String(meta.get("area", "spire.bunk_room")),
		String(meta.get("entry", "")))
	note("loaded — tick %d restored" % int(sim.tick_index))

func leader_actor() -> SimActor:
	for a in sim.actors:
		if a.is_party() and a.is_leader_flag and not a.dead:
			return a
	return null


func leader_id() -> String:
	var l := leader_actor()
	return String(l.id) if l != null else ""


func visual_pos(id: String) -> Vector3:
	var cap: Node = world.capsules.get(id)
	return cap.position if cap != null else Vector3.ZERO


func camera_forward_flat() -> Vector3:
	# the camera's own basis (r47): W = exactly the way the camera faces.
	# The old leader-relative derivation (camera->leader) degenerated when
	# the rig sat behind the leader along the same axis and disagreed with
	# the camera's actual yaw after an orbit.
	if cam == null:
		return Vector3(0, 0, -1)
	var fwd: Vector3 = -cam.global_transform.basis.z
	fwd.y = 0.0
	return fwd.normalized() if fwd.length() > 0.01 else Vector3(0, 0, -1)


func clamp_to_area(pos: Vector3) -> Vector3:
	var area: Dictionary = ws.world.areas.get(ws.world.current_area, {})
	return RoomBuilder.clamp_to_rooms(pos, RoomBuilder.rooms_of(area))


func _companions() -> Array:
	var out: Array = []
	for a in sim.actors:
		if a.is_party() and not a.is_leader_flag and not a.dead and not a.downed:
			out.append(a)
	return out


func _actor_by_id(id: String) -> SimActor:
	for a in sim.actors:
		if String(a.id) == id:
			return a
	return null


func _display_of(a: SimActor) -> String:
	# r51: run the display through the TLK store (cre.boarder_raider ->
	# "Boarder Raider"); the raw id on the target frame read as gibberish
	var raw := String(a.display) if String(a.display) != "" \
		else String(a.id).replace("_", " ").capitalize()
	return _tlk(raw)


func _tlk(key: String) -> String:
	# the TLK store's resolve; unknown keys pass through untouched (ids that
	# ARE the display, like npc.witch's placeholder, stay readable)
	if tlk != null:
		var v: String = tlk.resolve(key)
		if v != "":
			return v
	return key


func _friendly_ids() -> Array:
	# r52/D-156: what E/Q cycles when no hostile is in the area — the
	# friendly NPC (crew, witch, engineer) then the party companions
	# (the LEADER last: targeting yourself is KotOR's neutral state)
	var out: Array = []
	for a in sim.actors:
		if a.dead:
			continue
		if not a.is_party():
			out.append(String(a.id))
	for a in sim.actors:
		if a.is_party() and not a.is_leader_flag and not a.dead:
			out.append(String(a.id))
	return out


func _hostile_ids() -> Array:
	var l := leader_actor()
	var out: Array = []
	for a in sim.actors:
		if not a.is_party() and not a.dead:
			out.append({"id": String(a.id), "d": 1e9 if l == null
				else l.position.distance_to(a.position)})
	out.sort_custom(func(x, y): return float(x["d"]) < float(y["d"]))
	var ids: Array = []
	for o in out:
		ids.append(o["id"])
	return ids


func _first_mark_of(area_id: String) -> String:
	var marks: Array = ws.world.areas.get(area_id, {}).get("marks", [])
	return String(marks[0]["id"]) if not marks.is_empty() else ""

# ---------------------------------------------------------------- event feed
func feed_events(evs: Array, quiet: bool = false) -> void:
	# ROUTE-driven events (interact, dialogue, doors, items) — the tick's own
	# events are fed by the world scene, never here (no double projection)
	for e in evs:
		hud.apply_event(String(e.name), e.data, int(e.tick))
		if String(e.name) == "queue_changed" and e.data.has("slots"):
			_queue_hud.set_queue(String(e.data.get("actor", leader_id())),
				e.data["slots"])
		if String(e.name) == "object_opened" and _loot_panel != null:
			# Ch9 §9: a CONTAINER opens INTO the loot panel (r50). Doors and
			# stations also open through the one grammar (object_opened) - the
			# panel must answer ONLY containers: the corridor bulkhead's open
			# popped a phantom panel that blocked every later input (the
			# whole fight section read as "broken" through it, r50/E-201)
			var opened_id := String(e.data.get("object", ""))
			var opened_obj: Dictionary = ws.interaction.interactables.get(opened_id, {})
			if String(opened_obj.get("kind", "")) == "CONTAINER":
				_loot_panel.open(opened_id)
		if String(e.name) == "sim_state_changed":
			apply_sim_state_change(e.data)
		if not quiet:
			_ticker_line(e)


func route_transfer(from_h: String, to_h: String, item_id: String, count: int) -> void:
	# the loot panel's moves — the same valve as every other intent
	var evs: Array = ws.route(sim, {"kind": "transfer", "from": from_h,
		"to": to_h, "item": item_id, "count": count})
	feed_events(evs)


func on_tick_advanced(events: Array) -> void:
	# the tick's flush: the world scene already projected these onto the HUD
	# (and the bus); the demo adds the ticker + the queue readout + the
	# camera service's combat feed (the widen, FB-CAM-13)
	for e in events:
		if String(e.name) == "queue_changed" and e.data.has("slots"):
			# the tick path feeds the queue readout too (the route path does
			# in feed_events — r50: the combat HUD drew nothing without it)
			if String(e.data.get("actor", leader_id())) == leader_id():
				_queue_hud.set_queue(leader_id(), e.data["slots"])
		match String(e.name):
			"combat_started":
				cam_service.on_combat_started()
			"combat_ended":
				cam_service.on_combat_ended(String(e.data.get("outcome", "VICTORY")))
			"sim_state_changed":
				apply_sim_state_change(e.data)
		_ticker_line(e)


func apply_sim_state_change(data: Dictionary) -> void:
	# r50/E-197: the pause banner answers every sim_state_changed (the entry
	# pause's `why` says "enemy_spotted"; the round auto-pause and the manual
	# pause say "paused"). Any non-TACTICAL state hides it.
	if _pause_banner == null:
		return
	if String(data.get("to", "")) == "TACTICAL":
		var why := String(data.get("why", ""))
		_pause_banner.line1 = "ENEMY SPOTTED — PAUSED" if why == "enemy_spotted" else "PAUSED"
		_pause_banner.line2 = "SPACE resumes — Q/E target · Tab switch · 1-7 queue"
		_pause_banner.visible = true
	else:
		_pause_banner.visible = false


func note(text: String) -> void:
	if _ticker != null:
		_ticker.push(text)
	print("PG: ", text)


func _ticker_line(e) -> void:
	var d: Dictionary = e.data
	var bits: Array = [String(e.name)]
	for key in ["reason", "actor", "target", "to", "item", "outcome",
			"object", "area", "station", "quest"]:
		if d.has(key) and str(d[key]) != "":
			bits.append(str(d[key]).replace("actor.", "").replace("ability.", "")
				.replace("item.", "").replace("cre.", ""))
	note("[%d] %s" % [int(e.tick), " ".join(bits)])


func _tick_map_feed() -> void:
	var leader := leader_actor()
	if leader == null or map_svc == null or _map_overlay == null:
		return
	var area := String(ws.world.current_area)
	# the WHOLE party's positions ride the service (the minimap draws
	# companions too; the full map shares them, one datasource)
	for a in sim.actors:
		if a.is_party() and not a.dead:
			map_svc.set_party_position(area, String(a.id), a.position)
	_map_overlay.area_name = area.replace("spire.", "")
	if _minimap == null:
		return
	# r54/D-163: the SAME snapshot feeds the corner minimap (one
	# datasource, AC-9.7); the side-channel carries what the service
	# doesn't (leader yaw, the currently perceived hostiles' positions,
	# the discovered objects' positions)
	# the perceived list is MUTUAL phase-3 perception (a hostile shows
	# on the minimap only while a party member SEES or HEARS it — a dot
	# breaking LOS breaks, no radar through walls, AC-9.7)
	var hostiles_now: Dictionary = {}
	for a in sim.actors:
		if a.is_party() or a.dead or a.downed:
			continue
		for p in sim.actors:
			if not p.is_party() or p.dead or p.downed:
				continue
			if p.perceived.has(String(a.id)):
				hostiles_now[String(a.id)] = a.position
				break
	map_svc.set_perceived(area, hostiles_now.keys())
	var objects_feed: Dictionary = {}
	for iid in ws.interaction.discovered:
		if not bool(ws.interaction.discovered.get(iid, false)):
			continue
		var obj: Dictionary = ws.interaction.interactables.get(iid, {})
		if obj.is_empty() or String(obj.get("kind", "")) == "NPC":
			continue
		objects_feed[iid] = {"pos": obj.get("position", Vector3.ZERO),
			"kind": String(obj.get("kind", ""))}
	var cam3 := cam as Camera3D
	var fwd := -cam3.global_transform.basis.z if cam3 != null else Vector3.FORWARD
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	# the room the leader STANDS IN becomes visited (the honest fog —
	# never the whole area on entry)
	var my_room := _room_containing(area, leader.position)
	if my_room != "":
		map_svc.visit_room(area, my_room)
	_map_overlay.snap = map_svc.snapshot(area, _room_outlines(area))
	_minimap.snap = _map_overlay.snap
	_minimap.area_name = _map_overlay.area_name
	_minimap.feed = {
		"leader_id": leader_id(),
		"leader_yaw": atan2(fwd.x, fwd.z),
		"hostiles": hostiles_now,
		"objects": objects_feed}


func _room_containing(area_id: String, p: Vector3) -> String:
	# the nav room whose rect contains the point (rooms are axis-aligned
	# boxes in the nav graph; the first hit wins — rooms never overlap)
	for r in ws.world.areas.get(area_id, {}).get("nav_graph", {}).get("rooms", []):
		var c: Vector3 = r["center"]
		var s: Vector3 = r["size"]
		if absf(p.x - c.x) <= s.x * 0.5 and absf(p.z - c.z) <= s.z * 0.5:
			return String(r["id"])
	return ""


func _room_outlines(area_id: String) -> Dictionary:
	var out: Dictionary = {}
	for r in ws.world.areas.get(area_id, {}).get("nav_graph", {}).get("rooms", []):
		out[String(r["id"])] = {"center": r["center"], "size": r["size"]}
	return out




