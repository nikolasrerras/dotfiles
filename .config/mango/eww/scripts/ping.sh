#!/usr/bin/env bash
# ping.sh — latency for the eww network popup: lan (the router) and net (1.1.1.1), with packet loss to net
# Polled every 3s by eww, only while the wifi popup is open (wifi_open); 3 quick pings each, about 1s in all
# note: with the mullvad vpn on, the router can only be reached if "local network sharing" is allowed in mullvad

target="1.1.1.1"
gw=$(ip route show default 2>/dev/null | awk '{print $3; exit}')

# probe <host> -> "<average ms> <loss %>", or "- 100" when nothing answers
probe() {
  local out avg loss
  out=$(ping -n -q -c 3 -i 0.2 -W 1 "$1" 2>/dev/null)
  loss=$(grep -oP '[0-9.]+(?=% packet loss)' <<<"$out")
  avg=$(awk -F/ '/^(rtt|round-trip)/ {printf "%.0f", $5}' <<<"$out")
  echo "${avg:--} ${loss:-100}"
}

if [[ -n $gw ]]; then read -r lan_ms _ < <(probe "$gw"); else lan_ms="-"; fi
read -r net_ms net_loss < <(probe "$target")

jq -nc --arg lan "$lan_ms" --arg net "$net_ms" --arg loss "$net_loss" '{
  lan: (if $lan == "-" then "-" else $lan + " ms" end),
  net: (if $net == "-" then "-" else $net + " ms" end),
  loss: ($loss + "%")
}'
