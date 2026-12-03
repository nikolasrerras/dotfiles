#!/usr/bin/env bash
# idle.sh — idle handling for the mango session (swayidle):
# lock after 30 min, screens off 30 s later, suspend after 2 h, and lock before every suspend
# Started by exec_once in the mango config
lock="$HOME/.config/mango/scripts/lock"
exec swayidle -w timeout 1800 "setsid -f $lock" timeout 1830 "wlopm --off \"*\"" resume "wlopm --on \"*\"" timeout 7200 "setsid -f $HOME/.config/mango/scripts/suspend-when-quiet" resume "p=${XDG_RUNTIME_DIR:-/tmp}/suspend-when-quiet.pid; [ -f \"\$p\" ] && pkill -F \"\$p\"" before-sleep "setsid -f $lock; sleep 1" after-resume "wlopm --on '*'"
