# desk-switch

One button to move your desk monitors between a MacBook and a Mac mini. Press a key on a Stream Deck (or run a command), and every monitor switches to the right Mac. Unplug the laptop and the mini takes over every monitor. Plug the laptop back in and everything goes back to how it was.

## The problem

My desk has a MacBook, a Mac mini and three external monitors. The MacBook comes and goes. The mini always stays. I wanted to switch the monitors between the two computers with one press, without reaching behind each monitor for its input button.

Most monitor switchers send the monitor a command over DDC/CI, a standard way for a computer to control a monitor through the video cable. That works only under certain conditions, and most setups break at least one:

- **A Mac can usually only talk to a monitor that is showing it.** If the monitor shows the other Mac, this Mac's commands go nowhere.
- **Some monitors ignore DDC completely.**
- **Monitors driven through DisplayLink** (common on docks) get no DDC on macOS.
- **macOS doesn't notice when a monitor switches away.** Your cursor and windows can still end up on a screen you can't see.
- **Unplugging the laptop leaves monitors black,** or showing nothing useful.
- **Reconnecting over HDMI can wash out the colors,** because macOS sometimes picks the wrong color format.

desk-switch works around all of these.

## Modes

| Mode | Monitor 1 | Monitor 2 | Monitor 3 |
|---|---|---|---|
| `laptop` | MacBook | MacBook | MacBook |
| `mini` | Mac mini | Mac mini | Mac mini |
| `split` | MacBook | MacBook | Mac mini |

Pressing a mode always re-applies it. Pressing the current mode does nothing visible, and the same press fixes things if a monitor was switched by hand. Presses during a switch are ignored.

Two things happen automatically:
- **Unplug the MacBook:** the Mac mini takes every monitor within a few seconds.
- **Plug it back in:** you're back in `split` mode, whatever order you plug the cables in.

## How it works

Each monitor is cabled to both Macs, on two different inputs. The scripts switch each monitor in whatever way that monitor allows. There are three kinds:

| Kind | What's special about it | How it switches |
|---|---|---|
| **DDC monitor** | Accepts input switch commands. | The Mac mini sends the command. It's always wired straight into this monitor, so it can reach the monitor whichever input is showing. |
| **Release monitor** | Ignores standard DDC input switching. | The Mac giving the monitor up disconnects it in software. The monitor loses that signal, and its **auto input switch** falls over to the other Mac. If it takes its maker's own input command (many LGs do: `REL_INPUT_LAPTOP` / `REL_INPUT_MINI`), both Macs also send that, which is more reliable: some monitors' auto input switch never settles on a laptop's HDMI port and keeps dropping the link. |
| **DisplayLink monitor** | No DDC through DisplayLink. | Like the release monitor, except that on the laptop, quitting DisplayLink Manager is the release. |

Disconnecting in software is also how windows get handled. When a Mac stops showing a monitor, macOS treats that monitor as unplugged and moves its windows to the screens you can see.

**Unplugging.** A small loop on the laptop checks for the dock every 2 seconds and tells the mini "still here":

- When the dock disappears, the laptop tells the mini over Wi-Fi to take every monitor. That takes about 3 seconds.
- If that message never arrives (lid closed, laptop asleep), the mini notices the missing check-ins after about 30 seconds and takes over anyway.
- When the dock comes back, the laptop switches to `split`.
- If the dock drops off for a moment (a loose cable or a flaky dock), nothing happens. It has to be gone for 2 seconds.
- Monitors can be wired through the dock or straight into the laptop, and the cables can go back in in any order. On unplug, the laptop lets go of any that are still connected. While docked, the loop keeps each monitor where the current mode wants it: a monitor whose cable went in after the switch, one that BetterDisplay keeps disconnected from before the unplug, or a DDC monitor whose auto input switch jumped to a new cable is put back within a few seconds.

While unplugged, the loop only checks for the dock every 10 seconds, with no network traffic, so the battery cost is negligible.

**Colors.** After a monitor reconnects over HDMI, macOS sometimes picks a TV-style color format (YCbCr, limited range), and the picture looks washed out. The script sets the monitor back to RGB full range directly.

## Prerequisites

**Hardware:**
- A MacBook with a dock, and a Mac mini (or any desktop Mac) that stays at the desk. Both on the same network.
- Three monitors, each with a free input for the second Mac:
  - one that accepts DDC (most do),
  - one with an **auto input switch** setting,
  - and, if your MacBook needs DisplayLink for its third display, that one on DisplayLink. It also needs to fall back to the other input when it loses its signal.
- The right cables, so each monitor connects to both Macs. The Mac mini has to be wired straight into the DDC monitor.
- Optionally, an Elgato Stream Deck.

The scripts are written for one monitor of each kind. If your setup is different, edit the `rel_*`, `dl_*` and `ddc_*` functions in `desk.sh`. They're a few lines each.

**Software, on both Macs:**
- [BetterDisplay](https://github.com/waydabber/BetterDisplay), running. Some features used here may need **BetterDisplay Pro**, such as disconnecting displays.
- BetterDisplay's command line tool: Settings → Application → **Install CLI Tool**. Use this one, not the Homebrew one, which can mismatch your app version.
- BetterDisplay integration turned on: Settings → Application → **Enable CLI and MCP access and notification based integration**.
- **Remote Login** turned on, on the Mac mini (System Settings → General → Sharing).

**Monitor menus:**
- On the release and DisplayLink monitors, turn on **auto input switch**. Brands name it differently: *Auto Source Switch*, *Auto Input Switch*, *Input Detect*.
- On the DDC monitor, turn on **DDC/CI**, if the menu has it.

## Install

**1. SSH from the MacBook to the Mac mini, with no password prompts:**
```bash
ssh-copy-id -i ~/.ssh/id_ed25519.pub you@Your-Mac-mini.local
ssh-add --apple-use-keychain ~/.ssh/id_ed25519   # only if the key has a passphrase
```
Add this to `~/.ssh/config` on the MacBook:
```
Host mini
  HostName Your-Mac-mini.local
  User you
  ControlMaster auto
  ControlPath ~/.ssh/cm-%r@%h:%p
  ControlPersist 30m

Host *
  UseKeychain yes
  AddKeysToAgent yes
```
Check it: `ssh -o BatchMode=yes mini true` should finish without asking for anything.

**2. Fill in your config** on the MacBook:
```bash
cp config.example.sh config.sh
```
These commands find the values it needs:
```bash
betterdisplaycli get --identifiers | grep '"name"'               # monitor names
betterdisplaycli get --namelike=NAME --ddc --vcp=inputSelect      # the DDC monitor's current input code
ioreg -p IOUSB -w0 | grep -o '+-o [^<]*'                         # your dock's USB name
betterdisplaycli get --namelike=NAME --connectionModeList         # color modes for the release monitor
```
To get both input codes for the DDC monitor, switch it to each Mac by hand and read the code each time. Common codes: 15 = DP1, 16 = DP2, 17 = HDMI1, 18 = HDMI2. USB-C codes vary by brand.

**3. Install** (on the MacBook):
```bash
./install.sh
```
This copies the watcher and your config to the Mac mini, starts the background jobs on both Macs, and creates three launcher apps in `~/Applications/Desk Switch`. If you change `config.sh` or the scripts later, run it again: the background jobs keep running the old code until it restarts them.

To remove everything: `./install.sh --uninstall`.

## Run

**Stream Deck:** drag **System → Open** onto three keys, and point them at `Desk - Laptop.app`, `Desk - Mini.app` and `Desk - Split.app` in `~/Applications/Desk Switch`. The launchers run the switch in the background, so no Terminal window opens.

**Terminal:**
```bash
./desk.sh laptop
./desk.sh mini
./desk.sh split
```

Logs are in `~/.desk_switch.log` on both Macs. Lines like `desktop failed: --connected=off` are harmless: that display was already disconnected.

## Tuning

These are all in `config.sh`.

| Setting | Default | Change it when |
|---|---|---|
| `STALE` | 8s | The Mac mini takes over when it shouldn't (raise it), or too slowly after the lid closes (lower it) |
| `DL_WAIT` | 12s | The DisplayLink monitor bounces back to the Mac mini (raise it) |
| `REL_COLOR_MODE` | `SDR RGB Full` | Your monitor lists a different full-range mode, or you want to skip the color fix (leave it empty) |

## License

MIT
