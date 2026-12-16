# lint_runner.gd — the one lint gate, seed (spec Chapter 16 §8; D-133)
# Game-repo home: tools/ci/lint_runner.gd. Every lint set the machine chapters
# defined aggregates into ONE CI run with ONE report — content fails closed,
# and there is no "content warning" tier: a lint failure blocks the pack build
# exactly the way a failing test blocks the engine.
class_name LintRunner
extends RefCounted

# The register: every set by source chapter. A set missing from this list is
# itself a lint failure (the register must stay in lockstep with the specs).
const LINT_SETS := {
	"ch5":  ["dm_export_100pct_per_locale", "no_concatenated_strings", "dialog_tags_closed",
	         "watch_grammar_only", "choice_ids_resolve"],
	"ch7":  ["tooltips_constructible_from_fields", "icon_refs_ride_item_ids",
	         "reaction_triggers_valid", "license_flags_resolvable"],
	"ch8":  ["analog_stack_ref_integrity", "spawn_rings_in_bounds", "leashes_in_bounds",
	         "trigger_targets_exist"],
	"ch9":  ["focus_orders_authored_and_versioned", "tooltip_keys_complete",
	         "layout_refs_resolve"],
	"ch10": ["narration_templates_both_profiles_full_catalog", "fail_forward_scoped_required_paths",
	         "party_pool_speaker_warnings", "prompt_text_keys_exist"],
	"ch11": ["camera_style_refs_resolve", "cam_tags_valid", "room_overlays_within_area"],
	"ch12": ["cutscene_step_vocabulary_closed", "marks_navmesh_reachable",
	         "non_skippable_justified", "terminator_targets_valid"],
	"ch13": ["pack_manifests_complete", "golden_saves_load_through_migrations"],
	"ch14": ["sequence_ids_resolve", "choreo_ids_resolve", "hook_vocabulary_closed",
	         "anim_tags_resolve"],
	"ch15": ["cue_ids_resolve", "earcone_narration_pairs_complete", "loudness_parity_gates",
	         "music_state_refs_resolve"],
}

# Chapter 16's own sets ride the same runner (D-132/D-134/D-136/D-137, and R19's
# D-139…D-141): content-is-data, id stability, import stations, the legal ledger,
# and the credits system's two sets.
const PIPELINE_SETS := {
	"ch16": ["no_business_logic_in_packs", "unknown_id_or_tag_anywhere_fails",
	         "save_visible_ids_enumerable", "renames_need_migration_fixture",
	         "import_stations_four_of_four", "scene_material_override_is_a_bug",
	         "license_ledger_complete", "zero_ai_generated_player_facing",
	         "no_red_tier_derived_paths",
	         "credits_ledger_row_for_every_player_facing_asset",  # D-139/D-140
	         "credit_shown_narration_templates_both_profiles"],   # D-95 over credits
}

# The ratchets (D-138): the vertical slice is measured by the suite, not vibes.
const RATCHETS := ["golden_save_first_planet_auto", "replay_fork_save_checkpoint",
	"balance_harness_reference_ladder", "wireframe_topology_60_abilities"]

# Fail-closed contract: every set above runs in one report; any FAIL blocks
# the pack build. `warning` is not a severity this runner knows.
func run_all() -> Array:  # -> [LintReport]; report.failed_count == 0 or no pack
	var reports: Array = []
	for set_name in LINT_SETS.keys() + PIPELINE_SETS.keys():
		reports.append(_run_set(set_name))
	for ratchet in RATCHETS:
		reports.append(_run_ratchet(ratchet))
	return reports
