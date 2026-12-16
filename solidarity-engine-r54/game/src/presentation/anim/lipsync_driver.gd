# lipsync_driver.gd — one driver, any voice (Ch14 §7, D-122): amplitude-
# driven and procedural. The driver taps the playing voice line — VO file
# or TTS engine, it does not care which — and drives the jaw bone along
# the envelope (attack/release smoothing at FB-ANM-04, silence gate at
# FB-ANM-05 below which the mouth closes). The accessibility dividend: a
# fully TTS-run game still lipsyncs, because the driver reads the audio,
# not the asset list. Un-VO'd text shows the talk gesture with the jaw at
# rest — subtitle-paced, honest.
#
# Source-agnostic by construction (AC-14.7): the driver consumes an
# amplitude sample stream, and both VO playback and the TTS transport
# provide one. Authored viseme tracks are the content upgrade path, not
# v1: the viseme channel is reserved and the amplitude driver fills it.
extends RefCounted

# FB-ANM-04: [attack, release] smoothing seconds; FB-ANM-05: silence gate dB
const DEFAULT_ATTACK_S := 0.05
const DEFAULT_RELEASE_S := 0.10
const DEFAULT_SILENCE_DB := -40.0

var attack_s: float = DEFAULT_ATTACK_S
var release_s: float = DEFAULT_RELEASE_S
var silence_db: float = DEFAULT_SILENCE_DB

var _jaw: float = 0.0            # 0..1 current jaw opening
var _has_source: bool = false    # a voice line is playing (VO or TTS)

func set_source_active(active: bool) -> void:
    # the voice bus tells the driver when a line starts/stops — the driver
    # never knows (or asks) whether the source is a file or the engine
    _has_source = active
    if not active:
        _jaw = 0.0     # mouth closes when nobody speaks

func is_source_active() -> bool:
    return _has_source

func jaw_opening() -> float:
    return _jaw

func tick(amplitude_db: float, dt: float) -> float:
    # one driver step: gate below silence, smooth attack/release, clamp.
    # Returns the new jaw opening (0..1) — the rig reads it per frame.
    if not _has_source or amplitude_db <= silence_db:
        # below the gate the mouth closes (FB-ANM-05) — release-paced
        _jaw = maxf(0.0, _jaw - dt / release_s)
        return _jaw
    # map dB above the gate to a 0..1 target (0 dB = full open; the gate
    # itself maps to 0) and smooth toward it
    var span: float = maxf(0.0, -silence_db)
    var target: float = clampf((amplitude_db - silence_db) / span, 0.0, 1.0)
    if target > _jaw:
        _jaw = minf(target, _jaw + dt / attack_s)
    else:
        _jaw = maxf(target, _jaw - dt / release_s)
    return _jaw

func unvoiced_tick() -> float:
    # FB-DLG-04 reading pace: the talk gesture plays, the jaw rests — the
    # un-VO'd line is honest about being text
    return 0.0

func reset() -> void:
    _jaw = 0.0
    _has_source = false
