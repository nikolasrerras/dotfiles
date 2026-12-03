#!/usr/bin/env bash
# minimized.sh — waybar module: how many windows are minimized (SUPER+i), hidden while there are none
#
#   minimized.sh            stream for waybar (one JSON line per change, from "mmsg watch all-clients")
#   minimized.sh restore    bring back the last minimized window (left click; same as SUPER+SHIFT+i)
#   minimized.sh all        bring back all of them (right click)
#
# In mango a minimized window is also a scratchpad (ALT+z shows it), so the named scratchpads
# (spotify, notes, yazi…), which are hidden the same way, are left out by is_namedscratchpad.

filter='[.clients[] | select(.is_minimized and (.is_namedscratchpad | not))]'

case ${1:-} in
  restore) exec mmsg dispatch restore_minimized ;;
  all)
    for id in $(mmsg get all-clients | jq -r "$filter | .[].id"); do
      mmsg dispatch restore_minimized client,"$id" >/dev/null
    done
    exit 0 ;;
esac

# one line per change; the same line twice in a row is skipped, so waybar only redraws on a real change
mmsg watch all-clients | jq --unbuffered -c "$filter"' as $m
  | ($m | length) as $n
  | if $n == 0 then { text: "", tooltip: "", class: "none" }
    else { text: ("\($n)" | explode | map(["⁰","¹","²","³","⁴","⁵","⁶","⁷","⁸","⁹"][. - 48]) | join("")),
           class: "some",
           tooltip: ("minimized\n" + ($m | map("  \(.appid // "?") · \((.title // "")[0:60])"
                                                  | gsub("&"; "&amp;") | gsub("<"; "&lt;") | gsub(">"; "&gt;")) | join("\n"))
                     + "\n\nclick: restore last · right click: restore all") }
    end' | awk '$0 != last { print; fflush(); last = $0 }'
