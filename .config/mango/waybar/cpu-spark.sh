#!/usr/bin/env bash
# CPU usage with a small history graph for waybar (custom/cpu, mango):  ▂▃▅▇▃▂▁▂ 12
# Runs as long as waybar does and prints a line every 2s (no "interval" in the waybar config).
# The history lives in memory, so each bar (one per monitor) keeps its own; the old script shared
# one /tmp file between the two bars, which doubled the samples and could empty the file.

bars=(▁ ▂ ▃ ▄ ▅ ▆ ▇ █)
hist=()   # last 8 values

read -r _ a b c d e f g _ < /proc/stat; pidle=$((d + e)); ptotal=$((a + b + c + d + e + f + g))
sleep 0.5   # the first value covers 0.5s, every later one the 2s since the previous line

while true; do
  read -r _ a b c d e f g _ < /proc/stat; idle=$((d + e)); total=$((a + b + c + d + e + f + g))
  dt=$((total - ptotal)); pct=0
  (( dt > 0 )) && pct=$(( 100 * (dt - (idle - pidle)) / dt ))
  pidle=$idle ptotal=$total

  hist+=("$pct"); (( ${#hist[@]} > 8 )) && hist=("${hist[@]:1}")
  # scale to the recent peak like btop, at least 10%
  max=10; for v in "${hist[@]}"; do (( v > max )) && max=$v; done
  spark=""; for v in "${hist[@]}"; do spark+=${bars[$(( v * 7 / max ))]}; done

  printf '{"text": "%s %d", "tooltip": "cpu %d%%"}\n' "$spark" "$pct" "$pct"
  sleep 2
done
