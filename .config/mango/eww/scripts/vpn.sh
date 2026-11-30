#!/usr/bin/env bash
# vpn.sh — vpn state for the eww wifi popup (network.yuck); polled every 2s, only while the popup is open
#   vpn.sh          json: installed, state, on, text (button), provider, location
#   vpn.sh toggle   connect when off, disconnect when on / connecting / in error
#   vpn.sh app      open the provider's app
# only mullvad for now; another provider would add its own status / toggle / app here
eww() { command eww -c "$HOME/.config/mango/eww" "$@"; }

provider="mullvad"
app="mullvad-vpn"

status() {
  if ! command -v mullvad >/dev/null; then
    echo '{"installed":false,"state":"","on":false,"text":"","provider":"","location":""}'
    return
  fi
  local json
  json=$(mullvad status --json 2>/dev/null)
  if [[ -z $json ]]; then
    jq -nc --arg p "$provider" '{installed: true, state: "error", on: false, text: "vpn error", provider: $p, location: ""}'
    return
  fi
  jq -c --arg p "$provider" '
    .details.location as $l
    | {installed: true, state: .state, provider: $p,
       on: (.state == "connected" or .state == "connecting"),
       text: (if .state == "connected" then "vpn on"
              elif .state == "connecting" then "vpn connecting…"
              elif .state == "disconnecting" then "vpn disconnecting…"
              elif .state == "error" then "vpn error"
              else "vpn off" end),
       location: (if .state == "connected" then ($l.city // "?") + ", " + ($l.country // "?") else "" end)}' <<< "$json"
}

case "${1:-}" in
  toggle)
    state=$(mullvad status --json 2>/dev/null | jq -r '.state')
    if [[ $state == disconnected ]]; then
      mullvad connect >/dev/null 2>&1
    else
      mullvad disconnect >/dev/null 2>&1
    fi
    sleep 0.5
    eww update vpn="$(status)"
    ;;
  app)
    "$HOME/.config/mango/eww/scripts/popup.sh" close
    setsid -f "$app" >/dev/null 2>&1
    ;;
  *)
    status
    ;;
esac
