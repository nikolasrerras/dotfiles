#!/usr/bin/env bash
# every eww call goes to the mango eww config (~/.config/mango/eww)
eww() { command eww -c "$HOME/.config/mango/eww" "$@"; }
# audio.sh — data and actions for the eww audio popup (wpctl + pactl)
#
#   audio.sh                     print the state as JSON (volume, mute, mic, apps, outputs)
#   audio.sh set <0-100>         set the output volume
#   audio.sh mute                toggle output mute
#   audio.sh mic <0-100>         set the microphone volume
#   audio.sh mic-mute            toggle microphone mute
#   audio.sh app <id> <0-100>    set the volume of one app (pulse sink-input index)
#   audio.sh app-mute <id>       toggle mute of one app
#   audio.sh step <row> up|down  scroll on a row: set (output), mic, or app <id>
#   audio.sh slide <row> <0-100> a click / drag on a row's bar (see below)
#   audio.sh sink <name>         switch the default output device (only this one: ends a combined output)
#   audio.sh also <name>         play on this output too, at the same time (toggle): headphones + speakers,
#                                headphones + bluetooth speaker…
#
# Every action refreshes the popup right away.
#
# "also" builds one combined sink (pipewire-pulse module-combine-sink, latency compensated so a
# bluetooth speaker stays in sync with the wired outputs) from the main output plus the extra ones,
# and makes it the default; the volume keys then set all of them at once. The main output is kept
# in $combine_state, the extra ones are read back from the loaded module.

sink=@DEFAULT_AUDIO_SINK@
source=@DEFAULT_AUDIO_SOURCE@
EWW="eww"

# "Volume: 0.60" or "Volume: 0.60 [MUTED]" -> "60 true|false"
level() {
  local _ vol muted
  read -r _ vol muted < <(wpctl get-volume "$1" 2>/dev/null)
  printf '%d %s\n' "$(awk -v v="${vol:-0}" 'BEGIN { printf "%d", v * 100 + 0.5 }')" \
    "$([[ -n $muted ]] && echo true || echo false)"
}

# apps playing sound right now, with a tree branch for the popup (├ for all but the last, └ for the last)
apps() {
  pactl -f json list sink-inputs 2>/dev/null | jq -c '
    [ .[]
      # the combined output feeds each device through a stream of its own: not an app
      | select((.properties."node.name" // "") | startswith("output.audio_combined_") | not)
      | {
        id: .index,
        name: ((.properties."application.name" // .properties."application.process.binary" // "app")
               | if test("webrtc"; "i") then "Discord" else . end
               | .[0:8]),
        vol: (.volume | to_entries[0].value.value_percent | rtrimstr("%") | tonumber),
        muted: .mute } ]
    | . as $a
    | [ range(0; length) as $i | $a[$i] + { branch: (if $i == ($a | length) - 1 then "└" else "├" end) } ]'
}

# ───────────── combined output ─────────────
combined=audio_combined
combine_state="${XDG_RUNTIME_DIR:-/tmp}/audio-combined.main"

# "<module id> <slave,slave,...>" of the loaded combined sink, nothing if there is none
# (pactl's json has no module index, so the short list is read)
combine_module() {
  pactl list short modules 2>/dev/null | awk -F'\t' -v n="sink_name=$combined" '
    $2 == "module-combine-sink" && index($3, n) {
      s = ""; if (match($3, /slaves=[^ ]+/)) s = substr($3, RSTART + 7, RLENGTH - 7)
      print $1, s; exit }'
}

# the outputs playing besides the main one, one per line
combine_extras() {
  local mod main; mod=$(combine_module); [[ -n $mod ]] || return
  main=$(cat "$combine_state" 2>/dev/null)
  tr ',' '\n' <<<"${mod#* }" | grep -vxF -- "$main"
}

combine_off() {
  local mod main
  mod=$(combine_module)
  main=$(cat "$combine_state" 2>/dev/null)
  # move to the main output first, so the sound does not drop to another device on the way
  [[ -n $main ]] && pactl set-default-sink "$main"
  [[ -n $mod ]] && pactl unload-module "${mod%% *}"
  rm -f "$combine_state"
}

# play on <name> too, or stop playing there
combine_toggle() {
  local name=$1 main mod desc
  local -a extras=()
  mod=$(combine_module)
  if [[ -n $mod ]]; then main=$(cat "$combine_state" 2>/dev/null); else main=$(pactl get-default-sink); fi
  [[ -n $main && $name != "$main" && $name != "$combined" ]] || return
  mapfile -t extras < <(combine_extras)

  if printf '%s\n' "${extras[@]}" | grep -qxF -- "$name"; then
    mapfile -t extras < <(printf '%s\n' "${extras[@]}" | grep -vxF -- "$name")
  else
    extras+=("$name")
  fi
  [[ -n ${extras[0]} ]] || { combine_off; return; }

  # rebuild it with the new set: the main output first, then the extra ones
  pactl set-default-sink "$main"
  [[ -n $mod ]] && pactl unload-module "${mod%% *}"
  printf '%s\n' "$main" >"$combine_state"
  desc="$(pactl -f json list sinks | jq -r --arg m "$main" '.[] | select(.name == $m) | .description') +${#extras[@]}"
  pactl load-module module-combine-sink sink_name="$combined" \
    slaves="$(IFS=,; echo "$main,${extras[*]}")" latency_compensate=true \
    "sink_properties=\"device.description='${desc//[\'\"]/}'\"" >/dev/null || { rm -f "$combine_state"; return 1; }
  pactl set-default-sink "$combined"
}

state() {
  local vol muted mic mic_muted default apps_json main="" extras
  read -r vol muted < <(level "$sink")
  read -r mic mic_muted < <(level "$source")
  default=$(pactl get-default-sink 2>/dev/null)
  apps_json=$(apps)
  [[ -n $apps_json ]] || apps_json='[]'
  # while the combined output plays, the main output shows as the default one and the extras as "also"
  # (only while it is the default: switched away elsewhere, e.g. in pavucontrol, nothing shows as "also")
  extras='[]'
  if [[ $default == "$combined" ]]; then
    main=$(cat "$combine_state" 2>/dev/null)
    extras=$(combine_extras | jq -Rsc 'split("\n") | map(select(length > 0))')
  fi
  [[ -n $extras ]] || extras='[]'
  pactl -f json list sinks 2>/dev/null |
    jq -c --argjson vol "$vol" --argjson muted "$muted" \
          --argjson mic "$mic" --argjson mic_muted "$mic_muted" --arg default "${main:-$default}" \
          --argjson apps "$apps_json" --arg combined "$combined" --argjson extras "$extras" '
      { vol: $vol, muted: $muted, mic: $mic, mic_muted: $mic_muted, apps: $apps,
        outputs: (1 + ($extras | length)),
        sinks: [ .[] | select(.name != $combined)
                 | { name, desc: .description, default: (.name == $default),
                     also: (.name as $n | $extras | index($n) != null) } ] }'
}

# pactl lets an app go past 100%; keep it at 100 like the other rows
cap_app() {
  local v
  v=$(pactl -f json list sink-inputs 2>/dev/null | jq --argjson id "$1" \
      '.[] | select(.index == $id) | .volume | to_entries[0].value.value_percent | rtrimstr("%") | tonumber')
  [[ -n $v ]] && ((v > 100)) && pactl set-sink-input-volume "$1" 100%
}

refresh() { $EWW update audio="$(state)"; }

# slide <row> <0-100>: the sliders of the popup (row: set, mic or app <id>), through latest.sh so a drag sets
# only its newest value. Set at once; the popup is redrawn once the drag has stopped for a moment, because
# eww rebuilds the app rows on every redraw, which would end a drag on one of them
if [[ ${1:-} == slide ]]; then
  shift
  v=${!#}; v=${v%.*}
  case $1 in
    set) wpctl set-volume -l 1.0 "$sink" "$v%" ;;
    mic) wpctl set-volume -l 1.0 "$source" "$v%" ;;
    app) pactl set-sink-input-volume "$2" "$v%" ;;
  esac
  tok="${XDG_RUNTIME_DIR:-/tmp}/eww-audio-slide"
  echo $$ >"$tok"
  ( sleep 0.3
    [[ $(<"$tok") == "$$" ]] || exit 0
    exec 9>"${XDG_RUNTIME_DIR:-/tmp}/eww-audio.lock"; flock 9
    refresh ) >/dev/null 2>&1 &
  exit 0
fi

exec 9>"${XDG_RUNTIME_DIR:-/tmp}/eww-audio.lock"; flock 9
case "${1:-}" in
  "")       state ;;
  set)      wpctl set-volume -l 1.0 "$sink" "${2%.*}%"; refresh ;;
  step)
    d=+; [ "${!#}" = down ] && d=-   # the direction is always the last argument
    if [ "$2" = app ]; then
      pactl set-sink-input-volume "$3" "${d}5%"; [ "$d" = + ] && cap_app "$3"
    else
      t=$sink; [ "$2" = mic ] && t=$source
      wpctl set-volume -l 1.0 "$t" "5%$d"
    fi
    refresh ;;
  mute)     wpctl set-mute "$sink" toggle; refresh ;;
  mic)      wpctl set-volume -l 1.0 "$source" "${2%.*}%"; refresh ;;
  mic-mute) wpctl set-mute "$source" toggle; refresh ;;
  app)      pactl set-sink-input-volume "$2" "${3%.*}%"; refresh ;;
  app-mute) pactl set-sink-input-mute "$2" toggle; refresh ;;
  sink)     [[ -n $(combine_module) ]] && combine_off; pactl set-default-sink "$2"; refresh ;;
  also)     combine_toggle "$2"; refresh ;;
  *)        sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
