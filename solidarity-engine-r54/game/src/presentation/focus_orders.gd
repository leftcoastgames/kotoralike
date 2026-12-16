# focus_orders.gd — the D-21 authored focus orders: every screen's
# interactive elements in the exact order D-pad/stick follows. Focus is the
# universal cursor (Ch9 §3): exactly one focusable element is focused at all
# times; mouse hover IS focus (FB-UI-06); touch taps focus then activate.
# The ch9_focus_orders lint walks this table — a screen without a
# duplicate-free, non-empty order is an authoring-time defect.
extends RefCounted

# screen id -> ordered element ids. The walk order is authored, never
# layout-derived: the same order the screen reader narrates (D-95 prompt
# reads on change) — one order, three consumers (D-pad, hover, reader).
const ORDERS := {
    # HUD chrome (always live in Exploration/combat)
    "hud_root": ["party_bars", "quickbar", "action_queue_hud", "target_frame", "minimap_toggle"],
    "party_bars": ["portrait_1", "take_control_1", "portrait_2", "take_control_2",
                   "portrait_3", "take_control_3"],
    "action_queue_hud": ["queue_slot_1", "queue_slot_2", "queue_slot_3", "queue_slot_4"],
    "target_frame_hud": ["target_frame", "odds_line"],
    "quickbar": ["quickbar_slot_1", "quickbar_slot_2", "quickbar_slot_3",
                 "quickbar_slot_4", "quickbar_slot_5", "quickbar_slot_6",
                 "quickbar_slot_7"],
    # Esc hub (the eight tabs + root row)
    "esc_hub": ["root_resume", "root_save", "root_load", "root_options", "root_quit",
                "tab_equip", "tab_inventory", "tab_journal", "tab_map",
                "tab_characters", "tab_abilities", "tab_messages", "tab_options"],
    "hub_tabs": ["tab_panel", "tab_close"],
    # conversation / terminal (Ch5 §10 skins)
    "conversation": ["dialog_line", "dialog_option_1", "dialog_option_2",
                     "dialog_option_3", "dialog_option_4", "dialog_option_5"],
    "terminal": ["terminal_line", "terminal_option_1", "terminal_option_2",
                 "terminal_option_3", "terminal_option_4", "terminal_option_5"],
    # interaction panels (Ch9 §9)
    "loot_panel": ["loot_list", "loot_take_one", "loot_take_all", "loot_close"],
    "printer_panel": ["printer_preview", "printer_confirm", "printer_cancel"],
    "bench_panel": ["bench_recipe_list", "bench_preview", "bench_confirm", "bench_cancel"],
    # load/save (D-115) + options (D-96)
    "slot_grid": ["slot_1", "slot_2", "slot_3", "slot_4", "slot_5",
                  "slot_6", "slot_7", "slot_8", "slot_9", "slot_10",
                  "autosave_ring_0", "autosave_ring_1", "autosave_ring_2"],
    "options_screen": ["options_tts_enabled", "options_tts_register", "options_tts_rate",
                       "options_subtitle_size", "options_subtitle_bg", "options_speaker_color",
                       "options_auto_advance", "options_ui_scale", "options_high_contrast",
                       "options_palette", "options_reduced_flash", "options_difficulty",
                       "options_autopause", "options_latency", "options_bindings"],
    # level-up deep link (Ch9 §10)
    "level_up": ["tree_panel", "node_list", "spend_pick"],
}

static func order_of(screen: String) -> Array:
    return ORDERS.get(screen, []).duplicate(true)

static func next_after(screen: String, element: String) -> String:
    # D-pad down/right: the next focus in the authored order (wraps)
    var order: Array = ORDERS.get(screen, [])
    if order.is_empty():
        return ""
    var idx: int = order.find(element)
    if idx == -1:
        return String(order[0])
    return String(order[(idx + 1) % order.size()])

static func prev_before(screen: String, element: String) -> String:
    var order: Array = ORDERS.get(screen, [])
    if order.is_empty():
        return ""
    var idx: int = order.find(element)
    if idx == -1:
        return String(order[0])
    return String(order[(idx - 1 + order.size()) % order.size()])
