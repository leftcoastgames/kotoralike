# journal_service.gd — the Journal's projection (Ch9 §8): quest states from
# the `journal_updated` event stream, never raw ChoiceMemory flags (those
# stay debug — AC-9.8). The HUD owns this; it performs zero sim writes.
extends RefCounted

var quests: Dictionary = {}        # quest id -> latest entry number
var feed: Array = []               # [{quest, entry, tick}] in arrival order

func apply_event(event_name: String, data: Dictionary, tick: int) -> void:
    if event_name != "journal_updated":
        return
    var quest := String(data.get("quest", ""))
    if quest == "":
        return
    var entry := int(data.get("entry", 0))
    quests[quest] = entry
    feed.append({"quest": quest, "entry": entry, "tick": tick})

func quest_states() -> Dictionary:
    return quests.duplicate(true)

func reset() -> void:
    quests.clear()
    feed.clear()
