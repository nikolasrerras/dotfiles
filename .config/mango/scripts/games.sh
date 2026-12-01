#!/usr/bin/env bash
# games.sh — move each newly opened Steam game (also when run through gamescope) to the first empty tag of the main monitor and follow it
# (mango only; started by exec_once in the mango config)
MAIN=DP-1

# mmsg watch ends when mango reloads its config or its ipc restarts: start it again;
# each start skips the games already open, so they stay where they are
while true; do
  seen=" "
  first=1
  stdbuf -oL mmsg watch all-clients | while read -r line; do
    for id in $(jq -r ".clients[] | select((.appid // \"\") | test(\"^(steam_app_|gamescope$)\")) | .id" <<<"$line" 2>/dev/null); do
      [[ $seen == *" $id "* ]] && continue
      seen+="$id "
      ((first)) && continue  # games already open when the watch starts stay where they are
      # tags of the main monitor that hold other windows
      used=$(jq -r --arg m "$MAIN" --argjson id "$id" "[.clients[] | select(.monitor == \$m and .id != \$id) | .tags[]] | unique | .[]" <<<"$line")
      free=""
      for t in 1 2 3 4 5 6 7 8 9; do grep -qx "$t" <<<"$used" || { free=$t; break; }; done
      [[ -n $free ]] || continue
      mmsg dispatch tagmon,$MAIN client,$id
      mmsg dispatch tag,$free,0 client,$id
      mmsg dispatch focusmon,$MAIN
      # view the tag only if tag did not already take us there (view_current_to_back would send us back)
      cur=$(mmsg get all-monitors | M="$MAIN" jq -r "(.monitors // .)[] | select(.name == env.M) | .active_tags[0]")
      [ "$cur" = "$free" ] || mmsg dispatch view,$free,0
    done
    first=0
  done
  sleep 1
done
