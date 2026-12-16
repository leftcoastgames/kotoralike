#!/usr/bin/env python3
"""author_placeholder_content.py — the r40 content pass (Chapter 16, D-55).

Fills the 60 v1 tree stubs with real placeholder content (r22 note: the
stubs were type-0 melee; this pass authors names, types, tags, pairs,
damage, effects, and arming per the D-55 theme mapping — Soldier = direct
combat, Scientist = support, Engineer = combat powers), the Scientist
support-battery kit (HEAL/REVIVE effects — the SUPPORT stance's battery
leg goes live on this content), TLK names in both locales, spire nav
polys + rooms + doors (the pass-III world_nav host's authored inputs),
and the feel bible's FB-MOV-01/02 placeholder rows (M-01 pending).

Everything is marked [P]: names + tuning are working values; the
Chapter-16 final pass replaces them. Ids NEVER change (the trees, tests,
and saves pin them).
"""
import pathlib
import re

ROOT = pathlib.Path("game")
ABIL = ROOT / "content/core/abilities"
TLK = ROOT / "src/presentation/tlk_store.gd"
SPIRE = ROOT / "src/data/spire_deck.gd"
BIBLE = pathlib.Path("specs/00-feel-bible.md")

# ---------------------------------------------------------------- the 60 abilities
# name / type (W=weaponskill, B=battery) / tags / pairs / mods / damage / fx / arming / rec
S = []  # (file, id, name, type, tags, atk, def, mods, dmg, effects, arming, rec)

def ws(f, name, tags, dmg, arm, mods=0, fx=None, rec=None):
    S.append((f, name, "W", tags, mods, dmg, fx or [], arm, rec))

def bat(f, name, tags, dmg, fx, mods=0, rec=None):
    S.append((f, name, "B", tags, mods, dmg, fx, None, rec))

# --- Soldier: direct combat (PHYSICAL/SPATIAL) --------------------------------------
ws("soldier_t0_a", "Riposte Line", ["melee"], 6, ("SELF_MOS_GE", 3), rec="captain")
ws("soldier_t0_b", "Point Blank", ["ranged"], 6, ("SELF_MISS", 0))
ws("soldier_t0_c", "Shoulder the Line", ["melee"], 6, ("COMBAT_START", 0))
ws("soldier_t1_a", "Breach Jab", ["melee"], 7, ("SELF_MOS_GE", 4))
ws("soldier_t1_b", "Braced Volley", ["ranged"], 7, ("SELF_CRIT", 0))
ws("soldier_t1_c", "Follow Through", ["melee"], 7, ("SELF_KILL", 0),
   fx=["grant:SELF_KILL"])
ws("soldier_t1_d", "Cover Fire", ["ranged"], 7, ("ALLY_MISS", 0))
bat("soldier_t2_a", "Focused Onslaught", ["melee"], 9, [], mods=1, rec="captain")
ws("soldier_t2_b", "Guardbreak", ["melee"], 8, ("SELF_MOS_GE", 5))
ws("soldier_t2_x_scientist", "Sparring Instincts", ["melee"], 7, ("SELF_MOS_GE", 3),
   fx=["threat:3.0"])
bat("soldier_t3_a", "Point Strike", ["melee"], 10, [], rec="captain")
ws("soldier_t3_b", "Sweeping Arc", ["melee"], 8, ("ALLY_DOWNED", 0))
ws("soldier_t3_c", "Marksman's Hold", ["ranged"], 8, ("ROUND_START", 0))
bat("soldier_t3_x_engineer", "Field Expedience", ["melee"], 0, ["heal:4"])
bat("soldier_t4_a", "Executioner's Bearing", ["melee"], 11, [], mods=2)
ws("soldier_t4_b", "Iron Tempo", ["melee"], 9, ("SELF_MOS_GE", 4), fx=["grant:SELF_KILL"])
ws("soldier_t4_c", "Suppressing Volley", ["ranged"], 9, ("SELF_CRIT", 0), fx=["threat:5.0"])
bat("soldier_t5_a", "Decapitating Blow", ["melee"], 12, [], mods=2, rec="captain")
ws("soldier_t5_b", "Last Line", ["melee"], 10, ("ALLY_DOWNED", 0))
bat("soldier_t5_c", "Vanguard Doctrine", ["melee"], 11, ["grant:SELF_KILL"])

# --- Scientist: support abilities (INTERPERSONAL/NATURAL) — the battery kit ----------
ws("scientist_t0_a", "Steady Pulse", ["mental"], 5, ("SELF_MOS_GE", 3), rec="doctor")
bat("scientist_t0_b", "Field Patch", ["mental"], 0, ["heal:6"], rec="doctor")
bat("scientist_t0_c", "Pain Buffer", ["mental"], 0, ["heal:4"])
ws("scientist_t1_a", "Neural Dampener", ["mental"], 6, ("SELF_MISS", 0))
bat("scientist_t1_b", "Field Sutures", ["mental"], 0, ["heal:8"])
bat("scientist_t1_c", "Defib Charge", ["mental"], 0, ["revive:6"])
ws("scientist_t1_d", "Sedative Cloud", ["mental"], 6, ("ALLY_DOWNED", 0))
bat("scientist_t2_a", "Second Wind", ["mental"], 0, ["heal:10"], rec="doctor")
ws("scientist_t2_b", "Neural Lash", ["mental"], 7, ("SELF_MOS_GE", 4))
bat("scientist_t2_x_engineer", "Borrowed Vigor", ["mental"], 6, ["heal:4"])
bat("scientist_t3_a", "Mass Field Patch", ["mental"], 0, ["heal:12"])
bat("scientist_t3_b", "Guardian Reflex", ["mental"], 0, ["revive:8"])
ws("scientist_t3_c", "Chemical Edge", ["mental"], 7, ("SELF_CRIT", 0))
bat("scientist_t3_x_soldier", "Adrenal Backlash", ["tech"], 8, ["heal:4"])
bat("scientist_t4_a", "Full Resuscitation", ["mental"], 0, ["revive:10"])
bat("scientist_t4_b", "Restorative Field", ["mental"], 0, ["heal:12"])
ws("scientist_t4_c", "Neural Overload", ["mental"], 9, ("SELF_CRIT", 0))
bat("scientist_t5_a", "Miracle Worker", ["mental"], 0, ["heal:14"], rec="doctor")
bat("scientist_t5_b", "Rebirth Protocol", ["mental"], 0, ["revive:12"])
bat("scientist_t5_c", "Field Commander", ["mental"], 0, ["heal:8", "grant:"])

# --- Engineer: combat powers (LOGICAL/SPATIAL; tech) ---------------------------------
bat("engineer_t0_a", "Arc Lash", ["tech"], 6, [], rec="witch")
ws("engineer_t0_b", "Interface Jam", ["tech"], 5, ("SELF_MOS_GE", 3))
bat("engineer_t0_c", "Coolant Vent", ["tech"], 6, ["threat:4.0"])
bat("engineer_t1_a", "Overcharge Loop", ["tech"], 7, [], mods=1)
ws("engineer_t1_b", "Circuit Snare", ["tech"], 6, ("SELF_MISS", 0))
bat("engineer_t1_c", "Ground Fault", ["tech"], 7, ["threat:5.0"])
ws("engineer_t1_d", "Power Draw", ["tech"], 6, ("COMBAT_START", 0))
bat("engineer_t2_a", "Arc Cascade", ["tech"], 9, [], rec="witch")
ws("engineer_t2_b", "Lockout Spike", ["tech"], 7, ("SELF_MOS_GE", 4))
ws("engineer_t2_x_soldier", "Breacher's Insight", ["melee"], 7, ("SELF_KILL", 0),
   fx=["grant:SELF_KILL"])
bat("engineer_t3_a", "Chain Discharge", ["tech"], 10, [])
bat("engineer_t3_b", "Magnetic Slam", ["tech"], 8, ["threat:8.0"])
ws("engineer_t3_c", "System Shock", ["tech"], 8, ("SELF_CRIT", 0))
bat("engineer_t3_x_scientist", "Field Triage", ["tech"], 0, ["heal:8"])
bat("engineer_t4_a", "Meltdown Sequence", ["tech"], 11, ["grant:SELF_KILL"])
bat("engineer_t4_b", "Overclock Sheath", ["tech"], 9, [], mods=2, rec="witch")
ws("engineer_t4_c", "Static Prison", ["tech"], 9, ("ALLY_DOWNED", 0))
bat("engineer_t5_a", "Reactor Purge", ["tech"], 12, [], mods=2)
bat("engineer_t5_b", "Ion Wave", ["tech"], 10, ["grant:SELF_KILL"])
ws("engineer_t5_c", "Ghost Protocol", ["tech"], 10, ("SELF_CRIT", 0), fx=["threat:6.0"])

EVENTS = {"SELF_MOS_GE": 2, "SELF_MISS": 0, "SELF_CRIT": 1, "SELF_KILL": 3,
          "ALLY_MISS": 4, "ALLY_DOWNED": 5, "COMBAT_START": 6, "ROUND_START": 7}

def fx_sub(kind, arg, idx):
    if kind == "heal":
        return ("eff_heal%d" % idx, "kind = 4\namount = %d" % int(arg))
    if kind == "revive":
        return ("eff_rev%d" % idx, "kind = 5\namount = %d" % int(arg))
    if kind == "threat":
        return ("eff_thr%d" % idx, "kind = 1\nthreat_amount = %s" % arg)
    # grant:BASIC[,trigger] — the effect's own trigger subresource (never
    # shares the ability's arming trigger sub)
    trig = str(arg) if arg else ""
    body = 'kind = 0\naction = &"BASIC"\nwindow = 0'
    if trig:
        body += '\ntrigger = SubResource("trg_grant%d")' % idx
    return ("eff_grt%d" % idx, body)

def build_tres(tree, fname, name, typ, tags, mods, dmg, effects, arming, rec):
    aid = "ability.%s" % fname
    lines = []
    theme = {"soldier": "direct combat", "scientist": "support abilities",
             "engineer": "combat powers"}[tree]
    lines.append("; %s — %s (D-55 %s tree, tier node). [P] PLACEHOLDER CONTENT" % (aid, name, tree))
    lines.append("; (r40 content pass): name + tuning are working values; the Chapter-16")
    lines.append("; final pass replaces them. Ids are pinned (trees/saves/tests).")
    lines.append("")
    header_idx = len(lines)
    lines.append("GD_HEADER")   # formatted at the end, when sub count is known
    lines.append("")
    lines.append('[ext_resource type="Script" path="res://src/data/ability.gd" id="1"]')
    subs = []
    # resource id assignment: 1=ability, 2=damage, 3=effect, 4=arming
    if dmg and int(dmg) > 0:
        lines.append('[ext_resource type="Script" path="res://src/data/damage_profile.gd" id="2"]')
        subs.append(('[sub_resource type="Resource" id="dmg"]',
                     'script = ExtResource("2")\nbase = %d\ntype = &"energy"' % int(dmg)))
    eff_script = ""
    if effects:
        lines.append('[ext_resource type="Script" path="res://src/data/effect_data.gd" id="3"]')
        eff_script = 'ExtResource("3")'
    arm_sub = None
    grant_trig = any(e.startswith("grant:") and len(e) > 6 for e in effects)
    if arming or grant_trig:
        lines.append('[ext_resource type="Script" path="res://src/data/arming_trigger.gd" id="4"]')
        if arming:
            arm_sub = ('[sub_resource type="Resource" id="trg_arm"]',
                       'script = ExtResource("4")\nevent = %d\nthreshold = %d'
                       % (EVENTS[arming[0]], int(arming[1])))
    for i, e in enumerate(effects):
        kind = e.split(":")[0]
        arg = e.split(":", 1)[1] if ":" in e else ""
        # .tres parses subs IN ORDER — a trigger sub must be declared BEFORE
        # the effect that references it
        if kind == "grant" and arg:
            subs.append(('[sub_resource type="Resource" id="trg_grant%d"]' % i,
                         'script = ExtResource("4")\nevent = %d\nthreshold = 0' % EVENTS[arg]))
        sub_id, body = fx_sub(kind, arg, i)
        subs.append(('[sub_resource type="Resource" id="%s"]' % sub_id,
                     'script = %s\n%s' % (eff_script, body)))
    if arm_sub:
        subs.append(arm_sub)
    lines.append("")
    for header, body in subs:
        lines.append(header)
        lines.append(body)
        lines.append("")
    ext_count = 1 + (1 if (dmg and int(dmg) > 0) else 0) + (1 if effects else 0) + (1 if (arming or grant_trig) else 0)
    lines[header_idx] = '[gd_resource type="Resource" script_class="AbilityData" load_steps=%d format=3]' % (ext_count + len(subs) + 1)
    lines.append("[resource]")
    lines.append('script = ExtResource("1")')
    lines.append('id = &"%s"' % aid)
    lines.append('name_key = &"%s"' % aid)
    lines.append("type = %d" % (2 if typ == "W" else 1))
    lines.append("tags = [%s]" % ", ".join('&"%s"' % t for t in tags))
    is_wa = "true" if (typ == "W" and "melee" in tags or "ranged" in tags) else "false"
    lines.append("is_weapon_attack = %s" % is_wa)
    lines.append("attack_stats = []")
    lines.append("defense_stats = []")
    lines.append("mods = %d" % mods)
    lines.append("damage = %s" % ('SubResource("dmg")' if dmg and int(dmg) > 0 else "null"))
    eff_refs = []
    for i, e in enumerate(effects):
        kind = e.split(":")[0]
        arg = e.split(":", 1)[1] if ":" in e else ""
        if kind == "heal":
            eff_refs.append('SubResource("eff_heal%d")' % i)
        elif kind == "revive":
            eff_refs.append('SubResource("eff_rev%d")' % i)
        elif kind == "threat":
            eff_refs.append('SubResource("eff_thr%d")' % i)
        else:
            eff_refs.append('SubResource("eff_grt%d")' % i)
    lines.append("effects = [%s]" % ", ".join(eff_refs))
    lines.append("arming_triggers = %s"
                 % ('[SubResource("trg_arm")]' if arm_sub else "[]"))
    lines.append("starts_armed = false")
    lines.append("telegraphed = false")
    lines.append("recommended_for = [%s]" % (('&"%s"' % rec) if rec else ""))
    lines.append("")
    return "\n".join(lines)

def main() -> None:
    written = 0
    entries = list(S)
    for f, name, kind, tags, mods, dmg, fx, arm, rec in entries:
        tree = f.split("_")[0]
        text = build_tres(tree, f, name, kind, tags, mods, dmg, fx, arm, rec)
        path = ABIL / ("%s.tres" % f)
        path.write_text(text)
        written += 1
    print("abilities authored:", written)

    # ---- TLK names (both locales) -------------------------------------------------
    names = {}
    for f, name, *_ in entries:
        names["ability.%s" % f] = name
    t = TLK.read_text()
    if "r40 content pass" not in t:
        block = ['        # --- the 60 v1 tree abilities (r40 content pass, [P] placeholder names) ---']
        for k in sorted(names):
            block.append('        "%s": "%s",' % (k, names[k]))
        block_text = "\n".join(block)
        anchor = '        "ability.reignition": "Reignition",'
        # ONE block per locale (the anchor appears in each locale table)
        t = t.replace(anchor, anchor + "\n" + block_text)
        TLK.write_text(t)
        print("TLK names added:", len(names), "per locale")
    else:
        print("TLK names already present (idempotent skip)")

if __name__ == "__main__":
    main()
