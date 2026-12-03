#!/usr/bin/env bash
# CPU load per physical core as Braille for waybar (custom/cpu, mango):  ⣶⣄⣸│⣀⣀⣀⣸ 26
# Each Braille character shows two cores (left / right column, 1-4 dots); P-cores | E-cores on hybrid Intel,
# all cores in one group otherwise. A core with two threads shows its busier thread, so one thread at 100%
# (a game's main thread) fills the column instead of showing as half.
# Runs as long as waybar does and prints a line every 2s (no "interval" in the waybar config).
# Each bar (one per monitor) runs its own copy and keeps its counters in memory.
# class: "mid" from 60% total or 80°C, "high" from 85% or 90°C (colours in style.css)

# index = left dots * 5 + right dots
braille=(
  "⠀" "⢀" "⢠" "⢰" "⢸"
  "⡀" "⣀" "⣠" "⣰" "⣸"
  "⡄" "⣄" "⣤" "⣴" "⣼"
  "⡆" "⣆" "⣦" "⣶" "⣾"
  "⡇" "⣇" "⣧" "⣷" "⣿"
)

# "0-3,8,10-11" -> one number per line
expand_list() {
  local -a items
  local item a b i
  IFS=, read -ra items <<< "$1"
  for item in "${items[@]}"; do
    if [[ $item == *-* ]]; then
      a=${item%-*} b=${item#*-}
      for (( i = a; i <= b; i++ )); do echo "$i"; done
    elif [[ $item =~ ^[0-9]+$ ]]; then
      echo "$item"
    fi
  done
}

# group logical CPUs into physical cores: one entry of space-separated thread ids per core
group_cores() {
  local -n _out=$1
  shift
  local seen=" " c sibs first
  _out=()
  for c in "$@"; do
    if [[ -r /sys/devices/system/cpu/cpu$c/topology/thread_siblings_list ]]; then
      sibs=$(expand_list "$(<"/sys/devices/system/cpu/cpu$c/topology/thread_siblings_list")" | tr '\n' ' ')
      sibs=${sibs% }
    else
      sibs=$c
    fi
    first=${sibs%% *}
    [[ $seen == *" $first "* ]] && continue
    seen+="$first "
    _out+=("$sibs")
  done
}

p_cores=() e_cores=()
if [[ -r /sys/devices/cpu_core/cpus && -r /sys/devices/cpu_atom/cpus ]]; then
  group_cores p_cores $(expand_list "$(</sys/devices/cpu_core/cpus)")
  group_cores e_cores $(expand_list "$(</sys/devices/cpu_atom/cpus)")
else
  group_cores p_cores $(expand_list "$(</sys/devices/system/cpu/online)")
fi

# package temperature sensor, looked up once
temp_file=""
for hw in /sys/class/hwmon/hwmon*; do
  [[ -r $hw/name ]] || continue
  case $(<"$hw/name") in
    coretemp|k10temp|zenpower)
      for lbl in "$hw"/temp*_label; do
        [[ -r $lbl ]] || continue
        case $(<"$lbl") in
          Package*|Tctl*) temp_file=${lbl%_label}_input; break 2 ;;
        esac
      done
      [[ -r $hw/temp1_input ]] && { temp_file=$hw/temp1_input; break; }
      ;;
  esac
done

cur_tot=() cur_idle=() prev_tot=() prev_idle=()
c_tot=0 c_idle=0 pc_tot=0 pc_idle=0

read_stat() {
  local tag a b c d e f g _ id
  while read -r tag a b c d e f g _; do
    if [[ $tag == cpu ]]; then
      c_idle=$((d + e)) c_tot=$((a + b + c + d + e + f + g))
    elif [[ $tag == cpu[0-9]* ]]; then
      id=${tag#cpu}
      cur_idle[id]=$((d + e)) cur_tot[id]=$((a + b + c + d + e + f + g))
    else
      break
    fi
  done < /proc/stat
}

save_prev() {
  local i
  pc_tot=$c_tot pc_idle=$c_idle
  for i in "${!cur_tot[@]}"; do
    prev_tot[i]=${cur_tot[i]} prev_idle[i]=${cur_idle[i]}
  done
}

# dots for a percentage: 1 (0-9, idle floor), 2 (10-34), 3 (35-69), 4 (70+)
lvl() {
  if   (( $1 >= 70 )); then REPLY=4
  elif (( $1 >= 35 )); then REPLY=3
  elif (( $1 >= 10 )); then REPLY=2
  else                      REPLY=1
  fi
}

# one group of cores -> grp_bar (Braille), grp_avg (real load of the whole group), grp_list (per core)
eval_group() {
  local -n _cores=$1
  local vals=() core t dt di pct top sum_dt=0 sum_busy=0 i l r f
  grp_bar="" grp_avg=0 grp_list=""
  for core in "${_cores[@]}"; do
    top=0
    for t in $core; do
      dt=$(( cur_tot[t] - prev_tot[t] ))
      di=$(( cur_idle[t] - prev_idle[t] ))
      (( sum_dt += dt, sum_busy += dt - di ))
      pct=0
      (( dt > 0 )) && pct=$(( 100 * (dt - di) / dt ))
      (( pct > top )) && top=$pct   # the busier thread of the core
    done
    vals+=("$top")
    printf -v f '%2d' "$top"
    grp_list+="${grp_list:+ }$f"
  done
  (( sum_dt > 0 )) && grp_avg=$(( 100 * sum_busy / sum_dt ))
  for (( i = 0; i < ${#vals[@]}; i += 2 )); do
    lvl "${vals[i]}"; l=$REPLY
    r=0
    if (( i + 1 < ${#vals[@]} )); then lvl "${vals[i + 1]}"; r=$REPLY; fi
    grp_bar+=${braille[l * 5 + r]}
  done
}

read_stat
save_prev
sleep 0.5   # the first value covers 0.5s, every later one the 2s since the previous line

while true; do
  read_stat
  dt=$((c_tot - pc_tot)) pct=0
  (( dt > 0 )) && pct=$(( 100 * (dt - (c_idle - pc_idle)) / dt ))

  eval_group p_cores
  p_bar=$grp_bar p_avg=$grp_avg p_list=$grp_list
  if (( ${#e_cores[@]} > 0 )); then
    eval_group e_cores
    graph="${p_bar}<span alpha='40%'> </span>${grp_bar}"
    cores_tip="P    ${p_avg}%  ${p_list}\\nE    ${grp_avg}%  ${grp_list}"
  else
    graph=$p_bar
    cores_tip="Cores ${p_list}"
  fi

  temp="?"
  [[ -n $temp_file && -r $temp_file ]] && temp=$(( $(<"$temp_file") / 1000 ))

  cls=""
  if (( pct >= 85 )) || { [[ $temp != "?" ]] && (( temp >= 90 )); }; then
    cls="high"
  elif (( pct >= 60 )) || { [[ $temp != "?" ]] && (( temp >= 80 )); }; then
    cls="mid"
  fi

  save_prev
  printf '{"text": "%s %d", "class": "%s", "tooltip": "CPU  %d%%\\nTemp %s°C\\n%s"}\n' \
    "$graph" "$pct" "$cls" "$pct" "$temp" "$cores_tip"
  sleep 2
done
