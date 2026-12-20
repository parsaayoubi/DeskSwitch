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
state()     { "$BD" get --namelike="$1" --connected 2>/dev/null; }   # on | off (present, released) | Failed. (absent)
connected() { state "$1" | grep -q on; }
wait_for()  { for _ in $(seq $((DL_WAIT*2))); do connected "$1" && return; sleep 0.5; done; }
docked()    { ioreg -p IOUSB -w0 | grep -q "$DOCK_USB_NAME"; }

rel_color() {   # macOS often renegotiates HDMI as "YCbCr Limited" (washed out). Force the configured mode.
  [ -n "$REL_COLOR_MODE" ] || return 0
  local id orig bad="$HOME/.desk_color_bad"; wait_for "$REL_MON"; sleep 2   # macOS picks its own mode just after connecting
  orig="$("$BD" get --namelike="$REL_MON" --connectionMode 2>/dev/null)"
  grep -q "$REL_COLOR_MODE" <<<"$orig" && return
  # Deepest bit depth first (a dock may give 10bit, a laptop's HDMI port only 8bit), each tried once ever:
  # a mode the link can't carry blanks the monitor and moves windows, so failures are remembered in $bad.
  for id in $("$BD" get --namelike="$REL_MON" --connectionModeList 2>/dev/null | grep "$REL_COLOR_MODE" \
      | sed -E 's/^([0-9]+) .* ([0-9]+)bit .*/\2 \1/' | sort -rn | cut -d' ' -f2); do
    grep -qx "$id" "$bad" 2>/dev/null && continue
    L --namelike="$REL_MON" --connectionMode="$id"; sleep 3
    "$BD" get --namelike="$REL_MON" --connectionMode 2>/dev/null | grep -q "$REL_COLOR_MODE" && { log "color mode $id ok"; return; }
    log "color mode $id didn't hold; won't try it again"; echo "$id" >> "$bad"
  done
  # Put back what macOS chose: washed out beats black
  "$BD" get --namelike="$REL_MON" --connectionMode 2>/dev/null | grep -qF "$orig" || L --namelike="$REL_MON" --connectionMode="${orig%% *}"
  log "color fix skipped; $REL_MON stays on: $orig"; }

# Switch its input by command (LG's own code, VCP 0xF4), sent from both Macs: whichever can reach it.
# Its auto input switch alone can't be trusted: on the laptop's HDMI it keeps rescanning and the link drops every 4.5s.
rel_input()  { [ -n "$2" ] || return 0; "$1" --namelike="$REL_MON" --ddcAlt="$2" --vcp=0xF4; }
rel_laptop() { L --namelike="$REL_MON" --connected=on; rel_input M "${REL_INPUT_LAPTOP:-}"; rel_input L "${REL_INPUT_LAPTOP:-}"
               M --namelike="$REL_MON" --connected=off; rel_color; }
rel_mini()   { M --namelike="$REL_MON" --connected=on; sleep 2; rel_input M "${REL_INPUT_MINI:-}"; rel_input L "${REL_INPUT_MINI:-}"
               L --namelike="$REL_MON" --connected=off; }
dl_laptop()  { pgrep -q DisplayLinkUser || { open -a "$DL_APP"; wait_for "$DL_MON"; sleep 1; }
               M --namelike="$DL_MON" --connected=off; }
dl_mini()    { M --namelike="$DL_MON" --connected=on; osascript -e "quit app \"$DL_APP\"" >/dev/null 2>&1; }
# The desktop never disconnects the DDC monitor: macOS won't drop its last physical display,
# and keeping this one means it can always release the other two.
ddc_laptop() { L --namelike="$DDC_MON" --connected=on; M --namelike="$DDC_MON" --ddc=$DDC_INPUT_LAPTOP --vcp=inputSelect; }
ddc_mini()   { M --namelike="$DDC_MON" --connected=on; sleep 2
               M --namelike="$DDC_MON" --ddc=$DDC_INPUT_MINI --vcp=inputSelect; L --namelike="$DDC_MON" --connected=off; }

# --- heartbeat --------------------------------------------------------------
#   undocked            -> mark "unplugged" and tell the desktop to take everything (over Wi-Fi)
#   docked after unplug -> go to split
#   docked otherwise    -> put back any monitor that isn't where the mode wants it
# The "still here" touch to the desktop runs in its own loop (see daemon): BetterDisplay calls
# can hang for seconds while macOS sets up new monitors, and a late touch makes the desktop take over.
# Monitors may be wired through the dock or straight into the laptop; both work.
heartbeat() {
  local cur; cur="$(cat "$STATE" 2>/dev/null)"
  if ! docked; then
    [ "$cur" != unplugged ] || return 0
    sleep 2; docked && return 0          # a strained dock can drop off USB for a moment: don't flap modes
    log "dock gone -> unplugged"
    echo unplugged > "$STATE"
    # Monitors wired straight into the laptop are still connected: let them go so they fall to the desktop
    "$BD" set --namelike="$DDC_MON" --connected=off >/dev/null 2>&1
    "$BD" set --namelike="$REL_MON" --connected=off >/dev/null 2>&1
    "${SSH[@]}" "bash ~/$REMOTE_DIR/mini-watch.sh now" >/dev/null 2>&1   # desktop's stale check covers us if this fails
  elif [ "$cur" = unplugged ]; then
    log "dock back"; wait_for "$DL_MON"; sleep 1
    # In the background, with the state set first: the loop must keep its heartbeat going,
    # or the desktop sees it go stale mid-switch and grabs the monitors back.
    echo split > "$STATE"; "$0" split &
  else
    [ -d "$LOCK" ] && return 0           # a switch is running; it handles everything
    # Keep each monitor where the mode wants it. Covers cables plugged in after the switch, in any order,
    # and BetterDisplay re-applying a disconnect it remembers from before the cable was pulled.
    local rel in; rel="$(state "$REL_MON")"
    if [ "$cur" = mini ] && [ "$rel" = on ]; then
      log "$REL_MON on laptop in mini mode -> releasing"; L --namelike="$REL_MON" --connected=off
    elif [ "$cur" != mini ] && [ "$rel" = off ]; then
      log "$REL_MON released in $cur mode -> laptop"; rel_laptop
    fi
    [ "$cur" != laptop ] || return 0
    [ "$(state "$DDC_MON")" = on ] && { log "$DDC_MON on laptop in $cur mode -> releasing"; L --namelike="$DDC_MON" --connected=off; }
    # Its auto input switch jumps to a cable plugged in late, even one the laptop has released (black screen)
    in="$("${SSH[@]}" "$BD get --namelike=$(printf %q "$DDC_MON") --ddc --vcp=inputSelect" 2>/dev/null)"
    case "$in" in ''|*[!0-9]*|"$DDC_INPUT_MINI") ;;   # asleep, unreadable, or right
      *) log "$DDC_MON on input $in in $cur mode -> $DDC_INPUT_MINI"; M --namelike="$DDC_MON" --ddc="$DDC_INPUT_MINI" --vcp=inputSelect ;;
    esac
  fi
}
if [ "$MODE" = daemon ]; then
  while :; do
    case "$(cat "$STATE" 2>/dev/null)" in mini|unplugged) ;; *) "${SSH[@]}" "touch $ALIVE" 2>/dev/null ;; esac
    sleep 2
  done &
  # A loop, not launchd StartInterval: launchd won't relaunch a short job more than every 10s.
  while :; do heartbeat; [ "$(cat "$STATE" 2>/dev/null)" = unplugged ] && sleep 8; sleep 2; done
fi

# --- switching --------------------------------------------------------------
case "$MODE" in laptop|mini|split) ;; *) echo "usage: desk.sh laptop|mini|split|daemon"; exit 1;; esac
mkdir "$LOCK" 2>/dev/null || exit 0     # ignore presses while a switch runs
trap 'rmdir "$LOCK"' EXIT

log "switch $(cat "$STATE" 2>/dev/null || echo unknown) -> $MODE"
echo "$MODE" > "$STATE"   # before switching, so the heartbeat keeps running during a slow switch
case "$MODE" in
  laptop) "${SSH[@]}" "touch $ALIVE";  dl_laptop & rel_laptop & ddc_laptop & wait ;;
  mini)   "${SSH[@]}" "rm -f $ALIVE";  ddc_mini  & rel_mini   & dl_mini    & wait ;;
  split)  "${SSH[@]}" "touch $ALIVE";  rel_laptop & dl_laptop & ddc_mini   & wait ;;
esac
log "done: $MODE"
