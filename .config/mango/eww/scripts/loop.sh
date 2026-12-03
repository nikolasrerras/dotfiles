#!/usr/bin/env bash
# mango copy: every eww call goes to the mango eww config, not the niri one
eww() { command eww -c "$HOME/.config/mango/eww" "$@"; }
# Repeat: none -> playlist -> track -> none
case "$(playerctl -p playerctld loop 2>/dev/null)" in
  None)     playerctl -p playerctld loop Playlist ;;
  Playlist) playerctl -p playerctld loop Track ;;
  *)        playerctl -p playerctld loop None ;;
esac
