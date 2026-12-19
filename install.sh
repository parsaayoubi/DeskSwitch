#!/bin/bash
# Run on the laptop. Installs the heartbeat here, the watcher on the desktop (over ssh),
# and three launcher apps for Stream Deck "Open" actions.
#   ./install.sh              install / update
#   ./install.sh --uninstall  remove launch agents and launchers (leaves the repo and logs)
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
[ -f "$DIR/config.sh" ] || { echo "Copy config.example.sh to config.sh and fill it in first."; exit 1; }
. "$DIR/config.sh"
grep -q CHANGE-ME "$DIR/config.sh" && { echo "config.sh still has CHANGE-ME values. Fill them in first."; exit 1; }

HB=dev.desk-switch.heartbeat; WATCH=dev.desk-switch.watch
APPS="$HOME/Applications/Desk Switch"
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=5 "$MINI_HOST")

plist() {   # label, then ProgramArguments
  local label="$1"; shift
  printf '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n'
  printf '<plist version="1.0"><dict>\n  <key>Label</key><string>%s</string>\n  <key>ProgramArguments</key><array>' "$label"
  printf '<string>%s</string>' "$@"
  printf '</array>\n  <key>RunAtLoad</key><true/>\n  <key>KeepAlive</key><true/>\n</dict></plist>\n'
}
reload() { launchctl bootout "gui/$(id -u)/$1" 2>/dev/null || true; launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/$1.plist"; }

if [ "${1:-}" = --uninstall ]; then
  launchctl bootout "gui/$(id -u)/$HB" 2>/dev/null || true
  rm -f "$HOME/Library/LaunchAgents/$HB.plist"; rm -rf "$APPS"
  "${SSH[@]}" "launchctl bootout gui/\$(id -u)/$WATCH 2>/dev/null; rm -f ~/Library/LaunchAgents/$WATCH.plist" || echo "desktop unreachable; remove $WATCH there by hand"
  echo "Uninstalled."; exit 0
fi

echo "Checking desktop..."
"${SSH[@]}" "test -x $BD" || { echo "Can't reach $MINI_HOST over ssh, or $BD is missing there. See README: Setup."; exit 1; }
test -x "$BD" || { echo "$BD is missing here. See README: Setup."; exit 1; }

echo "Installing watcher on desktop..."
"${SSH[@]}" "mkdir -p ~/$REMOTE_DIR ~/Library/LaunchAgents"
scp -q "$DIR/mini-watch.sh" "$DIR/config.sh" "$MINI_HOST:$REMOTE_DIR/"
plist "$WATCH" /bin/bash -c "exec /bin/bash ~/$REMOTE_DIR/mini-watch.sh daemon" \
  | "${SSH[@]}" "cat > ~/Library/LaunchAgents/$WATCH.plist; launchctl bootout gui/\$(id -u)/$WATCH 2>/dev/null; launchctl bootstrap gui/\$(id -u) ~/Library/LaunchAgents/$WATCH.plist"

echo "Installing heartbeat here..."
mkdir -p "$HOME/Library/LaunchAgents"
chmod +x "$DIR/desk.sh" "$DIR/mini-watch.sh"
plist "$HB" /bin/bash "$DIR/desk.sh" daemon > "$HOME/Library/LaunchAgents/$HB.plist"
reload "$HB"

echo "Creating Stream Deck launchers in $APPS..."
mkdir -p "$APPS"
for pair in "Laptop:laptop" "Mini:mini" "Split:split"; do
  osacompile -o "$APPS/Desk - ${pair%%:*}.app" \
    -e "do shell script quoted form of \"$DIR/desk.sh\" & \" ${pair##*:} > /dev/null 2>&1 &\"" 2>/dev/null
done

echo "Done. Point three Stream Deck System > Open actions at the apps in $APPS."
