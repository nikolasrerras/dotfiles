#!/usr/bin/env bash
# every eww call goes to the mango eww config (~/.config/mango/eww)
eww() { command eww -c "$HOME/.config/mango/eww" "$@"; }
# Print playback progress as JSON for the media popup: times, length and filled cells of the 30-cell bar
# -p playerctld: the same player as the title and cover (media.sh); a bare playerctl can pick another one
# pos is "--:--" when the player gives no position; len is "--:--" when it gives no length
# (Zen / Firefox on some pages) and "live" for streams (a length of 10 days or more)
# mm:ss, or h:mm:ss from one hour on
mmss() {
  if (( $1 >= 3600 )); then printf '%d:%02d:%02d' $(($1 / 3600)) $(($1 % 3600 / 60)) $(($1 % 60))
  else printf '%02d:%02d' $(($1 / 60)) $(($1 % 60))
  fi
}
pos=$(playerctl -p playerctld position 2>/dev/null) || pos=""
pos=${pos%.*}
len=$(playerctl -p playerctld metadata mpris:length 2>/dev/null) || len=""
[[ $len =~ ^[0-9]+$ ]] || len=0
len=$((len / 1000000))
# Zen / Firefox: after a seek in the page Position reads ~0 until the next pause. Then use the last
# Seeked position (seek-watch.sh), plus the time since, while playing; only for the same title
seek="${XDG_RUNTIME_DIR:-/tmp}/eww-media-seek"
if [[ $pos =~ ^[0-9]+$ ]] && (( pos < 2 )) && [[ -s $seek ]]; then
  read -r s_us s_ms s_title <"$seek"
  if [[ $s_us =~ ^[0-9]+$ && $s_ms =~ ^[0-9]+$ && $s_title == "$(playerctl -p playerctld metadata title 2>/dev/null)" ]]; then
    est=$((s_us / 1000000))
    [[ $(playerctl -p playerctld status 2>/dev/null) == Playing ]] && est=$((est + ($(date +%s%3N) - s_ms) / 1000))
    (( len > 0 && est > len )) && est=$len
    (( est >= 3 )) && pos=$est
  fi
fi
if [[ $pos =~ ^[0-9]+$ ]]; then pos_txt=$(mmss "$pos"); else pos=0 pos_txt="--:--"; fi
if (( len >= 864000 )); then len_txt="live"; len=0
elif (( len > 0 )); then len_txt=$(mmss "$len")
else len_txt="--:--"
fi
filled=0
(( len > 0 )) && filled=$(( pos * 30 / len ))
(( filled > 30 )) && filled=30
printf '{"pos":"%s","len":"%s","lensec":%d,"filled":%d}\n' "$pos_txt" "$len_txt" "$len" "$filled"
