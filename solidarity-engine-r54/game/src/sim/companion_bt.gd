# companion_bt.gd — Ch4 §6 the four-policy companion BT (r22/D-147), pure
# deterministic GDScript (LimboAI binding is the recorded addon spike;
# semantics identical, D-03 rev 2). Priority structure, first branch that
# acts wins the tick:
#   1. PlayerOwnsThisTick -> yield (queue non-empty)
#   2. CombatActive? else exploration follow/idle
#   3. SupportLeg    (SUPPORT)   -> qualifying support item (medpac < 0.90 VP,
#                                  FB-CBT-30; neediest ally) / support battery
#                                  ability when content carries one; else fall
#                                  through to the attack legs
#   4. GrenadierLeg  (GRENADIER) -> grenade stack non-empty: best cluster
#                                  (max enemies in radius, ZERO allies in
#                                  radius — never an ally-covered throw);
#                                  stack empty -> RangedLeg ("until empty,
#                                  otherwise default to ranged")
#   5. RangedLeg     (RANGED)    -> plant feet: the player's target if within
#                                  the band, else nearest in range; none ->
#                                  HOLD FIRE (no claim); MaintainBand
#   6. MeleeLeg      (MELEE)     -> the player's target (highest-threat
#                                  fallback); CloseToEngage; an ARMED
#                                  weaponskill "whenever they arm" (D-147),
#                                  else the basic
# FillBasic CLAIMS the empty slot (never queues); vanishes if the player
# claims first. Policy whitelists (AC-4.5): MELEE — armed weaponskills +
# basic; RANGED — basic; GRENADIER — grenade items + basic when empty;
# SUPPORT — support items/abilities + basic as the last resort. The BT never
# writes the player's queue (D-59) and never touches another actor's queue.
class_name CompanionBT
extends RefCounted

const RANGED_BAND := 10.0     # the outer edge of FB-CBT-28's ~8 m hold band
const GRENADE_RADIUS := 3.0   # FB-CBT-24 default blast radius (cluster metric)
const SUPPORT_VP_FRACTION := 0.90   # FB-CBT-30 (the feel table owns the live value)

# --- the LimboAI driver (D-03 rev 2's port, E-162) ----------------------------------
# default_claim drives the REAL LimboAI tree (content/core/ai/companion_
# policy.tres): one BTPlayer per companion, update_mode = MANUAL (F-23 —
# BTPlayer's default PHYSICS ticking is wrong for a tick-quantized sim),
# exactly one update(delta) per claim fired from phase 4. The tree's
# leaves delegate to the SAME leg functions below — the legs stay the
# proven determinism surface; the tree is the driver, so the claim stream
# is byte-identical (the phase-10/15/18 expectations ARE the parity proof).
const POLICY_TREE := preload("res://content/core/ai/companion_policy.tres")

var _players: Dictionary = {}      # actor_id -> BTPlayer (persistent per companion)
var _host: Node = null              # r52/E-208: the off-stage parent that puts players in a tree during init

func default_claim(actor: SimActor, director: CombatDirector, db = null) -> Variant:
    # Called at phase 4. Returns a claim {ability, target[, kind, stance]} or null.
    var player: BTPlayer = _player_for(actor)
    var bb: Blackboard = player.get_bt_instance().get_blackboard()
    bb.set_var("policy", self)
    bb.set_var("actor", actor)
    bb.set_var("director", director)
    bb.set_var("db", db)
    bb.erase_var("claim")
    player.update(0.05)      # exactly one MANUAL update per tick (F-23)
    var claim: Variant = null
    if _bb_has(bb, "claim"):
        claim = bb.get_var("claim")
    return claim if claim is Dictionary else null

func _player_for(actor: SimActor) -> BTPlayer:
    # one persistent BTPlayer per companion (the ACTIVE tree the spec's
    # lifecycle rules ride: active = false suspends, restart() re-plans)
    var key := String(actor.id)
    if _players.has(key):
        return _players[key]
    # r52/E-208: the BTPlayer must be IN A TREE when the tree's leaves
    # resolve agent paths (get_path() on an orphan node is the runtime
    # error the editor printed on every tick). The host is created OUT
    # of band — _ensure_host() — and stays in the tree for the policy's
    # whole life; players enter it for init only, then leave: the player
    # is a headless driver, never rendered.
    _ensure_host()
    var player: BTPlayer = BTPlayer.new()
    player.behavior_tree = POLICY_TREE
    player.update_mode = BTPlayer.UpdateMode.MANUAL
    player.agent_node = ^"."
    _host.add_child(player)
    player.set_scene_root_hint(_host)
    player._initialize_bt()
    _host.remove_child(player)
    _players[key] = player
    return player

func _ensure_host() -> void:
    # r52/E-208: the off-stage parent. Added to the ROOT directly if no
    # parent yet (the sim binds before the scene is composed in some
    # tests — a plain add_child works there because the root exists the
    # moment the main loop does).
    if is_instance_valid(_host) and _host.is_inside_tree():
        return
    if is_instance_valid(_host):
        _host.free()
    _host = Node.new()
    _host.name = "CompanionBTPlayers"
    var root: Node = (Engine.get_main_loop() as SceneTree).root
    if root != null:
        root.add_child(_host)

func _bb_has(bb: Blackboard, key: String) -> bool:
    return bb.has_var(StringName(key))

func dispose() -> void:
    # frees the BTPlayer nodes (the RefCounted policy itself dies with its
    # last reference; the players are Nodes and need explicit freeing)
    for player in _players.values():
        player.free()
    _players.clear()
    if is_instance_valid(_host):
        _host.queue_free()
    _host = null

# --- the condition helpers the tree's guards call ------------------------------------
# (thin reads over the same state default_claim's match read — the tree
# reproduces the hand-rolled control flow exactly)

func check_queue_empty(actor: SimActor, _director: CombatDirector) -> bool:
    return actor.queue.size() == 0     # 1. PlayerOwnsThisTick -> yield

func check_in_combat(_actor: SimActor, director: CombatDirector) -> bool:
    return director.in_combat          # 2. exploration: follow/idle (Phase 4 world)

func check_is_enemy(actor: SimActor, _director: CombatDirector) -> bool:
    return not actor.is_party()

func check_stance_support(actor: SimActor, _director: CombatDirector) -> bool:
    return actor.stance == SimDefs.Stance.SUPPORT

func check_stance_grenadier(actor: SimActor, _director: CombatDirector) -> bool:
    return actor.stance == SimDefs.Stance.GRENADIER

func check_stance_ranged(actor: SimActor, _director: CombatDirector) -> bool:
    return actor.stance == SimDefs.Stance.RANGED

func _grenadier_leg(actor: SimActor, director: CombatDirector, _db = null) -> Variant:
    # D-147: "use grenades until empty, otherwise default to ranged."
    # Empty stack -> the ranged leg. Stack with NO safe cluster (every
    # throw would catch an ally) -> HOLD the grenade: never friendly
    # fire by policy, never a wasted basic into the scrum.
    if _grenadier_stack(actor) <= 0:
        return _ranged_leg(actor, director)
    var target := _grenadier_target(actor, director)
    if target == null:
        return null
    return {"ability": "item.frag_grenade", "target": String(target.id),
            "stance": "GRENADIER"}

# ---- leg 3: SUPPORT ---------------------------------------------------------------
func _support_leg(actor: SimActor, director: CombatDirector, db = null) -> Variant:
    # D-147: "spam support abilities and use support items under
    # item-type-specific conditions… only attack enemies if no qualifying
    # support ability or item usage is available". Order (E-160, r40 —
    # content now carries support batteries): REVIVE battery first (a downed
    # ally is the deepest need — medpacs cannot), then the medpac item leg
    # (consumables before tempo), then the heal battery. The item leg reads
    # the medical family's condition: any ally below FB-CBT-30 (0.90 VP),
    # neediest first.
    var has_medpac: bool = actor.inventory != null \
        and actor.inventory.count_of("party", "item.medpac") > 0
    var neediest: SimActor = null
    var neediest_frac: float = 1.0
    for a in director.actors:
        if not a.is_party() or a.dead or a.downed or a.id == actor.id:
            continue
        var frac: float = float(a.vp) / float(max(a.max_vp, 1))
        if frac < SUPPORT_VP_FRACTION and frac < neediest_frac:
            neediest = a
            neediest_frac = frac
    if db != null:
        var rev_claim: Variant = _support_battery_claim(actor, director, db, true)
        if rev_claim != null:
            return rev_claim
        # heal battery only when no medpac qualifies (items first — the
        # battery is the tempo resource, saved for the medpac-less moment)
        if not has_medpac or neediest == null:
            var heal_claim: Variant = _support_battery_claim(actor, director, db, false)
            if heal_claim != null:
                return heal_claim
    if neediest == null or not has_medpac:
        return null
    return {"kind": "use_item", "ability": "item.medpac",
            "target": String(neediest.id), "stance": "SUPPORT"}

func _support_battery_claim(actor: SimActor, director: CombatDirector, db, revive: bool) -> Variant:
    # the qualifying support battery scan (E-160): learned + gear-granted
    # abilities, battery type, no damage, HEAL/REVIVE effects; battery FULL;
    # a valid target (downed ally for REVIVE, < FB-CBT-30 for HEAL). Stable:
    # sorted ability ids, neediest by fraction then id.
    if not actor.battery.is_full():
        return null
    var ids: Array = []
    for ab in actor.learned:
        ids.append(String(ab))
    for ab in actor.weaponskills():
        if not ids.has(String(ab)):
            ids.append(String(ab))
    ids.sort()
    for aid in ids:
        var ability: Variant = db.resolve(StringName(aid))
        if ability == null or not (ability is AbilityData):
            continue
        var a: AbilityData = ability
        if a.type != AbilityData.Type.BATTERY or a.damage != null:
            continue
        var has_kind := false
        for eff in a.effects:
            if eff == null:
                continue
            if revive and eff.kind == EffectData.Kind.REVIVE:
                has_kind = true
            elif not revive and eff.kind == EffectData.Kind.HEAL:
                has_kind = true
        if not has_kind:
            continue
        if revive:
            for ally in director.actors:
                if ally.is_party() and ally.downed and not ally.dead and ally.id != actor.id:
                    return {"ability": aid, "target": String(ally.id), "stance": "SUPPORT"}
        else:
            var best: SimActor = null
            var best_frac: float = 1.0
            for ally in director.actors:
                if not ally.is_party() or ally.dead or ally.downed or ally.id == actor.id:
                    continue
                var frac: float = float(ally.vp) / float(max(ally.max_vp, 1))
                if frac < SUPPORT_VP_FRACTION and frac < best_frac:
                    best = ally
                    best_frac = frac
            if best != null:
                return {"ability": aid, "target": String(best.id), "stance": "SUPPORT"}
        # this ability's kind had no valid target — try the next ability
        continue
    return null

# ---- leg 4: GRENADIER --------------------------------------------------------------
func _grenadier_stack(actor: SimActor) -> int:
    # the party's grenade count — 0 when the inventory service isn't wired
    # (bare harness sims: the policy reads as empty and runs the ranged leg)
    if actor.inventory == null:
        return 0
    return actor.inventory.count_of("party", "item.frag_grenade")

func _grenadier_target(actor: SimActor, director: CombatDirector) -> SimActor:
    # D-147: "from the enemies in combat, pick the one that is the best
    # target for a grenade". Best target = the hostile maximizing
    # enemies-covered with ZERO allies in the blast radius (friendly fire is
    # ON, FB-CBT-25 — never throw at a cluster an ally stands in). Stable:
    # max covered, tie by actor id. Null = no safe cluster (hold).
    var best: SimActor = null
    var best_covered: int = -1
    for h in director.actors:
        if h.is_party() or h.dead or h.downed:
            continue
        var covered: int = 0
        var allies_in_blast: int = 0
        for o in director.actors:
            if o.dead or o.downed or o.id == h.id:
                continue
            if o.position.distance_to(h.position) <= GRENADE_RADIUS:
                if o.is_party():
                    allies_in_blast += 1
                else:
                    covered += 1
        if allies_in_blast > 0:
            continue
        if covered > best_covered or (covered == best_covered and best != null
                and String(h.id) < String(best.id)):
            best = h
            best_covered = covered
    return best

# ---- leg 5: RANGED -----------------------------------------------------------------
func _ranged_leg(actor: SimActor, director: CombatDirector, _db = null) -> Variant:
    # D-147: "plant feet and shoot at targets in range" — the player's target
    # if within the band and LOS-range, else the nearest hostile in range;
    # NO target in range -> hold fire (no claim — the policy never chases).
    # (The player-target preference is a PARTY affordance: an enemy running
    # this leg must never "close on the player's target" — that used to be
    # the mook attacking itself.)
    var target: SimActor = null
    if actor.is_party():
        target = _player_target_in_range(actor, director)
    if target == null:
        target = _nearest_hostile_in_range(actor, director)
    if target == null:
        return null
    _maintain_band(actor, target, director)
    return {"ability": "ability.basic_strike", "target": String(target.id),
            "stance": "RANGED"}

# ---- leg 6: MELEE -------------------------------------------------------------------
func _melee_leg(actor: SimActor, director: CombatDirector, _db = null) -> Variant:
    # D-147: "close with the opponent the player is targeting" (enemies and
    # no-player-target fall back to highest threat) "and use melee abilities
    # whenever they arm" — an ARMED weaponskill claims before the basic.
    # The player-target preference is PARTY-only (see _ranged_leg).
    var target: SimActor = null
    if actor.is_party():
        target = _player_target(actor, director)
    if target == null:
        var tid: StringName = actor.threat.select(director._positions())
        if tid != StringName(""):
            target = director._by_id(tid)
    if target == null:
        return null
    _close_to_engage(actor, target, director)
    var armed_ws := _first_armed_weaponskill(actor)
    if armed_ws != "":
        return {"ability": armed_ws, "target": String(target.id), "stance": "MELEE"}
    return {"ability": "ability.basic_strike", "target": String(target.id),
            "stance": "MELEE"}

# ---- shared helpers ---------------------------------------------------------------

func _player_target(actor: SimActor, director: CombatDirector) -> SimActor:
    # "the opponent the player is targeting" — the LEADER's current_target
    # (set by attack intents, cleared by disengage), living and targetable.
    for a in director.actors:
        if a.is_party() and a.is_leader_flag:
            if a.current_target != StringName(""):
                var t := director._by_id(a.current_target)
                if t != null and not t.dead and not (t.downed and t.is_party()):
                    return t
            break
    return null

func _player_target_in_range(actor: SimActor, director: CombatDirector) -> SimActor:
    var t := _player_target(actor, director)
    if t != null and actor.position.distance_to(t.position) <= RANGED_BAND:
        return t
    return null

func _nearest_hostile_in_range(actor: SimActor, director: CombatDirector) -> SimActor:
    var best: SimActor = null
    var best_d: float = RANGED_BAND
    for a in director.actors:
        if a.is_party() or a.dead or a.downed:
            continue
        var d: float = actor.position.distance_to(a.position)
        if d <= best_d:
            best = a
            best_d = d
    return best

func _first_armed_weaponskill(actor: SimActor) -> String:
    # D-147 "whenever they arm": the armed set only ever contains the actor's
    # weaponskills (the arming evaluator arms weaponskills only), so the scan
    # IS the whitelist. Stable: sorted ability ids.
    var ids: Array = []
    for k in actor.armed.keys():
        if bool(actor.armed[k]):
            ids.append(String(k))
    ids.sort()
    return ids[0] if ids.size() > 0 else ""

func _maintain_band(actor: SimActor, target: SimActor, director: CombatDirector) -> void:
    # FB-CBT-28 ~8 m band: back off if closed on, step up if left behind.
    var d: float = actor.position.distance_to(target.position)
    if d < 6.0:
        var away: Vector3 = (actor.position - target.position).normalized()
        actor.nav_target = actor.position + away * 2.0
    elif d > 10.0:
        actor.nav_target = target.position

func _close_to_engage(actor: SimActor, target: SimActor, director: CombatDirector) -> void:
    if actor.position.distance_to(target.position) > 2.0:
        actor.nav_target = target.position
