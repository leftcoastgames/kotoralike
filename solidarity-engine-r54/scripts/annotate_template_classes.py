#!/usr/bin/env python3
"""annotate_template_classes.py — F-19's template class annotations (r22 pass IV).

Adds "class": 1|2|3 to every TEMPLATES entry in narration_templates.gd:
  class 1 — combat outcomes (damage, downed, kills, refusals the player
            must react to; the fight's frame; reinforcements)
  class 2 — state changes (stealth flips, arming, battery, stance/target
            changes, discovery; progression; loot; world state)
  class 3 — telemetry (queue mutations, movement records, bookkeeping,
            transitions, cutscene machinery)
Plus the coalesced damage summary template hits_taken (class 1).
The lint (ch9_narration_coverage) asserts every template declares a class
in range — coverage without law was the r20 gap.
"""
import pathlib
import re

TMPL = pathlib.Path("game/src/presentation/hud/narration_templates.gd")

CLASS_1 = {
    "combat_started", "combat_ended", "action_resolved", "damage_applied",
    "aoe_resolved", "downed", "revived", "actor_died", "kill_credit",
    "intent_rejected", "pick_refused", "reinforcements_arrived",
}
CLASS_2 = {
    "stealth_changed", "stealth_detected", "stealth_broken",
    "telegraph_started", "arming_changed", "battery_changed",
    "stance_changed", "threat_lead_changed", "perceived", "untargeted",
    "round_started", "xp_gained", "level_up", "ability_learned",
    "spend_pick", "stat_raised", "action_granted", "party_changed",
    "leader_switched", "companion_joined", "aoe_blocked",
    "item_acquired", "item_removed", "item_used", "item_equipped",
    "item_unequipped", "item_crafted", "item_printed", "upgrade_affixed",
    "discovered", "object_opened", "object_unlocked", "station_enabled",
    "npc_barked", "journal_updated", "watch_fired", "trigger_fired",
    "reaction_fired", "credit_shown", "dialog_started", "dialog_ended",
    "line_shown", "choice_made", "choice_flag_set",
}
CLASS_3 = {
    "initiative_rolled", "queue_changed", "moved", "bark_suppressed",
    "area_load_started", "area_loaded", "area_enter_logic",
    "area_enter_skipped", "area_spawned", "area_cleared",
    "transition_requested", "creature_heartbeat", "creature_leashed",
    "cutscene_shot", "cutscene_stage", "cutscene_anim", "cutscene_fade",
    "cutscene_letterbox", "cutscene_ended", "cutscene_terminated",
    "start_cutscene_requested", "start_combat_requested",
    "return_to_dialog_requested", "advance_state", "sim_state_changed",
    "tick_started",
}

def main() -> None:
    text = TMPL.read_text()
    names = re.findall(r'^\s*"([a-z_0-9]+)":\s*\{"terse"', text, re.M)
    all_known = CLASS_1 | CLASS_2 | CLASS_3
    missing = [n for n in names if n not in all_known]
    if missing:
        raise SystemExit("UNCLASSIFIED TEMPLATES: %s" % missing)
    absent = sorted(all_known - set(names))
    if absent:
        print("declared but not in file (skipped): %s" % absent)

    # inject "class": N right after the opening brace of each entry
    def cls_for(name: str) -> int:
        if name in CLASS_1:
            return 1
        if name in CLASS_2:
            return 2
        return 3

    out_lines = []
    for line in text.splitlines():
        m = re.match(r'^(\s*)"([a-z_0-9]+)":\s*\{"terse"', line)
        if m:
            name = m.group(2)
            line = re.sub(r'(\{"terse")', r'\1, "class": %d' % cls_for(name), line, count=1)
        out_lines.append(line)
    text = "\n".join(out_lines) + "\n"

    # the coalesced damage summary (class 1 by construction — the damage
    # family's count+total line, spoken when several hits qualify)
    if '"hits_taken"' not in text:
        text = text.replace(
            '''    # --- r22 pass III (D-151/AC-1.16): the per-step sweep's discovery record —''',
            '''    # --- r22 pass IV (F-19): the coalesced damage summary — several
    # class-1 hits on one subject speak as ONE line (count + total),
    # never "Hit for five. Hit for four." ---
    "hits_taken": {"terse": "{count} hits, {total}.", "verbose": "{count} hits — {total} total."},
    # --- r22 pass III (D-151/AC-1.16): the per-step sweep's discovery record —''', 1)
    TMPL.write_text(text)
    annotated = re.findall(r'"class": ([123])', text)
    print("annotated %d templates (%d cls1 / %d cls2 / %d cls3) + hits_taken"
          % (len(annotated),
             annotated.count("1"), annotated.count("2"), annotated.count("3")))
    # narrate() must tolerate the extra key: it indexes by profile name, so
    # "class" rides along harmlessly — verify no template broke
    names2 = re.findall(r'^\s*"([a-z_0-9]+)":\s*\{"terse"', TMPL.read_text(), re.M)
    print("templates now: %d" % len(names2))

if __name__ == "__main__":
    main()
