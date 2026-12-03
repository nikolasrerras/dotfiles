#!/usr/bin/env bash
# every eww call goes to the mango eww config (~/.config/mango/eww)
eww() { command eww -c "$HOME/.config/mango/eww" "$@"; }
# Repeat: none -> playlist -> track -> none
case "$(playerctl -p playerctld loop 2>/dev/null)" in
  None)     playerctl -p playerctld loop Playlist ;;
  Playlist) playerctl -p playerctld loop Track ;;
  *)        playerctl -p playerctld loop None ;;
esac
