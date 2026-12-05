#!/usr/bin/env bash
# games.sh — move each newly opened Steam game (also when run through gamescope) to the first empty tag of the main monitor and follow it
# (mango only; started by exec_once in the mango config)
# A window is a game when its process was started by Steam (SteamGameId in its environment: native games too),
# or, if that cannot be read, when its appid is steam_app_* / gamescope.
# An installed app (zen, discord, brave… : anything with a .desktop file) is never a game, even with a SteamGameId:
# opened by a game or its launcher (a link) while it was not running yet, it inherits the game's environment.
# Windows of the same game (launcher, splash, then the game itself) all go to the same tag.
MAIN=DP-1
APPID_RE='^(steam_app_|gamescope$)'

# appids of the installed apps, lowercase: the name and StartupWMClass of every system / flatpak .desktop file
# (not ~/.local/share/applications: steam writes its game shortcuts there)
declare -A installed=()
load_installed() {
  local files=() n
  installed=()
  shopt -s nullglob
  files=(/usr/share/applications/*.desktop /var/lib/flatpak/exports/share/applications/*.desktop
         "$HOME"/.local/share/flatpak/exports/share/applications/*.desktop)
  shopt -u nullglob
  ((${#files[@]})) || return
  while IFS= read -r n; do [[ -n $n ]] && installed[$n]=1; done < <(
    awk 'FNR == 1 { n = FILENAME; sub(/.*\//, "", n); sub(/\.desktop$/, "", n); print tolower(n) }
         /^StartupWMClass=/ { sub(/\r$/, ""); print tolower(substr($0, 16)) }' "${files[@]}")
}

# game key of a window: "sg:<SteamGameId>", "app:<appid>", "" = not a game, "?" = cannot tell yet
game_key() {  # pid appid
  local pid=$1 appid=$2 sg
  [[ $appid == steam ]] && { echo ""; return; }
  [[ -z $appid ]] && { echo "?"; return; }  # appid not set yet: look again on the next event
  [[ ! $appid =~ $APPID_RE && -n ${installed[${appid,,}]} ]] && { echo ""; return; }  # an installed app
  if [[ $pid =~ ^[0-9]+$ && -r /proc/$pid/environ ]]; then
    sg=$(tr '\0' '\n' </proc/"$pid"/environ 2>/dev/null | sed -n 's/^SteamGameId=//p' | head -n1)
    [[ -n $sg && $sg != 0 ]] && { echo "sg:$sg"; return; }
  fi
  [[ $appid =~ $APPID_RE ]] && { echo "app:$appid"; return; }
  echo ""
}

# mmsg watch ends when mango reloads its config or its ipc restarts: start it again;
# each start skips the games already open, so they stay where they are
while true; do
  load_installed      # again on every start, so apps installed meanwhile count too
  declare -A key=()   # client id -> game key
  first=1
  stdbuf -oL mmsg watch all-clients | while read -r line; do
    # one line per client: id, pid, appid, monitor, tags (comma separated), split by \x1f:
    # not tabs, because read merges consecutive tabs (whitespace) and an empty appid would shift the fields
    clients=$(jq -r '.clients[] | [.id, (.pid // ""), (.appid // ""), (.monitor // ""), ((.tags // []) | map(tostring) | join(","))]
                     | map(tostring | gsub("[\n\u001f]"; " ")) | join("\u001f")' <<<"$line" 2>/dev/null) || continue
    declare -A tagof=() mon=() alive=()
    new=()
    while IFS=$'\x1f' read -r id pid appid m tags; do
      [[ -n $id ]] || continue
      alive[$id]=1; mon[$id]=$m; tagof[$id]=$tags
      if [[ -z ${key[$id]+x} || ${key[$id]} == "?" ]]; then
        k=$(game_key "$pid" "$appid")
        key[$id]=$k
        [[ -n $k && $k != "?" ]] && new+=("$id")
      fi
    done <<<"$clients"
    # forget closed windows
    for id in "${!key[@]}"; do [[ -n ${alive[$id]} ]] || unset 'key[$id]'; done
    if ((first)); then first=0; unset tagof mon alive; continue; fi  # games already open stay where they are

    placed=" "  # tags taken in this event, before the next line shows them
    for id in "${new[@]}"; do
      k=${key[$id]}
      # another window of the same game already on the main monitor: join it
      free=""
      for o in "${!key[@]}"; do
        [[ $o != "$id" && ${key[$o]} == "$k" && ${mon[$o]} == "$MAIN" && -n ${tagof[$o]} ]] || continue
        free=${tagof[$o]%%,*}; break
      done
      if [[ -z $free ]]; then
        # first tag of the main monitor that holds no other window
        used=" $placed"
        for o in "${!alive[@]}"; do
          [[ $o != "$id" && ${mon[$o]} == "$MAIN" ]] || continue
          IFS=, read -ra ts <<<"${tagof[$o]}"
          for t in "${ts[@]}"; do used+="$t "; done
        done
        for t in 1 2 3 4 5 6 7 8 9; do [[ $used == *" $t "* ]] || { free=$t; break; }; done
      fi
      [[ -n $free ]] || continue
      placed+="$free "
      [[ ${mon[$id]} == "$MAIN" ]] || mmsg dispatch tagmon,$MAIN client,$id
      [[ ${tagof[$id]} == "$free" ]] || mmsg dispatch tag,$free,0 client,$id
      mmsg dispatch focusmon,$MAIN
      # view the tag only if we are not on it already (view_current_to_back would send us back)
      cur=$(mmsg get all-monitors | M="$MAIN" jq -r '(.monitors // .)[] | select(.name == env.M) | .active_tags[0]')
      [[ $cur == "$free" ]] || mmsg dispatch view,$free,0
      tagof[$id]=$free; mon[$id]=$MAIN
    done
    unset tagof mon alive
  done
  sleep 1
done
