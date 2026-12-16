# hud_root.gd — the HUD composition root (Ch9 §2; D-69's pause tree consumer)
# Owns the projection state: what the events SAID (values) and what the bars
# SHOW (lerp targets). Zero authoritative state (AC-9.1): everything here is
# derived from the event stream; a rebuild from a replayed stream is identical.
# Widgets are Control nodes drawn flat (KotOR rectangular honesty, D-11);
# layout is anchor-based (Ch9 §13) — no fixed pixel containers.
extends CanvasLayer

const FB_UI_07 := 0.15   # HUD lerp duration (bible §7; FeelConstants at runtime)

var projections: Dictionary = {}      # actor_id -> {vp_frac, max_vp, battery, stance, downed, level, name, pending_picks}
var lerp_state: Dictionary = {}      # actor_id -> {shown_vp_frac, shown_battery}
var selection: StringName = &""      # presentation-local (Ch2 §9: sim knows only intents)
var in_combat: bool = false
var log_lines: Array = []            # Ch2 §12 combat log (tick-stamped)
var journal = null                   # journal_service (Phase 11 projection)
var quickbar = null                  # quickbar_service (D-68 page swap)
var hud_active: bool = true

signal projection_built

func _ready() -> void:
    set_process(true)

func apply_event(event_name: String, data: Dictionary, tick: int) -> void:
    # The single entry point: an event arrives, projections update, widgets
    # read projections + lerp_state on their own draw (the value is the event;
    # the lerp is cosmetic — AC-9.3).
    match event_name:
        "party_changed":
            for id in data.get("active", []):
                _ensure(String(id))
        "action_resolved":
            var target_id := String(data.get("target", ""))
            if target_id != "" and data.has("post_vp"):
                # post_vp + killed flag; the vp_frac projection needs max —
                # tracked on build; for hostiles without a bar, log-only
                if projections.has(target_id) and projections[target_id].has("max_vp"):
                    var mx: int = projections[target_id]["max_vp"]
                    if mx > 0:
                        projections[target_id]["vp_frac"] = float(data["post_vp"]) / float(mx)
        "downed":
            _ensure(String(data.get("actor", "")))
            if projections.has(String(data.get("actor", ""))):
                projections[String(data["actor"])]["downed"] = true
        "revived":
            if projections.has(String(data.get("actor", ""))):
                projections[String(data["actor"])]["downed"] = false
                projections[String(data["actor"])]["vp_frac"] = 0.25
        "battery_changed":
            var b_id := String(data.get("actor", ""))
            if projections.has(b_id):
                projections[b_id]["battery"] = int(data.get("segments", data.get("to", 6)))
        "stance_changed":
            var s_id := String(data.get("actor", ""))
            if projections.has(s_id):
                projections[s_id]["stance"] = int(data.get("to", 0))
        "leader_switched":
            var l_id := String(data.get("to", ""))
            if projections.has(l_id):
                for k in projections:
                    projections[k]["is_leader"] = (String(k) == l_id)
            # D-68: the quickbar page swaps with the leader (Tab parity)
            if quickbar != null:
                quickbar.set_active(l_id)
        "level_up":
            var lv_id := String(data.get("actor", ""))
            if projections.has(lv_id):
                projections[lv_id]["pending_picks"] = int(data.get("picks_pending", 0))
        "xp_gained":
            var x_id := String(data.get("actor", ""))
            if projections.has(x_id) and not projections[x_id].has("seen_xp"):
                projections[x_id]["seen_xp"] = 0
            if projections.has(x_id):
                projections[x_id]["seen_xp"] = int(projections[x_id].get("seen_xp", 0)) + int(data.get("amount", 0))
        "combat_started":
            in_combat = true
        "combat_ended":
            in_combat = false
        _:
            pass
    # the Journal projection rides the same flush (quest states, AC-9.8)
    if journal != null:
        journal.apply_event(event_name, data, tick)
    # combat log (Ch2 §12): tick-stamped, TLK-shaped lines
    var line := _log_line(event_name, data, tick)
    if line != "":
        log_lines.append(line)
        if log_lines.size() > 200:
            log_lines.pop_front()

func seed_actor(id: String, display: String, vp: int, max_vp: int, battery: int,
                stance: int, is_leader: bool, level: int) -> void:
    # The composition root seeds from read-only queries ONCE (roster build);
    # after that, events only. A bar rebuilt from a replayed stream matches.
    projections[id] = {
        "name": display, "vp_frac": float(vp) / float(maxi(1, max_vp)),
        "max_vp": max_vp, "battery": battery, "stance": stance,
        "downed": vp <= 0, "is_leader": is_leader, "level": level,
        "pending_picks": 0, "seen_xp": 0,
    }
    lerp_state[id] = {"shown_vp_frac": float(vp) / float(maxi(1, max_vp)),
                      "shown_battery": battery}

func _ensure(id: String) -> void:
    if id == "" or projections.has(id):
        return
    projections[id] = {"name": id, "vp_frac": 1.0, "max_vp": 1, "battery": 6,
                        "stance": 0, "downed": false, "is_leader": false,
                        "level": 1, "pending_picks": 0, "seen_xp": 0}
    lerp_state[id] = {"shown_vp_frac": 1.0, "shown_battery": 6}

func _process(delta: float) -> void:
    if not hud_active:
        return
    # the FB-UI-07 lerp: shown values chase event values over 0.15 s
    var t: float = delta / FB_UI_07 if FB_UI_07 > 0 else 1.0
    t = clampf(t, 0.0, 1.0)
    for id in projections:
        var p: Dictionary = projections[id]
        var l: Dictionary = lerp_state.get(id, {"shown_vp_frac": p["vp_frac"], "shown_battery": p["battery"]})
        l["shown_vp_frac"] = lerpf(float(l["shown_vp_frac"]), float(p["vp_frac"]), t)
        l["shown_battery"] = lerpf(float(l["shown_battery"]), float(p["battery"]), t)
        lerp_state[id] = l

func shown_vp_frac(id: String) -> float:
    return float(lerp_state.get(id, {}).get("shown_vp_frac", 1.0))

func shown_battery(id: String) -> int:
    return int(round(float(lerp_state.get(id, {}).get("shown_battery", 6.0))))

func _log_line(event_name: String, data: Dictionary, tick: int) -> String:
    # Ch2 §12 format: [t042 r21] actor.ability -> target :: MOS m, TIER, d dmg
    match event_name:
        "action_resolved":
            var check: Dictionary = data.get("check", {})
            return "[%d] %s -> %s :: MOS %s, %s, %d dmg" % [
                tick, str(data.get("actor", "?")),
                str(data.get("target", "?")),
                str(check.get("margin", "?")), str(check.get("tier", "?")),
                int(data.get("damage", 0))]
        "battery_changed":
            return "[%d] %s battery -> %d/6" % [tick, str(data.get("actor", "?")), int(data.get("to", 0))]
        "arming_changed":
            return "[%d] %s %s ARMED" % [tick, String(data.get("actor", "?")), String(data.get("ability", "?"))]
        "intent_rejected":
            return "[%d] rejected %s (%s)" % [tick, String(data.get("ability", "?")), str(data.get("reason", "?"))]
        "combat_started":
            return "[%d] combat started (%s)" % [tick, str(data.get("reason", "?"))]
        "combat_ended":
            return "[%d] combat ended: %s" % [tick, str(data.get("outcome", "?"))]
        "kill_credit":
            return "[%d] %s killed %s" % [tick, str(data.get("killer", "?")), str(data.get("victim", "?"))]
        _:
            return ""
