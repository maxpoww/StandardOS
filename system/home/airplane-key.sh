# airplane-key [wifi] — the laptop's airplane key (XF86RFKill) and, with
# `wifi`, the Wi-Fi key some keyboards have instead (XF86WLAN); both bound in
# hypr binds/keys.lua. (The body of the `airplane-key` command,
# airplane-key.nix.)
#
# THE AIRPLANE KEY is the gear's Airplane mode switch (launcher gear.rs
# `set_airplane`): Wi-Fi and Bluetooth off, and on again. When the dock
# answers, the dock does it — `waverunner-ctl airplane on|off`, the very
# switch, which lights, and its Wi-Fi and Bluetooth pages show it. When it
# does not (not running, or a dock from before the verb), the key does it
# itself with the dock's own tools: Wi-Fi through NetworkManager (`nmcli radio
# wifi`), Bluetooth powered off and then BLOCKED (`bluetoothctl power off`,
# `rfkill block bluetooth`: off stays off across a restart), the block lifted
# before it is powered on again; the pages show it at their next look, and
# when Wi-Fi comes back by this key the dock ends its own airplane mode
# (gear.rs: "Wi-Fi came back by some other hand").
#
# Which way is decided by the RADIOS, as before, not by the switch: any radio
# on (NetworkManager's Wi-Fi switch, or a Bluetooth radio the software does
# not block) means off; all off means back on. (The verb's `on`/`off` act even
# when the switch already stands there: a radio another hand brought back
# while it was on goes off again.)
#
# Bluetooth comes back only if it was on when airplane mode went on (the
# dock's rule too: the dock keeps its own note; the key's own way remembers it
# in $XDG_STATE_HOME/golem/airplane-key, written on the dock's way too, so a
# press after the dock went away still knows).
#
# THE WI-FI KEY: Wi-Fi alone, off and on (`nmcli radio wifi`, what the gear's
# Wi-Fi switch does). Bluetooth is left as it is.
#
# NEVER A SECOND TOGGLE. On many laptops the press is taken before it gets here:
#   * by the KERNEL: rfkill's own input handler (CONFIG_RFKILL_INPUT, on in
#     NixOS's kernels) switches the radios over on KEY_RFKILL (every radio)
#     or KEY_WLAN (Wi-Fi) from a device it is attached to:
#     /proc/bus/input/devices names it among that device's handlers
#     ("rfkill"). The dev box's own two hotkey devices (Intel HID events,
#     Ideapad extra buttons) have it: a bind that switched the radios over
#     again would have undone every press there.
#   * by the FIRMWARE, which switches the radios itself, a moment later.
# So: a device that sends the key with the kernel's handler on it means the
# kernel did it. Otherwise the radios are read, half a second goes by, and
# they are read again: anything that moved meanwhile was the firmware's doing.
# Either way no radio is touched; only the dock's switch is told where the
# radios now stand (`waverunner-ctl airplane mark on|off`, which moves the
# switch alone): the airplane key marks it on when no radio is left on and off
# when one is; the Wi-Fi key only ever marks it off, when Wi-Fi is on after
# it (the dock's rule: Wi-Fi back, airplane mode over). Only a press nobody
# else took switches anything. (Not told apart: which device a press came
# from. A laptop whose own key is the kernel's, with a second keyboard whose
# key is not, gets nothing from the second one.)
#
# Run by hand, it does what the key does. AIRPLANE_KEY_DEVICES (the input
# devices' list) and AIRPLANE_KEY_SETTLE (the seconds given) are its test's;
# AIRPLANE_KEY_CTL is the dock's command (airplane-key.nix sets it: the live
# checkout's on the dev box, else waverunner-ctl from PATH).

what=${1:-airplane}
devices=${AIRPLANE_KEY_DEVICES:-/proc/bus/input/devices}
settle=${AIRPLANE_KEY_SETTLE:-0.5}
ctl=${AIRPLANE_KEY_CTL:-waverunner-ctl}
memory=${XDG_STATE_HOME:-$HOME/.local/state}/golem/airplane-key

case $what in
  airplane) key=247 ;; # KEY_RFKILL
  wifi) key=238 ;;     # KEY_WLAN
  *) echo "airplane-key: [wifi]" >&2; exit 2 ;;
esac

# The kernel's rfkill handler sits on a device that sends the key: key K is
# bit K%64 of word K/64 of the device's key map (64-bit words in hex, highest
# first, as /proc prints them; KEY_RFKILL is bit 55 of the fourth word from
# the end, KEY_WLAN bit 46 of it).
kernel_takes_it() {
  [ -r "$devices" ] || return 1
  awk -v key="$key" '
    /^I:/ { h = ""; k = "" }
    /^H: Handlers=/ { h = " " substr($0, 13) " " }
    /^B: KEY=/ { k = substr($0, 8) }
    /^$/ { judge() }
    END { judge(); exit !found }
    function judge(   w, c, x, bit, d) {
      if (h ~ / rfkill / && k != "") {
        c = split(k, w, " ")
        if (c > int(key / 64)) {
          x = w[c - int(key / 64)]
          while (length(x) < 16) x = "0" x
          bit = key % 64
          d = index("0123456789abcdef", tolower(substr(x, 16 - int(bit / 4), 1))) - 1
          if (d >= 0 && int(d / 2 ^ (bit % 4)) % 2 == 1) found = 1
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
# A radio of this type that nothing blocks, soft or hard: one that can be on.
unblocked() { blocks | awk -v t="$1" '$1 == t && $2 == "unblocked" && $3 == "unblocked" { f = 1 } END { exit !f }'; }
# After the kernel or the firmware: Wi-Fi on for real (NetworkManager's switch
# AND a Wi-Fi radio nothing blocks), Bluetooth on for real.
wifi_live() { wifi_on && unblocked wlan; }
bt_live() { unblocked bluetooth; }

# Ask the dock; true when it answered as the verb answers (an old dock, or
# none, says nothing of the kind).
dock() {
  case $(timeout 3 "$ctl" airplane "$@" 2>/dev/null || true) in
    *'"airplane":'*) return 0 ;;
  esac
  return 1
}

# Another hand took the press: only the dock's switch follows (best-effort),
# once that hand has had its moment.
follow() {
  sleep "$settle"
  if [ "$what" = wifi ]; then
    if wifi_live; then dock mark off || true; fi
  elif wifi_live || bt_live; then
    dock mark off || true
  else
    dock mark on || true
  fi
}

if kernel_takes_it; then
  echo "airplane-key: the kernel switches the radios for this key — nothing added"
  follow
  exit 0
fi
before=$(radios)
sleep "$settle"
if [ "$(radios)" != "$before" ]; then
  echo "airplane-key: the radios changed by themselves (the firmware's key) — nothing added"
  follow
  exit 0
fi

if [ "$what" = wifi ]; then
  if wifi_on; then
    nmcli radio wifi off || true
    echo "airplane-key: Wi-Fi off"
  else
    nmcli radio wifi on || true
    dock mark off || true
    echo "airplane-key: Wi-Fi on"
  fi
  exit 0
fi

mkdir -p "${memory%/*}"
if wifi_on || bt_on; then
  if bt_on; then rm -f "$memory"; else echo bluetooth-off > "$memory"; fi
  if dock on; then
    echo "airplane-key: airplane mode on (the dock's switch)"
    exit 0
  fi
  if bt_on; then
    timeout 5 bluetoothctl power off >/dev/null 2>&1 || true
    rfkill block bluetooth || true
  fi
  nmcli radio wifi off || true
  echo "airplane-key: airplane mode on"
else
  if dock off; then
    rm -f "$memory"
    echo "airplane-key: airplane mode off (the dock's switch)"
    exit 0
  fi
  nmcli radio wifi on || true
  if has_bt && ! grep -qx bluetooth-off "$memory" 2>/dev/null; then
    rfkill unblock bluetooth || true
    sleep 0.4
    timeout 5 bluetoothctl power on >/dev/null 2>&1 || true
  fi
  rm -f "$memory"
  echo "airplane-key: airplane mode off"
fi
