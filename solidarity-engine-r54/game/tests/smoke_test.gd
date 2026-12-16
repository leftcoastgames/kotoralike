# smoke_test.gd — Phase 0 CI smoke test (vanilla GDScript; gdUnit4 lands with
# its compat spike, this file runs under `godot --headless --script`).
# Asserts: the feel table loads, the R21 constants carry their resolved
# values, and the bible/JSON contract holds at runtime.
extends SceneTree

func _init() -> void:
    var failures: Array = []
    var f := FileAccess.open("res://../examples/feel_constants.json", FileAccess.READ)
    if f == null:
        failures.append("feel_constants.json unreachable")
    else:
        var table: Dictionary = JSON.parse_string(f.get_as_text()) if f else {}
        if table.is_empty():
            failures.append("feel_constants.json did not parse")
        else:
            var v08 = _lookup(table, "FB-CLK-08")
            if v08 == null or abs(float(v08["value"]) - 0.5) > 0.001:
                failures.append("FB-CLK-08 must be 0.5 ticks (R21)")
            if _lookup(table, "FB-CRD-01") == null or _lookup(table, "FB-CRD-02") == null:
                failures.append("FB-CRD-01/02 missing (R21 credits constants)")
            if _lookup(table, "FB-CLK-01")["value"] != 3.0:
                failures.append("FB-CLK-01 tick must be 3.0 s")
    if failures.is_empty():
        print("SMOKE: PASS (feel table + R21 constants verified)")
        quit(0)
    else:
        for x in failures: print("SMOKE FAIL: " + x)
        quit(1)

func _lookup(table: Dictionary, id: String) -> Variant:
    for k in table.keys():
        var section = table[k]
        if section is Dictionary and section.has(id):
            return section[id]
    return null
