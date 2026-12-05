#!/usr/bin/env bash
# latest.sh <key> <command> [args...] — run the command; when calls with the same key come faster than it
# runs (a slider being dragged sends one per pixel), only the newest of them runs: one at a time, so the
# last value always wins and the ones in between are skipped
# used by the bars of the eww popups (volume rows, media seek), always through "setsid -f"

dir="${XDG_RUNTIME_DIR:-/tmp}/eww-latest"
mkdir -p "$dir"
f="$dir/${1//[^A-Za-z0-9_-]/_}"
shift
(($#)) || exit 1

# the newest call, written whole and then renamed into place (a reader never sees half of it)
printf '%q ' "$@" >"$f.$$" && mv -f "$f.$$" "$f"

while :; do
  exec 9>"$f.lock"
  flock -n 9 || exit 0                                   # one is running: it picks this call up next
  while mv -f "$f" "$f.run" 2>/dev/null; do eval "$(<"$f.run")"; done
  exec 9>&-
  [[ -e $f ]] || exit 0                                  # one came in while the lock was let go: run it too
done
