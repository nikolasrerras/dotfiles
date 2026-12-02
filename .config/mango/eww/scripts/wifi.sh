#!/usr/bin/env bash
# mango copy: every eww call goes to the mango eww config, not the niri one
eww() { command eww -c "$HOME/.config/mango/eww" "$@"; }
# wifi.sh — data and actions for the eww wifi popup
#
#   wifi.sh                  print the state as JSON (power, connection, networks)
#   wifi.sh scan             scan for networks, refresh the popup when done
#   wifi.sh power            turn wifi on / off
#   wifi.sh connect <b64>    connect to a network (name is base64, so any name is safe)
#   wifi.sh disconnect       disconnect
#   wifi.sh tui              open wlctl, the wifi TUI, in a floating terminal (turns wifi on first if it is off)
#
# Everything goes through NetworkManager (nmcli), which runs wifi here with iwd underneath:
# a disconnect done behind its back gets undone by its autoconnect, and "nmcli device disconnect"
# keeps wifi off that network until you connect again by hand.
# Networks that need a password and are not saved yet ask for it in a small floating terminal.

IFACE=${IFACE:-$(ls /sys/class/net 2>/dev/null | grep -m1 '^wl')}

# saved wifi profiles of NetworkManager, one "<uuid> <ssid>" per line
# (-g writes a ":" inside a value as "\:", so that is undone)
profiles() {
  local uuid type ssid
  nmcli -g UUID,TYPE connection show 2>/dev/null | while IFS=: read -r uuid type; do
    [[ $type == 802-11-wireless ]] || continue
    ssid=$(nmcli -g 802-11-wireless.ssid connection show "$uuid" 2>/dev/null)
    printf '%s %s\n' "$uuid" "${ssid//\\:/:}"
  done
}
known_ssids() { profiles | cut -d' ' -f2-; }
# uuid of the saved profile for this ssid, empty if there is none
profile_of() { profiles | awk -v n="$1" '{ u = $1; sub(/^[^ ]+ /, "") } $0 == n { print u; exit }'; }

state() {
  RADIO=$(nmcli radio wifi 2>/dev/null) \
  DEVSTATE=$(nmcli -g GENERAL.STATE device show "$IFACE" 2>/dev/null) \
  NETWORKS=$(nmcli -t -f IN-USE,SIGNAL,SECURITY,SSID device wifi list ifname "$IFACE" --rescan no 2>/dev/null) \
  KNOWN=$(known_ssids) \
  IP=$(ip -4 -o addr show "$IFACE" 2>/dev/null | awk '{print $4}' | head -n1) \
  python3 - <<'PY'
import base64, json, os, re

# nmcli -t: fields split by ":", a ":" inside a field is written "\:" (and "\" as "\\")
def fields(line):
    return [f.replace("\\:", ":").replace("\\\\", "\\") for f in re.split(r"(?<!\\):", line)]

known = {l for l in os.environ["KNOWN"].splitlines() if l}
icons = ["󰤯", "󰤟", "󰤢", "󰤥", "󰤨"]
powered = os.environ["RADIO"].strip() == "enabled"

# one row per access point: keep each name once, the one in use or else the strongest
best = {}
for line in os.environ["NETWORKS"].splitlines() if powered else []:
    f = fields(line)
    if len(f) < 4:
        continue
    in_use, signal, security, name = f[0] == "*", f[1], f[2], ":".join(f[3:])
    if not name:
        continue  # hidden network
    signal = int(signal) if signal.isdigit() else 0
    old = best.get(name)
    if old is None or in_use or (not old["connected"] and signal > old["signal"]):
        best[name] = {"name": name, "signal": signal, "connected": in_use or (old or {}).get("connected", False),
                      "secure": security not in ("", "--")}

nets = sorted(best.values(), key=lambda n: (not n["connected"], -n["signal"]))
for n in nets:
    n["b64"] = base64.b64encode(n["name"].encode()).decode()
    n["known"] = n["name"] in known
    n["icon"] = icons[min(n.pop("signal") * 5 // 101, 4)]

# "100 (connected)" -> "connected"
m = re.search(r"\((.+)\)", os.environ["DEVSTATE"])
state = (m.group(1) if m else "") if powered else ""
ssid = next((n["name"] for n in nets if n["connected"]), "")
print(json.dumps({
    "powered": powered,
    "state": state or "off",
    "ssid": ssid,
    "ip": os.environ["IP"],
    "networks": nets[:8],
}, ensure_ascii=False))
PY
}

refresh() { eww update wifi="$(state)"; }

# run "nmcli --ask <args>" in a small floating terminal, so nmcli can ask for the wifi password there;
# the terminal closes once connected, or stays open on an error until enter
ask() {
  "$HOME/.config/mango/eww/scripts/popup.sh" close
  setsid -f kitty --class=com.floating.tui -o remember_window_size=no \
    -o initial_window_width=70c -o initial_window_height=8c \
    sh -c 'nmcli --ask "$@" || { echo; echo "press enter to close"; read -r _; }' sh "$@" >/dev/null 2>&1
}

case "${1:-}" in
  "")    state ;;
  scan)  nmcli device wifi rescan ifname "$IFACE" >/dev/null 2>&1; sleep 3; refresh ;;
  power)
    if [[ $(nmcli radio wifi 2>/dev/null) == enabled ]]; then
      nmcli radio wifi off
    else
      nmcli radio wifi on
    fi
    sleep 1; refresh ;;
  connect)
    name=$(printf '%s' "$2" | base64 -d)
    uuid=$(profile_of "$name")
    net=$(state | jq -c --arg n "$name" '.networks[] | select(.name == $n)')
    if [[ -n $uuid ]]; then
      # a saved network: bring its profile up directly, which works even when the scan list is empty
      # (right after a disconnect it can be)
      if ! out=$(nmcli connection up uuid "$uuid" ifname "$IFACE" 2>&1); then
        if [[ $out == *[Ss]ecret* || $out == *[Pp]assword* ]]; then
          # the profile has no password stored (e.g. it was saved through impala / iwd, which keeps
          # its own): ask for it once, NetworkManager keeps it in the profile after that
          ask connection up uuid "$uuid" ifname "$IFACE"
        else
          notify-send -u critical -a wifi "could not connect to $name" "$out"
        fi
      fi
      refresh
    elif [[ $(jq -r '.secure | not' <<<"$net") == true ]]; then
      # an open network
      out=$(nmcli device wifi connect "$name" ifname "$IFACE" 2>&1) ||
        notify-send -u critical -a wifi "could not connect to $name" "$out"
      refresh
    else
      # new network with a password: nmcli asks for it in a floating terminal
      ask device wifi connect "$name" ifname "$IFACE"
    fi ;;
  disconnect) nmcli device disconnect "$IFACE" >/dev/null 2>&1; sleep 1; refresh ;;
  tui)
    # wlctl: impala's look on top of NetworkManager, so it sees the same networks and passwords as this popup.
    # "wifi off" here is NetworkManager's radio switch, which soft-blocks the card (rfkill):
    # turn wifi on first, so the TUI opens on a usable card (no sudo needed through nmcli)
    if [[ $(nmcli radio wifi 2>/dev/null) != enabled ]]; then
      nmcli radio wifi on
      # wait (at most 5s) until the card is usable again
      for _ in {1..10}; do
        [[ $(nmcli -g GENERAL.STATE device show "$IFACE" 2>/dev/null) == 20* ]] || break   # 20 = unavailable
        sleep 0.5
      done
      sleep 0.5
    fi
    # if wlctl fails, keep the window open so its message can be read
    setsid -f kitty --class=com.floating.tui -o remember_window_size=no -o initial_window_width=90c \
      -o initial_window_height=30c -o window_padding_width=0 \
      sh -c 'wlctl || { echo; echo "press enter to close"; read -r _; }' >/dev/null 2>&1 ;;
  *) sed -n '4,16p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
