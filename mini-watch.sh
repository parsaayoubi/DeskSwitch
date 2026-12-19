#!/bin/bash
# Runs on the desktop. Takes every monitor when the laptop leaves.
#   mini-watch.sh now     laptop just undocked and told us (instant path)
#   mini-watch.sh daemon  loop, started by launchd: take over if the heartbeat goes stale
#                         (lid closed, laptop asleep, Wi-Fi message never arrived)
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
. "$DIR/config.sh"
F="$HOME/.desk_laptop_alive"; LOG="$HOME/.desk_switch.log"

take_over() {
  rm -f "$F"
  echo "$(date '+%F %T') laptop gone ($1) -> taking all monitors" >> "$LOG"
  "$BD" set --namelike="$REL_MON" --connected=on >>"$LOG" 2>&1 &
  "$BD" set --namelike="$DL_MON"  --connected=on >>"$LOG" 2>&1 &
  "$BD" set --namelike="$DDC_MON" --connected=on >>"$LOG" 2>&1
  # The DDC monitor may be mid-wake when the laptop vanishes and drop one command: retry until it reports our input
  for _ in $(seq 15); do
    "$BD" set --namelike="$DDC_MON" --ddc="$DDC_INPUT_MINI" --vcp=inputSelect >/dev/null 2>&1
    sleep 1
    [ "$("$BD" get --namelike="$DDC_MON" --ddc --vcp=inputSelect 2>/dev/null)" = "$DDC_INPUT_MINI" ] && break
  done
  wait
}

case "${1:-}" in
  now) take_over told ;;
  daemon)
    while :; do
      [ -f "$F" ] && [ $(( $(date +%s) - $(stat -f %m "$F") )) -ge "$STALE" ] && take_over silent
      sleep 2
    done ;;
  *) echo "usage: mini-watch.sh now|daemon"; exit 1 ;;
esac
