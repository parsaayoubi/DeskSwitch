#!/bin/bash
# Runs on the laptop.
#   desk.sh laptop | mini | split   switch (always re-applies, so it doubles as a resync)
#   desk.sh daemon                  heartbeat loop, started by launchd (see install.sh)
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
. "$DIR/config.sh"

STATE="$HOME/.desk_mode"; LOCK="/tmp/desk_switch.lock"; LOG="$HOME/.desk_switch.log"
ALIVE="~/.desk_laptop_alive"   # on the desktop; mini-watch.sh takes over when it goes stale
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=3 "$MINI_HOST")
MODE="${1:-}"

log() { echo "$(date '+%F %T') $*" >> "$LOG"; }
L()   { "$BD" set "$@" >>"$LOG" 2>&1; }                                              # on the laptop
M()   { "${SSH[@]}" "$BD set $(printf '%q ' "$@")" >>"$LOG" 2>&1 || log "desktop failed: $*"; }   # on the desktop
connected() { "$BD" get --namelike="$1" --connected 2>/dev/null | grep -q on; }
wait_for()  { for _ in $(seq $((DL_WAIT*2))); do connected "$1" && return; sleep 0.5; done; }
docked()    { ioreg -p IOUSB -w0 | grep -q "$DOCK_USB_NAME"; }

# --- heartbeat --------------------------------------------------------------
#   undocked            -> mark "unplugged" and tell the desktop to take everything (over Wi-Fi)
#   docked after unplug -> go to split
#   docked otherwise    -> heartbeat to the desktop; hand the DDC monitor back if it was plugged in late
heartbeat() {
  local cur; cur="$(cat "$STATE" 2>/dev/null)"
  if ! docked; then
    [ "$cur" != unplugged ] || return 0
    echo unplugged > "$STATE"
    "$BD" set --namelike="$DDC_MON" --connected=off >/dev/null 2>&1     # its cable may still be in
    "${SSH[@]}" "bash ~/$REMOTE_DIR/mini-watch.sh now" >/dev/null 2>&1   # desktop's stale check covers us if this fails
  elif [ "$cur" = unplugged ]; then
    wait_for "$DL_MON"; sleep 1
    "$0" split
  else
    [ "$cur" != mini ] && "${SSH[@]}" "touch $ALIVE" 2>/dev/null
    # DDC monitor's cable plugged in after a switch: its auto input switch grabs the laptop. Send it back.
    if [ "$cur" != laptop ] && [ ! -d "$LOCK" ] && connected "$DDC_MON"; then
      "${SSH[@]}" "$BD set --namelike=$(printf %q "$DDC_MON") --ddc=$DDC_INPUT_MINI --vcp=inputSelect" >/dev/null 2>&1
      "$BD" set --namelike="$DDC_MON" --connected=off >/dev/null 2>&1
    fi
  fi
}
if [ "$MODE" = daemon ]; then
  # A loop, not launchd StartInterval: launchd won't relaunch a short job more than every 10s.
  while :; do heartbeat; [ "$(cat "$STATE" 2>/dev/null)" = unplugged ] && sleep 8; sleep 2; done
fi

# --- switching --------------------------------------------------------------
case "$MODE" in laptop|mini|split) ;; *) echo "usage: desk.sh laptop|mini|split|daemon"; exit 1;; esac
mkdir "$LOCK" 2>/dev/null || exit 0     # ignore presses while a switch runs
trap 'rmdir "$LOCK"' EXIT

rel_color() {   # macOS often renegotiates HDMI as "YCbCr Limited" (washed out). Force the configured mode.
  [ -n "$REL_COLOR_MODE" ] || return 0
  local id
  for _ in $(seq 20); do
    "$BD" get --namelike="$REL_MON" --connectionMode 2>/dev/null | grep -q "$REL_COLOR_MODE" && return
    id="$("$BD" get --namelike="$REL_MON" --connectionModeList 2>/dev/null | grep "$REL_COLOR_MODE" | head -1 | cut -d' ' -f1)"
    [ -n "$id" ] && L --namelike="$REL_MON" --connectionMode="$id"
    sleep 0.5
  done; log "color fix failed"; }

rel_laptop() { L --namelike="$REL_MON" --connected=on; M --namelike="$REL_MON" --connected=off; rel_color; }
rel_mini()   { M --namelike="$REL_MON" --connected=on; L --namelike="$REL_MON" --connected=off; }
dl_laptop()  { pgrep -q DisplayLinkUser || { open -a "$DL_APP"; wait_for "$DL_MON"; sleep 1; }
               M --namelike="$DL_MON" --connected=off; }
dl_mini()    { M --namelike="$DL_MON" --connected=on; osascript -e "quit app \"$DL_APP\"" >/dev/null 2>&1; }
# The desktop never disconnects the DDC monitor: macOS won't drop its last physical display,
# and keeping this one means it can always release the other two.
ddc_laptop() { L --namelike="$DDC_MON" --connected=on; M --namelike="$DDC_MON" --ddc=$DDC_INPUT_LAPTOP --vcp=inputSelect; }
ddc_mini()   { M --namelike="$DDC_MON" --connected=on; sleep 2
               M --namelike="$DDC_MON" --ddc=$DDC_INPUT_MINI --vcp=inputSelect; L --namelike="$DDC_MON" --connected=off; }

log "switch $(cat "$STATE" 2>/dev/null || echo unknown) -> $MODE"
echo "$MODE" > "$STATE"   # before switching, so the heartbeat keeps running during a slow switch
case "$MODE" in
  laptop) "${SSH[@]}" "touch $ALIVE";  dl_laptop & rel_laptop & ddc_laptop & wait ;;
  mini)   "${SSH[@]}" "rm -f $ALIVE";  ddc_mini  & rel_mini   & dl_mini    & wait ;;
  split)  "${SSH[@]}" "touch $ALIVE";  rel_laptop & dl_laptop & ddc_mini   & wait ;;
esac
log "done: $MODE"
