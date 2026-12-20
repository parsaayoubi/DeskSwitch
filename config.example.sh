# desk-switch config. Copy to config.sh (git-ignored) and fill in.
# Used by desk.sh on the laptop and by mini-watch.sh on the desktop (install.sh copies it there).

# --- Macs ---------------------------------------------------------------
MINI_HOST="mini"                        # ssh host for the desktop Mac (an alias from ~/.ssh/config works best)
REMOTE_DIR="desk-switch"                # where install.sh puts the scripts on the desktop, relative to its home
BD="/usr/local/bin/betterdisplaycli"    # installed by BetterDisplay: Settings > Application > Install CLI Tool
DOCK_USB_NAME="CHANGE-ME"               # part of the dock's USB name; find it with: ioreg -p IOUSB -w0 | grep -o '+-o [^<]*'

# --- Monitors -------------------------------------------------------------
# Names are matched with --namelike, so part of the name is enough. List them with:
#   betterdisplaycli get --identifiers | grep '"name"'

# DDC monitor: accepts input-switch commands. Must be wired to the desktop so the desktop can always reach it.
DDC_MON="CHANGE-ME"
DDC_INPUT_LAPTOP=18                     # VCP 0x60 values; read with: betterdisplaycli get --namelike=X --ddc --vcp=inputSelect
DDC_INPUT_MINI=17

# Release monitor: ignores DDC. Switches because the Mac giving it up disconnects it,
# and the monitor's auto input switch falls to the other Mac's signal.
REL_MON="CHANGE-ME"
# Optional input-switch command for it (LG's own DDC code, VCP 0xF4; empty = rely on auto input switch alone).
# LG values: HDMI1=144, HDMI2=145, DisplayPort=208, USB-C=209. Test one: betterdisplaycli set --namelike=X --ddcAlt=208 --vcp=0xF4
REL_INPUT_LAPTOP=""
REL_INPUT_MINI=""
REL_COLOR_MODE="SDR RGB Full"         # forced after it reconnects to the laptop (deepest bit depth on offer). Empty = skip.

# DisplayLink monitor: the laptop can't DDC it. Quitting DisplayLink releases it, the desktop disconnecting it brings it back.
DL_MON="CHANGE-ME"
DL_APP="DisplayLink Manager"
DL_WAIT=12                              # max seconds to wait for it to appear after DisplayLink starts

# --- Timing ---------------------------------------------------------------
STALE=30                                # desktop takes over after this many seconds without a heartbeat (lid closed, asleep).
                                        # Normal unplugs are announced instantly; keep this long so a busy laptop is never mistaken for gone.
