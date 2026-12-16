#!/usr/bin/env bash
# play.sh — launch the Solidarity PLAYGROUND (windowed) — the human-runnable
# demo (Phase 23). Godot autodetect: $GODOT, the vendored tools/bin copy, the
# Godots version-manager install, then PATH.
#   ./play.sh              the playground (main scene: game/demo/playground.tscn)
#   ./play.sh --scene res://tests/spire_bunk_room.tscn    the old CI smoke room
#   ./play.sh --editor     open the project in the editor
#   ./play.sh -- --selftest  the scripted keyboard walk (screenshots + asserts)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
GODOT_BIN="${GODOT:-}"
if [ -z "$GODOT_BIN" ]; then
	for c in \
		"$ROOT/tools/bin/Godot_v4.7.2-stable_linux.x86_64" \
		"$HOME/.var/app/io.github.MakovWait.Godots/data/godot/app_userdata/Godots/versions/Godot_v4_7_2-stable_linux_x86_64/Godot_v4.7.2-stable_linux.x86_64" \
		"$(command -v godot 2>/dev/null || true)"; do
		if [ -n "$c" ] && [ -x "$c" ]; then GODOT_BIN="$c"; break; fi
	done
fi
if [ -z "$GODOT_BIN" ]; then
	echo "play.sh: no Godot found — set GODOT=/path/to/Godot_v4.7.2-stable_linux.x86_64" >&2
	exit 2
fi
ARGS=()
case "${1:-}" in
	--editor)
		exec "$GODOT_BIN" --editor --path "$ROOT/game"
		;;
	--scene)
		shift
		SCENE="${1#res://}"
		ARGS+=("res://$SCENE")
		shift || true
		;;
esac
# r52/E-210: a fresh checkout has no .godot cache — running the game
# directly makes that FIRST invocation do a cold import inline (the
# "play script didn't load the game as expected" report). Import first
# when the cache is missing, then launch.
if [ ! -d "$ROOT/game/.godot" ]; then
	echo "play.sh: first run — importing project (one-time)..." >&2
	"$GODOT_BIN" --headless --path "$ROOT/game" --import >/dev/null 2>&1 || true
fi
exec "$GODOT_BIN" --path "$ROOT/game" "$@" "${ARGS[@]+"${ARGS[@]}"}"