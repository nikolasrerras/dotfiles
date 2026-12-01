#!/usr/bin/env bash
# CPU usage with a small history graph for the full waybar:  ▂▃▅▇▃▂▁▂ 12
hist=/tmp/waybar-cpu-hist
read -r _ a b c d e f g _ < /proc/stat; idle1=$((d + e)); total1=$((a + b + c + d + e + f + g))
sleep 0.5
read -r _ a b c d e f g _ < /proc/stat; idle2=$((d + e)); total2=$((a + b + c + d + e + f + g))
pct=$(( 100 * ((total2 - total1) - (idle2 - idle1)) / (total2 - total1) ))

# keep the last 8 values and draw one block per value
bars=(▁ ▂ ▃ ▄ ▅ ▆ ▇ █)
h=$( { cat "$hist" 2>/dev/null; echo "$pct"; } | tail -n 8 )
printf "%s\n" $h > "$hist"
max=$(sort -n <<<"$h" | tail -1); (( max < 10 )) && max=10  # scale to the recent peak like btop, at least 10%
max=$(sort -n <<<"$h" | tail -1); (( max < 10 )) && max=10  # scale to the recent peak like btop, at least 10%
spark=""; for v in $h; do spark+=${bars[$(( v * 7 / max ))]}; done
printf '{"text": "%s %d", "tooltip": "cpu %d%%"}\n' "$spark" "$pct" "$pct"
