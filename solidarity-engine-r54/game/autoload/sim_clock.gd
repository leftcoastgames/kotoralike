# sim_clock.gd — autoload stub (Ch1 §3; FB-CLK-01..03, D-09)
# The fixed-tick clock: 3.0 s ticks, 2 ticks per 6 s round (FB-CLK-02/03),
# tick_index monotonic — the clock IS time in the sim; wall-clock appears
# nowhere in simulation logic (Ch1 §6 convention 1). Frozen under Dialog/
# Cutscene/menu/tactical pause; combat entry strictly between ticks.
extends Node

var tick_index: int = 0
var round_index: int = 0
var frozen: bool = false
