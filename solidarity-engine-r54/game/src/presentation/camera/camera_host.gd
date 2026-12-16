# camera_host.gd — the RENDERED camera rig on Phantom Camera (D-03 rev 2's
# port, E-164). The service (camera_service.gd) stays the pure-math
# decision layer — WHICH shot is live, the layer stack, the framing math;
# THIS host is the render side it always promised: a PhantomCameraHost +
# one PhantomCamera3D per D-98 layer (priority == the layer value, so PC's
# own "highest active priority owns the Camera3D" IS the D-98 stack —
# exactly one owner per frame). The FOLLOW PCam runs FRAMED follow (the
# dead-zone framing the spec wants); transitions between layers tween
# (PhantomCameraHost's native blends). Presentation-only: nothing here
# reads or writes the sim (INV-01 — the phase-20 suite proves it with the
# event-log hash).
class_name CameraHost
extends Node3D

const PhantomCamera3D := preload("res://addons/phantom_camera/scripts/phantom_camera/phantom_camera_3d.gd")
const PhantomCameraHost := preload("res://addons/phantom_camera/scripts/phantom_camera_host/phantom_camera_host.gd")
const CameraService := preload("res://src/presentation/camera/camera_service.gd")

const L_FOLLOW := 1
const L_AREA := 2
const L_COMBAT := 3
const L_DIALOG := 4
const L_CUTSCENE := 5
const L_MANUAL := 6

var service: CameraService = null
var camera: Camera3D = null
var pcam_host: Node = null
var pcams: Dictionary = {}          # layer -> PhantomCamera3D
var _leader: Node3D = null

func _init(p_service: CameraService = null) -> void:
    service = p_service

func setup() -> void:
    # builds the rig: the real camera, PC's host, one PCam per layer.
    # PC's manager singleton registers here when absent (the plugin's
    # autoload does it in-editor/ship; a headless or test scene gets the
    # same registration — idempotent either way)
    _ensure_manager()
    camera = Camera3D.new()
    add_child(camera)
    pcam_host = PhantomCameraHost.new()
    # PC's contract: the host's PARENT is the Camera3D it drives
    # (camera_3d = parent in its _ready) — the host is never a free child
    camera.add_child(pcam_host)
    for layer in [L_FOLLOW, L_AREA, L_COMBAT, L_DIALOG, L_CUTSCENE, L_MANUAL]:
        var pcam: Node = PhantomCamera3D.new()
        pcam.name = "PCam_%d" % layer
        add_child(pcam)               # the PCam re-inits its config on tree
        pcams[layer] = pcam           # entry — configure AFTER add_child
        pcam.priority = 0             # inactive (PC clamps negatives away:
        if layer == L_FOLLOW:          # 0 loses to any owner's layer value)
            # the base layer: dead-zone framing on the leader (D-99 + the
            # spec's "dead-zone framing" requirement — FRAMED follows only
            # when the target tries to leave the zone)
            pcam.follow_mode = 5      # PhantomCamera3D.FollowMode.FRAMED
            pcam.center_on_active = false   # the PUBLIC property — PC's
            # set_is_active() re-seeds its PRIVATE flag from this export on
            # EVERY activation; the r44 private write was clobbered on the
            # conversation-return re-activation and the FRAMED seat fell
            # back to PC's snap-behind-at-target-height (the floor camera,
            # E-183 — the service seats the rig, never PC's default)
        # KotOR cuts (E-185): every layer switch is a hard cut — the host
        # tweens over the NEW pcam's tween_duration (PC's default is 1 s);
        # zero it on all layers. The service's style-parameter blends
        # (tick_blend) still blend; only the layer SWITCH cuts.
        pcam.tween_duration = 0.0
    apply_owner(L_FOLLOW)             # the base state: FOLLOW owns

func _ensure_manager() -> void:
    # PhantomCameraManager: PC's autoload (the plugin registers it on
    # enable). The PCamHost resolves it as an Engine singleton AND as a
    # root child node by name — satisfy both, once.
    const MGR := "PhantomCameraManager"
    const MGR_SCRIPT := "res://addons/phantom_camera/scripts/managers/phantom_camera_manager.gd"
    if not Engine.has_singleton(MGR):
        var mgr: Node = load(MGR_SCRIPT).new()
        mgr.name = MGR
        Engine.register_singleton(MGR, mgr)
        if get_tree() != null and get_tree().root != null:
            if get_tree().root.is_node_ready():
                get_tree().root.add_child(mgr)
            else:
                # during a scene's own _ready the root is busy setting
                # up children and the inline add FAILS - the deferred
                # one lands on the first idle frame (the Engine singleton
                # above already resolves the host's lookup meanwhile)
                get_tree().root.add_child.call_deferred(mgr)

func set_leader(leader: Node3D) -> void:
    # the FOLLOW PCam's follow target (the dead zone tracks the leader)
    _leader = leader
    var pcam: Node = pcams.get(L_FOLLOW)
    if pcam != null and leader != null:
        pcam.follow_target = leader

func apply_owner(layer: int) -> void:
    # the D-98 stack as PC priorities: the owner's PCam takes its layer
    # value (the highest active priority wins — PC's native rule); every
    # other PCam deactivates (-1). Transitions tween via the host.
    for l in pcams.keys():
        var pcam: Node = pcams[l]
        # PC's priorities are non-negative: the owner takes its D-98 layer
        # value (1..6, always positive), every other PCam rests at 0 — the
        # owner always owns, the inactive never compete
        pcam.priority = int(l) if int(l) == layer else 0

func active_layer() -> int:
    # the layer whose PCam owns the camera (the test surface)
    for l in pcams.keys():
        if pcams[l].priority > 0:
            return int(l)
    return 0

func apply_follow(framing: Dictionary) -> void:
    # the service's frame is the SEAT the FOLLOW PCam adopts (the pure layer
    # stays authoritative). PC's FRAMED mode rides the relative offset it
    # held on its first tick — without a seat it keeps whatever spot it
    # booted at (the world origin: the floor-level camera). So: adopt the
    # service's position/orientation, centre the depth band on the service's
    # distance, and mark the PCam's tick seed invalid so the next FRAMED
    # tick adopts THIS seat (r44; see DECISIONS-ENGINE E-175).
    var pcam: Node = pcams.get(L_FOLLOW)
    if pcam == null:
        return
    var cam_pos: Vector3 = framing.get("camera_position", pcam.global_position)
    var look: Vector3 = framing.get("look_at", cam_pos + pcam.global_basis.z)
    var dist: float = cam_pos.distance_to(look)
    pcam.follow_distance = maxf(0.5, dist)
    pcam.dead_zone_depth = Vector2(0.6, 0.6)        # ±0.6 m depth slack
    var dz: float = clampf(dist * 0.18, 0.2, 1.0)
    pcam.dead_zone_width = Vector2(dz, dz)          # the screen window
    if dist > 0.05:
        pcam.global_position = cam_pos
        pcam.look_at(look, Vector3.UP)
    pcam._is_previous_tick_valid = false            # adopt this seat next tick

func apply_dialog_shot(shot: Dictionary) -> void:
    # the DIALOG PCam: the three families' framing (anchor + eye offset +
    # distance). A speaker change cuts HARD (FB-CAM-08): the host's
    # interpolation is bypassed by re-seating the camera directly.
    var pcam: Node = pcams.get(L_DIALOG)
    if pcam == null:
        return
    var anchor: Vector3 = shot.get("anchor", Vector3.ZERO)
    var eye: Vector3 = shot.get("eye_offset", Vector3.ZERO)
    var dist: float = float(shot.get("distance", 2.2))
    if shot.has("lateral"):
        eye = Vector3(float(shot["lateral"]), 0, 0)
    pcam.global_position = anchor + eye + Vector3(0, 0, dist)
    pcam.look_at(anchor, Vector3.UP)
    if bool(shot.get("cut", false)) and camera != null:
        # FB-CAM-08: the only mandatory hard cut — interpolation OFF for
        # one frame (InterpolationMode.IDLE just re-tweens; the honest cut
        # is a snap: the PCam re-seats the camera at its own priority
        # change, and the host's tween is skipped by re-asserting ownership)
        apply_owner(L_DIALOG)

func apply_shot(shot: Dictionary) -> void:
    # the CUTSCENE PCam: the sequencer's free framing
    var pcam: Node = pcams.get(L_CUTSCENE)
    if pcam == null:
        return
    if shot.has("position"):
        pcam.global_position = shot["position"]
    if shot.has("look_at"):
        pcam.look_at(shot["look_at"], Vector3.UP)

func dispose() -> void:
    for l in pcams.keys():
        pcams[l].queue_free()
    pcams.clear()
    if pcam_host != null:
        pcam_host.queue_free()
        pcam_host = null
    if camera != null:
        camera.queue_free()
        camera = null
