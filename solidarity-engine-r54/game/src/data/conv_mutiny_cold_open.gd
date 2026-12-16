# conv_mutiny_cold_open.gd — the mutiny cold open (Ch5 §11, canonical)
# Data-authored conversation: the crew at knifepoint over the Captain's orders;
# three stances, closers, the mutiny_resolved watch's trigger. Structure fixed
# by the spec; text_keys are TLK ids (D-63).
extends Resource

# D-03 rev 2 / E-163: the conversation is authored in Dialogue Manager's
# syntax; the DM compiler builds the resource at runtime and the runtime
# walks it. The bridge still owns the valve (events, gates, pacing) and
# routes the expressions' mutations to real systems via the state adapter.
# Line text = TLK keys (D-63 discipline unchanged); response tags carry the
# Ch5 vocabulary (# if-present:, # gate:); the do-lines are the mutations.
const CONVO := {
    "id": "mutiny_cold_open",
    "source": """
~ root
npc.crew: mutiny_root
- mutiny_opt_loyalist
\tdo set_choice("global", "mutiny.stance", "CHOICE.MUTINY.LOYALIST")
\tdo counter("global", "mutiny.supporters", 1)
\t=> closer_loyalist
- mutiny_opt_rebel
\tdo set_choice("global", "mutiny.stance", "CHOICE.MUTINY.REBEL")
\tdo counter("global", "mutiny.supporters", 1)
\t=> closer_rebel
- mutiny_opt_stand_down
\tdo set_choice("global", "mutiny.stance", "CHOICE.MUTINY.STAND_DOWN")
\t=> closer_stand_down
~ closer_loyalist
npc.crew: mutiny_close_loyalist
~ closer_rebel
npc.crew: mutiny_close_rebel
~ closer_stand_down
npc.crew: mutiny_close_stand_down
""",
}

const MUTINY_ENUM := {"id": "mutiny.stance", "options": [
    "CHOICE.MUTINY.LOYALIST", "CHOICE.MUTINY.REBEL", "CHOICE.MUTINY.STAND_DOWN"]}

const WATCHES := [
    # the opening quest beat: fires on the first tick after Dialog exits
    {"id": "mutiny_resolved", "once": true,
     "when": {"flag": {"scope": "global", "id": "mutiny.resolved"}},
     "effects": [
         {"journal_set": {"quest": "mutiny", "entry": 1}},
         {"xp_award": {"amount": 100, "reason_key": "xp_mutiny_resolved"}},
     ]},
]
