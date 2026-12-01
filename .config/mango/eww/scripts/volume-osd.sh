#!/usr/bin/env bash
# mango copy: every eww call goes to the mango eww config, not the niri one
eww() { command eww -c "$HOME/.config/mango/eww" "$@"; }
# Show the volume OSD on every volume or mute change of the default sink: keys, waybar scroll, other apps
# Started by exec_once in the mango config
# PipeWire also sends "change" when a sink starts or stops playing, so compare with the last state first
# pactl subscribe ends when pipewire-pulse restarts (e.g. after an update): wait a moment and listen again

while true; do
  # read the state again on every (re)start, so the first change after a restart is not compared
  # with a stale value (that would flash an OSD for a change nobody made)
  prev=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null)
  pactl subscribe 2>/dev/null | grep --line-buffered "'change' on sink #" | while read -r _; do
    cur=$(wpctl get-volume @DEFAULT_AUDIO_SINK@)
    if [[ -z $prev || $SECONDS -lt 5 ]]; then prev=$cur; continue; fi  # login: PipeWire is still starting, just remember the state
    [[ $cur == "$prev" ]] && continue
    prev=$cur
    ~/.config/mango/eww/scripts/volume.sh show
  done
  sleep 2
done
