#!/usr/bin/env bash
# notify.sh — notification center: data for the eww notify popup and the waybar bell (from mako's history)
#   notify.sh            json for the popup: count, dnd, items (newest first: id, app, summary, body, time)
#   notify.sh bar        json for waybar (custom/notify): bell with the count, hidden when there is nothing new
#   notify.sh clear      empty the list (mako cannot clear its history: everything up to now is marked as seen)
#   notify.sh dnd [on|off] do not disturb, toggled or set (only critical notifications show; the rest still land in the list)
#   notify.sh open <id>  show one notification whole in the popup (click on it); close: back to one line each
#   notify.sh remove <id> take one notification off the list (right click on it in the popup)
#   notify.sh copy <id>  copy a notification's text to the clipboard (middle click on it in the popup)
# the popup's buttons say what to set, never "toggle": eww 0.5 runs onclick on every press, a double click is three
# mako keeps no times, so the time shown is when this script first saw the notification (mako's on-notify signals
# waybar, which runs it at once; waybar also asks every 30s, in case a signal is missed);
# mako starts its ids from 1 again when it restarts, so the files below start over when its pid changes
eww() { command eww -c "$HOME/.config/mango/eww" "$@"; }

run="${XDG_RUNTIME_DIR:-/tmp}"
seen="$run/notify-seen"          # "<mako pid> <id> <epoch>", one line per notification
cleared="$run/notify-cleared"    # "<mako pid> <highest id that was cleared>"
hidden="$run/notify-hidden"      # "<mako pid> <id>", one line per notification taken off the list
opened="$run/notify-open"        # "<mako pid> <id>" of the one shown whole
max_items=50                     # as many as mako keeps (max-history in mako/config); the popup scrolls past 10
ignore='["satty"]'               # apps left out of the list and the count (satty: "copied to clipboard" after every screenshot)

# waybar and the popup can call this at the same moment: one at a time
exec 9>"$run/notify.lock"
flock 9

pid=$(pgrep -xo mako)

# every notification mako knows, on screen and in the history, as one json array
all() {
  { makoctl list -j 2>/dev/null || echo '[]'; makoctl history -j 2>/dev/null || echo '[]'; } |
    jq -s --argjson ignore "$ignore" 'map(arrays) | add // [] | unique_by(.id) | map(select(.app_name | IN($ignore[]) | not))'
}

# keep the first-seen time of every notification that still exists, add the new ones
remember() {
  local now ids id
  now=$(date +%s)
  ids=$(jq -r '.[].id' <<<"$1")
  [[ -f $seen ]] || : >"$seen"
  awk -v p="$pid" 'NR == FNR { want[$1] = 1; next } $1 == p && ($2 in want)' <(printf '%s\n' $ids) "$seen" >"$seen.tmp"
  for id in $ids; do
    grep -q "^$pid $id " "$seen.tmp" || echo "$pid $id $now" >>"$seen.tmp"
  done
  mv "$seen.tmp" "$seen"
}

cleared_id() {
  local p i
  [[ -f $cleared ]] && read -r p i <"$cleared"
  [[ -n $pid && $p == "$pid" ]] && echo "${i:-0}" || echo 0
}

# the notification shown whole, 0 for none (it is part of the popup's json and not an eww variable:
# widgets inside eww's for loop only follow the list they loop over)
open_id() {
  local p i
  [[ -f $opened ]] && read -r p i <"$opened"
  [[ -n $pid && $p == "$pid" ]] && echo "${i:-0}" || echo 0
}

# ids taken off the list one by one, as a json array
hidden_ids() {
  { [[ -f $hidden ]] && grep "^$pid " "$hidden"; } | awk '{ print $2 }' | jq -sc '.'
}

state() {
  local list dnd=false times
  list=$(all)
  remember "$list"
  makoctl mode 2>/dev/null | grep -qx do-not-disturb && dnd=true
  times=$(grep "^$pid " "$seen" | jq -Rn '[inputs | split(" ") | {key: .[1], value: (.[2] | tonumber)}] | from_entries')
  [[ -n $times ]] || times='{}'
  jq -c --argjson c "$(cleared_id)" --argjson h "$(hidden_ids)" --argjson o "$(open_id)" --argjson dnd "$dnd" --argjson t "$times" --argjson max "$max_items" '
    ([ .[] | select(.id > $c and (.id | IN($h[]) | not)) ] | sort_by(-.id)) as $n
    | (now | strflocaltime("%F")) as $today
    | { count: ($n | length), dnd: $dnd,
        items: [ $n[:$max][] | ($t[.id | tostring] // now) as $at | {
          id, open: (.id == $o),
          app: (.app_name // "?"),
          summary: ((.summary // "") | gsub("\n"; " ")),
          body: ((.body // "") | gsub("<[^>]*>"; "") | gsub("\n"; " ")),
          time: (if ($at | strflocaltime("%F")) == $today then ($at | strflocaltime("%H:%M")) else ($at | strflocaltime("%d/%m")) end)
        } ] }' <<<"$list"
}

bar() {
  local s n dnd
  s=$(state)
  n=$(jq .count <<<"$s")
  dnd=$(jq .dnd <<<"$s")
  if [[ $dnd == true ]]; then
    jq -nc --argjson n "$n" '{text: ("󰂛" + (if $n > 0 then " \($n)" else "" end)), class: "dnd",
                              tooltip: "do not disturb · \($n) new · right click: turn off"}'
  elif ((n > 0)); then
    jq -nc --argjson n "$n" '{text: "󰂚 \($n)", class: "new", tooltip: "\($n) new · click: open · right click: do not disturb"}'
  else
    echo '{"text": ""}'
  fi
}

# the bell at once, and the popup if it is open
# the new state is read while this still holds the lock: the bell's own run (from the signal) waits for it,
# instead of both rewriting the seen file at the same moment
# refresh reopen: also open the popup again, when a notification opens or closes: the window takes a second or two
# to follow its new height and cuts off the bottom meanwhile; opened again, it has the right height at once
refresh() {
  local s
  s=$(state)
  flock -u 9
  pkill -RTMIN+10 -x waybar
  if eww active-windows 2>/dev/null | grep -q '^notify'; then
    eww update notify="$s"
    if [[ ${1:-} == reopen ]]; then
      # on the same monitor as before (the click was there, so it has the focus); the backdrop stays open
      local out
      out=$("$HOME/.config/mango/scripts/focused-output" --eww)
      eww close notify
      eww open notify ${out:+--screen "$out"} 2>/dev/null || eww open notify
    fi
  fi
  return 0
}

case "${1:-}" in
  "")    state ;;
  bar)   bar ;;
  clear)
    echo "$pid $(all | jq '[.[].id] | max // 0')" >"$cleared"
    makoctl dismiss --all >/dev/null 2>&1
    refresh ;;
  open)
    [[ ${2:-} =~ ^[0-9]+$ ]] || exit 1
    echo "$pid $2" >"$opened"
    refresh reopen ;;
  close)
    rm -f "$opened"
    refresh reopen ;;
  remove)
    [[ ${2:-} =~ ^[0-9]+$ ]] || exit 1
    echo "$pid $2" >>"$hidden"
    makoctl dismiss -n "$2" >/dev/null 2>&1   # off the screen too, if it is still there
    refresh ;;
  dnd)
    case "${2:-}" in
      on)  makoctl mode -a do-not-disturb >/dev/null ;;
      off) makoctl mode -r do-not-disturb >/dev/null ;;
      *)   makoctl mode -t do-not-disturb >/dev/null ;;   # waybar's right click on the bell fires once
    esac
    refresh ;;
  copy)
    all | jq -r --argjson id "${2:-0}" '.[] | select(.id == $id) | [.summary, (.body // "" | gsub("<[^>]*>"; ""))] | map(select(. != null and . != "")) | join("\n")' | wl-copy
    flock -u 9
    "$HOME/.config/mango/eww/scripts/popup.sh" close ;;
  *) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
