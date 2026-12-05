#!/usr/bin/env bash
# music-scroll.sh — waybar music module: "title — artist", scrolling back and forth.
# started by the mango waybar (custom/music)
#
#   WIDTH   visible characters of the text      (default 20)
#   STEP    seconds between scroll steps        (default 0.3)
#   PAUSE   steps to wait at each end           (default 5, about 1.5 s)

WIDTH=${WIDTH:-20}
STEP=${STEP:-0.3}
PAUSE=${PAUSE:-5}

# bash counts characters (not bytes) only in a UTF-8 locale; Greek titles need this
export LC_ALL=${LC_ALL:-C.UTF-8}

icon="" text="" new="" offset=0 dir=1 wait=$PAUSE last_check=0 last_out=""
sep=$'\x1f'
fmt="{{status}}${sep}{{title}}${sep}{{artist}}${sep}{{playerName}}"

# one playerctl call per second: status, title, artist, player name
read_player() {
  local status title artist player
  IFS="$sep" read -r status title artist player < <(
    playerctl metadata --format "$fmt" 2>/dev/null)

  case $status in
    Playing) icon="playing" ;;
    Paused)  icon="paused" ;;
    *)       icon="" new=""; return ;;
  esac
  if [[ -z $title ]]; then
    new=""
  elif [[ -n $artist ]]; then
    new="$title — $artist"
  else
    new="$title — $player"
  fi
}

emit() {
  [[ $1 == "$last_out" ]] && return
  last_out=$1
  printf '%s\n' "$1"
}

out() {
  # control characters (tab, newline…) become spaces: raw in a json string they make waybar drop the line
  local t=${1//[[:cntrl:]]/ } line
  t=${t//\\/\\\\}
  t=${t//\"/\\\"}
  printf -v line '{"text": "%s", "alt": "%s"}' "$t" "$icon"
  emit "$line"
}

while true; do
  # ask for the song once a second, scroll in between
  if ((EPOCHSECONDS != last_check)); then
    last_check=$EPOCHSECONDS
    read_player
    if [[ $new != "$text" ]]; then
      text=$new
      offset=0 dir=1 wait=$PAUSE    # new song: start from the beginning
    fi
  fi

  if [[ -z $text ]]; then
    emit '{"text": ""}'             # nothing playing: module hides itself
  else
    max=$((${#text} - WIDTH))       # how far the window can slide
    if ((max <= 0)); then
      out "$text"
    else
      out "${text:offset:WIDTH}"
      if ((wait > 0)); then
        ((wait--))                  # resting at one of the ends
      else
        ((offset += dir))
        if ((offset >= max || offset <= 0)); then
          ((offset >= max)) && offset=$max || offset=0
          dir=$((-dir))             # turn around, then rest
          wait=$PAUSE
        fi
      fi
    fi
  fi

  sleep "$STEP"
done

