#!/usr/bin/env bash
# Remembers the last Seeked signal of the active player (relayed by playerctld) for bar.sh.
# Zen / Firefox answer Position with ~0 after a seek in the page until the next pause, but their
# Seeked signals carry the right position (they send one on every seek, pause and play).
# Writes "<position µs> <time ms> <title>" to $XDG_RUNTIME_DIR/eww-media-seek. Started by mango (exec_once).

f="${XDG_RUNTIME_DIR:-/tmp}/eww-media-seek"

exec 3< <(exec dbus-monitor --session \
  "type='signal',sender='org.mpris.MediaPlayer2.playerctld',interface='org.mpris.MediaPlayer2.Player',member='Seeked'" 2>/dev/null)
mon=$!
trap 'kill "$mon" 2>/dev/null; exit 0' TERM INT HUP
trap 'kill "$mon" 2>/dev/null' EXIT

while read -r line <&3; do
  [[ $line =~ ^int64\ ([0-9]+) ]] || continue
  title=$(playerctl -p playerctld metadata title 2>/dev/null)
  printf '%s %s %s\n' "${BASH_REMATCH[1]}" "$(date +%s%3N)" "$title" >"$f.tmp" && mv -f "$f.tmp" "$f"
done
