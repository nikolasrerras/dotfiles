#!/usr/bin/env bash
# ping.sh — latency for the eww network popup: lan (the router) and net (9.9.9.9), with packet loss to net
# Polled every 3s by eww, only while the wifi popup is open (wifi_open); 3 quick pings to each, both at once
# note: with the mullvad vpn on, the router can only be reached if "local network sharing" is allowed in mullvad

target="9.9.9.9"  # the same target as netwatch (quad9, the dns in use), so the popup and the bar agree
# only a "default via <ip>" route has a gateway (a vpn route like "default dev wg0" has none)
gw=$(ip route show default 2>/dev/null | awk '$2 == "via" {print $3; exit}')

# probe <host> -> "<average ms> <loss %>", or "- 100" when nothing answers
probe() {
  local out avg loss
  out=$(LC_ALL=C ping -n -q -c 3 -i 0.2 -W 1 "$1" 2>/dev/null)
  loss=$(grep -oP '[0-9.]+(?=% packet loss)' <<<"$out")
  avg=$(awk -F/ '/^(rtt|round-trip)/ {printf "%.0f", $5}' <<<"$out")
  echo "${avg:--} ${loss:-100}"
}

# both probes at once, so their timeouts do not add up (vpn without lan access, or a dead line)
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
pid=""
if [[ -n $gw ]]; then probe "$gw" >"$tmp" & pid=$!; else echo "- 100" >"$tmp"; fi
read -r net_ms net_loss < <(probe "$target")
[[ -n $pid ]] && wait "$pid"
read -r lan_ms _ <"$tmp"

jq -nc --arg lan "$lan_ms" --arg net "$net_ms" --arg loss "$net_loss" '{
  lan: (if $lan == "-" then "-" else $lan + " ms" end),
  net: (if $net == "-" then "-" else $net + " ms" end),
  loss: ($loss + "%")
}'
