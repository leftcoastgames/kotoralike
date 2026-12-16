# cutscene_data.gd — CutsceneData schema seed (spec Chapter 12 §3; D-104)
# Game-repo home: src/data/cutscene_data.gd. Cutscenes are data timelines:
# {id, skippable, steps, marks}. Steps are dictionaries with a CLOSED
# vocabulary (§4): shot / stage / line / anim / fade / letterbox / wait /
# sound / music / vfx / effect / terminator. No script attachment, no
# per-cutscene GDScript (D-03).
# R21 re-derivation (2026-11-23): the r20 export lacked this file; authored from the owning chapter.
# r22 (F-18): the sound/music/vfx step kinds join the closed vocabulary —
# the audio legs resolve through the one cue/music registry (Ch15), never
# timeline-local audio code.
class_name CutsceneData
extends Resource

# The closed step vocabulary (§4) — the declaration the corpus checker and
# the engine's step parser both read (r22: restored from the r20 seed, which
# carried it; the R21 re-derivation had dropped the const).
const KNOWN_KINDS := ["shot", "stage", "line", "anim", "fade", "letterbox",
                      "wait", "sound", "music", "vfx", "effect", "terminator"]

@export var id: StringName            # e.g. &"cutscene.mutiny_opening"
@export var skippable: bool = true    # COLD_OPEN flow content is the one authored false (§5)

# Step vocabulary (§4). Each step is a Dictionary; `when` conditions over
# ChoiceMemory + world state skip steps in the cursor (one timeline, three
# stances — no triplicate files).
#   shot:      {{framing, duration, transition: CUT | BLEND}}
#   stage:     {{actors: [{{who, mark}}]}}
#   line:      {{speaker, text_key | dm_line, vo_ref?, delay}}
#   anim:      {{who, choreo_id}}
#   fade:      {{to: BLACK | CLEAR, hold?}}
#   letterbox: {{on: bool}}
#   wait:      {{duration}}
#   sound:     {{ref, at?}}  — r22 (F-18): positional SFX through the cue registry
#   music:     {{state, transition?}}  — r22: the music state map's vocabulary
#   vfx:       {{ref, at, duration?}}  — r22: presentation-only stage effects
#   effect:    {{effects: [...]}}  — watch-grammar markers
#   terminator: {{exit, ...}} — return_to_dialog{{node}} | start_dialogue{{convo, npc}} |
#                end | start_combat{{encounter}} | transition{{area, entry_point}} |
#                advance_state{{state}}
@export var steps: Array[Dictionary] = []

# Marks are cosmetic named transforms (§7): validated against navmesh
# reachability by lint; relocation happens only via terminator relocate.
@export var marks: Dictionary = {}     # {mark_name: {position, facing}}
