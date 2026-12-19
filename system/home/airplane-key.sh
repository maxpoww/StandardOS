# airplane-key — the laptop's airplane key (XF86RFKill, hypr binds/keys.lua):
# Wi-Fi and Bluetooth off, and on again, the way the dock's own Airplane mode
# does it. (The body of the `airplane-key` command, airplane-key.nix.)
#
# THE DOCK'S TOOLS (launcher gear.rs `set_airplane`, controls.rs `apply`): Wi-Fi
# through NetworkManager (`nmcli radio wifi`), Bluetooth powered off and then
# BLOCKED (`bluetoothctl power off`, `rfkill block bluetooth`: off stays off
# across a restart), and the block lifted before it is powered on again. So the
# gear's Wi-Fi and Bluetooth pages show what the key did at their next look,
# and when Wi-Fi comes back by this key the dock ends its own airplane mode
# (gear.rs: "Wi-Fi came back by some other hand"). The gear's Airplane mode
# switch is the dock's own memory, which no command reaches: it lights only
# when it is turned on there.
#
# Bluetooth comes back only if it was on when the key turned airplane mode on
# (the dock's rule too) — remembered in $XDG_STATE_HOME/golem/airplane-key.
#
# NEVER A SECOND TOGGLE. On many laptops the press is taken before it gets here:
#   * by the KERNEL: rfkill's own input handler (CONFIG_RFKILL_INPUT, on in
#     NixOS's kernels) switches every radio over on KEY_RFKILL from a device it
#     is attached to: /proc/bus/input/devices names it among that device's
#     handlers ("rfkill"). The dev box's own two hotkey devices (Intel HID
#     events, Ideapad extra buttons) have it: a bind that switched the radios
#     over again would have undone every press there.
#   * by the FIRMWARE, which switches the radios itself, a moment later.
# So: a device that sends KEY_RFKILL with the kernel's handler on it means the
# kernel did it, and nothing is added. Otherwise the radios are read, half a
# second goes by, and they are read again: anything that moved meanwhile was
# the firmware's doing, and nothing is added either. Only a press nobody else
# took is acted on. (Not told apart: which device a press came from. A laptop
# whose own key is the kernel's, with a second keyboard whose key is not, gets
# nothing from the second one.)
#
# Run by hand, it does what the key does. AIRPLANE_KEY_DEVICES (the input
# devices' list) and AIRPLANE_KEY_SETTLE (the seconds given) are its test's.

devices=${AIRPLANE_KEY_DEVICES:-/proc/bus/input/devices}
settle=${AIRPLANE_KEY_SETTLE:-0.5}
memory=${XDG_STATE_HOME:-$HOME/.local/state}/golem/airplane-key

# The kernel's rfkill handler sits on a device that sends KEY_RFKILL: key 247,
# bit 55 of the fourth word of the device's key map (64-bit words in hex,
# highest first, as /proc prints them).
kernel_takes_it() {
  [ -r "$devices" ] || return 1
  awk '
    /^I:/ { h = ""; k = "" }
    /^H: Handlers=/ { h = " " substr($0, 13) " " }
    /^B: KEY=/ { k = substr($0, 8) }
    /^$/ { judge() }
    END { judge(); exit !found }
    function judge(   w, c, x) {
      if (h ~ / rfkill / && k != "") {
        c = split(k, w, " ")
        if (c >= 4) {
          x = w[c - 3]
          while (length(x) < 16) x = "0" x
          if (index("89abcdef", substr(x, 3, 1))) found = 1
        }
      }
      h = ""; k = ""
    }' "$devices"
}

# Every radio's blocks, one a line: TYPE SOFT HARD.
blocks() { rfkill --noheadings --output TYPE,SOFT,HARD 2>/dev/null || true; }
# What the radios say: NetworkManager's Wi-Fi switch, then the blocks.
radios() {
  nmcli -t -f WIFI radio 2>/dev/null || true
  blocks
}
wifi_on() { [ "$(nmcli -t -f WIFI radio 2>/dev/null || true)" = enabled ]; }
has_bt() { blocks | awk '$1 == "bluetooth" { f = 1 } END { exit !f }'; }
# Bluetooth on, as far as the switches of this system go: a radio the software
# does not block (the dock blocks the one it turns off). A HARD block is the
# firmware's own switch: the key's soft side follows it in step — off with it,
# back with it — like Wi-Fi's switch in NetworkManager, which a hard block
# leaves "enabled" too.
bt_on() { blocks | awk '$1 == "bluetooth" && $2 == "unblocked" { f = 1 } END { exit !f }'; }

if kernel_takes_it; then
  echo "airplane-key: the kernel switches the radios for this key — nothing added"
  exit 0
fi
before=$(radios)
sleep "$settle"
if [ "$(radios)" != "$before" ]; then
  echo "airplane-key: the radios changed by themselves (the firmware's key) — nothing added"
  exit 0
fi

mkdir -p "${memory%/*}"
if wifi_on || bt_on; then
  if bt_on; then
    rm -f "$memory"
    timeout 5 bluetoothctl power off >/dev/null 2>&1 || true
    rfkill block bluetooth || true
  else
    echo bluetooth-off > "$memory"
  fi
  nmcli radio wifi off || true
  echo "airplane-key: airplane mode on"
else
  nmcli radio wifi on || true
  if has_bt && ! grep -qx bluetooth-off "$memory" 2>/dev/null; then
    rfkill unblock bluetooth || true
    sleep 0.4
    timeout 5 bluetoothctl power on >/dev/null 2>&1 || true
  fi
  rm -f "$memory"
  echo "airplane-key: airplane mode off"
fi
