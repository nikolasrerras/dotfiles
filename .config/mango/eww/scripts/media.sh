#!/usr/bin/env bash
# Streams the current MPRIS track as JSON lines for eww (deflisten)
# follows playerctld (-p playerctld), so "playerctld shift" (the ⇄ button) switches what it shows

cache="${XDG_CACHE_HOME:-$HOME/.cache}/eww/art"
mkdir -p "$cache"
# covers not shown for 30 days go (each use touches its file), and downloads left half done
find "$cache" -type f \( -mtime +30 -o -name '*.tmp.*' -mmin +10 \) -delete 2>/dev/null

# album art: local file (browsers / mpv) or download once atomically (Spotify)
art_path() {
  local url="$1" f tmp p
  case "$url" in
    file://*)
      p="${url#file://}"
      p="${p//\\/\\\\}"
      printf '%b' "${p//%/\\x}"
      ;;
    http://* | https://*)
      f="$cache/$(printf '%s' "$url" | md5sum | cut -d' ' -f1)"
      if [[ ! -s $f ]]; then
        tmp="${f}.tmp.$$"
        if curl -fsSL --max-time 5 -o "$tmp" "$url" 2>/dev/null && [[ -s $tmp ]]; then
          mv -f "$tmp" "$f"
        else
          rm -f "$tmp"
        fi
      fi
      [[ -s $f ]] && { touch "$f"; printf '%s' "$f"; }   # touched: still in use, the cleanup keeps it
      ;;
  esac
}

empty='{"status":"Stopped","title":"","artist":"","album":"","art":"","length":0}'
sep=$'\x1f'
fmt="{{status}}${sep}{{title}}${sep}{{artist}}${sep}{{album}}${sep}{{mpris:artUrl}}${sep}{{mpris:length}}"

last=""
emit() {
  [[ $1 == "$last" ]] && return
  last=$1
  printf '%s\n' "$1"
}

pid=""
trap '[[ -n $pid ]] && kill "$pid" 2>/dev/null; exit 0' TERM INT HUP
trap '[[ -n $pid ]] && kill "$pid" 2>/dev/null' EXIT

# at start, an empty line only when there is no player at all: then playerctl stays silent and the popup
# would keep the last song. With a player, wait for its real line, so the popup does not flash
# "nothing playing" each time it opens
playerctl -l --ignore-player=playerctld 2>/dev/null | grep -q . || emit "$empty"

while true; do
  exec 3< <(playerctl -p playerctld --follow metadata --format "$fmt" 2>/dev/null)
  pid=$!
  first=1
  while IFS="$sep" read -r status title artist album url length <&3; do
    # fast ⇄ clicks send a burst of changes: keep only the newest one that arrives within 0.15s,
    # so the popup redraws once instead of flickering through every player (the first line goes out at once)
    if (( ! first )); then
      while IFS="$sep" read -r -t 0.15 s2 t2 a2 al2 u2 l2 <&3; do
        status=$s2 title=$t2 artist=$a2 album=$al2 url=$u2 length=$l2
      done
    fi
    first=0
    if [[ -z $status && -z $title ]]; then
      emit "$empty"
      continue
    fi
    [[ $length =~ ^[0-9]+$ ]] || length=0
    out=$(jq -nc \
      --arg s "$status" --arg t "$title" --arg a "$artist" --arg al "$album" \
      --arg art "$(art_path "$url")" --argjson len "$((length / 1000000))" \
      '{status: $s, title: $t, artist: $a, album: $al, art: $art, length: $len}')
    emit "$out"
  done
  exec 3<&-
  pid=""
  emit "$empty"
  sleep 2
done

