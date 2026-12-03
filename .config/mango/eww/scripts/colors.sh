#!/usr/bin/env bash
# Writes the mango eww colors (colors.scss next to eww.scss) from the theme system (wallust palette + waybar accent)
# run by the theme picker (scripts/theme), which then sets the popups accent and the transparency in it
source "$HOME/.cache/wallust/colors.sh" || exit 1
accent=$(grep -o '#[0-9A-Fa-f]\{6\}' "$HOME/.config/mango/waybar/accent.css" 2>/dev/null | head -1)
# written to a temp file and moved in place, so cal.sh / sys.sh never read it half written
out="$HOME/.config/mango/eww/colors.scss"
printf '$bg: %s;\n$fg: %s;\n$accent: %s;\n$muted: %s;\n' \
  "$background" "$foreground" "${accent:-$color4}" "$color8" >"$out.tmp" && mv -f "$out.tmp" "$out"
