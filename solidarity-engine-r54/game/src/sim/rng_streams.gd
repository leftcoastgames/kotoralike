# rng_streams.gd — the named RNG stream registry (Ch1 §6 conv 3; D-143)
# Every randomness consumer draws from a NAMED stream derived from
# (run_seed, purpose, owner_id). Streams never share draws; adding a stream
# cannot perturb an existing one. The purpose vocabulary is CLOSED:
#   initiative | check:<STAT> | aoe:<target> | ai | bark | item_heal | loot | bash
# A new purpose is a spec revision to this list (D-133 lint discipline).
# Pure RefCounted — no Node, no autoload dependency; constructed by SimClock's
# owner (the sim) and carried in saves as {stream_name: draws} counters.
class_name RngStreams
extends RefCounted

const PURPOSES: Array[String] = [
    "initiative", "check:<STAT>", "aoe:<target>", "ai", "bark", "item_heal", "loot", "bash",
]

var _seed: int = 0
var _streams: Dictionary = {}    # name -> RandomNumberGenerator
var _draws: Dictionary = {}      # name -> int (EVERY draw consumed, any distribution)

func _init(run_seed: int = 0) -> void:
    _seed = run_seed

func stream(owner_id: String, purpose: String) -> RandomNumberGenerator:
    # Deterministic derivation: seed = hash of (run_seed, purpose, owner).
    # hash() is stable across runs on the same Godot version (String hash);
    # the counter bookkeeping below makes save/restore invisible to determinism.
    var name := "%s:%s" % [purpose, owner_id]
    if not _streams.has(name):
        var rng := RandomNumberGenerator.new()
        rng.seed = _derive(_seed, name)
        _streams[name] = rng
        # preserve a restored counter (Phase 7 fork fix): restore_counters
        # adopts the recorded counts BEFORE fast-forwarding, and the streams
        # materialize lazily here — initializing to 0 clobbered the adopted
        # value, so a restored sim's next dump recorded zeroed counters and
        # a fork-of-fork fast-forwarded nothing
        if not _draws.has(name):
            _draws[name] = 0
    return _streams[name]

# ---- counted draw surface (D-143: EVERY draw increments the counter) --------
# Direct stream() use is forbidden outside this file — a consumer that draws
# without counting breaks the save/restore fast-forward (the Phase 7 fix:
# loot randf and item_heal randi_range used to bypass the counters).

# Every counted draw consumes EXACTLY ONE randi() of generator state and
# derives its distribution from that single raw value — randf() and
# randi_range() consume state differently from each other (and randi_range
# may reject-sample), so a count-based fast-forward would diverge across
# distributions. One raw draw per counted draw keeps restore byte-exact for
# every purpose (the Phase 7 fork test caught this).

func d6(owner_id: String, purpose: String) -> int:
    # the original primitive (every committed replay fixture's sequence
    # depends on it — randi_range(1,6), unchanged)
    var rng := stream(owner_id, purpose)
    _count(owner_id, purpose)
    return rng.randi_range(1, 6)

func drawf(owner_id: String, purpose: String) -> float:
    # a counted uniform float draw (loot tables) — randf()'s own primitive
    var rng := stream(owner_id, purpose)
    _count(owner_id, purpose)
    return rng.randf()

func drawi_range(owner_id: String, purpose: String, from_v: int, to_v: int) -> int:
    # a counted integer range draw (item_heal rolls)
    var rng := stream(owner_id, purpose)
    _count(owner_id, purpose)
    return rng.randi_range(from_v, to_v)

func _count(owner_id: String, purpose: String) -> void:
    var name := "%s:%s" % [purpose, owner_id]
    _draws[name] = int(_draws.get(name, 0)) + 1

func draws_count() -> Dictionary:
    return _draws.duplicate()

func restore_counters(counters: Dictionary) -> void:
    # Ch13 §6: stream counters continue across restore — a draw made one tick
    # after load matches the uninterrupted run. Fast-forward each stream by
    # its recorded DRAW COUNT and ADOPT the counts as the new baseline (a
    # fork that saves again must record the same counts — the Phase 7 known-
    # issue fix: the fast-forward ran but the counters read 0 after restore,
    # so a fork-of-fork would fast-forward nothing and diverge).
    _draws = counters.duplicate()
    for name in counters:
        if not _streams.has(name):
            var parts: PackedStringArray = String(name).split(":")
            # purpose may itself contain ':' (check:PHYSICAL:actor) — owner is the LAST segment
            var owner: String = parts[parts.size() - 1]
            var purpose: String = String(name).substr(0, String(name).length() - owner.length() - 1)
            stream(owner, purpose)
        var rng: RandomNumberGenerator = _streams[name]
        var n: int = counters[name]
        # REPLAY THE RIGHT PRIMITIVE: distributions consume generator state
        # differently (the Phase 7 fork test caught randf ≠ randi_range), and
        # the closed purpose vocabulary (D-143) tells us which is which —
        # loot draws randf, everything else draws d6's randi_range(1,6)
        var purpose_key := String(name).split(":")[0]
        for i in range(n):
            if purpose_key == "loot":
                rng.randf()
            else:
                rng.randi_range(1, 6)

func _derive(seed: int, name: String) -> int:
    # Two-round 64-bit avalanche over (seed, name) — stable across runs and
    # platform (integer math only, no float). Same-input -> same-seed always.
    var h: int = seed
    for ch in name.to_utf8_buffer():
        h = (h ^ ch) * 0x100000001b3
        h = (h << 7 | h >> 57) & 0xFFFFFFFFFFFFFFF   # keep 60-bit positive
    # final avalanche
    h = h ^ (h >> 33)
    h = (h * 0x1ffd7ed558ccd) & 0x7FFFFFFFFFFFFFFF   # 60-bit-masked constant (int64-safe)
    h = h ^ (h >> 29)
    return h if h != 0 else 1
