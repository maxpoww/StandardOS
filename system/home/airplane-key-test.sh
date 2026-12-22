#!/usr/bin/env bash
# airplane-key-test.sh [airplane-key.sh] — the airplane key's command (and
# the Wi-Fi key's, `airplane-key wifi`) run against made-up nmcli, rfkill,
# bluetoothctl and dock (waverunner-ctl) and a made-up list of input devices
# (checks.airplane-key). Builds nothing: needs bash, coreutils, awk and grep.
#
#   bash system/home/airplane-key-test.sh
#
# The radios "are" files the stand-ins read and write; what was DONE (a radio
# switched, a block set or lifted, Bluetooth powered) is written to $LOG, so a
# case reads back exactly what the key did, and that it did nothing when the
# kernel or the firmware had already acted. The dock is away unless a case
# says otherwise ($W/dock: none, old — one from before the verb —, or up).
set -u
case ${BASH_SOURCE[0]} in */*) here=${BASH_SOURCE[0]%/*} ;; *) here=. ;; esac
script=${1:-$here/airplane-key.sh}
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
mkdir -p "$W/bin"
export LOG=$W/log W XDG_STATE_HOME=$W/state AIRPLANE_KEY_DEVICES=$W/devices AIRPLANE_KEY_SETTLE=0.2
export AIRPLANE_KEY_CTL=$W/bin/waverunner-ctl
export PATH="$W/bin:$PATH"

# (Each stand-in starts with this bash's own path: a build has no /usr/bin/env.)
{ echo "#!$BASH"; cat <<'EOF'
case "$*" in
  "-t -f WIFI radio") cat "$W/wifi" ;;
  "radio wifi off") echo "wifi off" >> "$LOG"; echo disabled > "$W/wifi" ;;
  "radio wifi on") echo "wifi on" >> "$LOG"; echo enabled > "$W/wifi" ;;
  *) exit 1 ;;
esac
EOF
} > "$W/bin/nmcli"
# rfkill: the radios are the lines of $W/rfkill, "TYPE SOFT HARD".
{ echo "#!$BASH"; cat <<'EOF'
case "$1" in
  --noheadings) cat "$W/rfkill" ;;
  block|unblock)
    echo "rfkill $*" >> "$LOG"
    s=blocked; [ "$1" = unblock ] && s=unblocked
    awk -v t="$2" -v s="$s" '$1 == t { $2 = s } { print }' "$W/rfkill" > "$W/rfkill.new" && mv "$W/rfkill.new" "$W/rfkill" ;;
  *) exit 1 ;;
esac
EOF
} > "$W/bin/rfkill"
{ echo "#!$BASH"; cat <<'EOF'
echo "bluetoothctl $*" >> "$LOG"
EOF
} > "$W/bin/bluetoothctl"
# The dock: its Airplane mode switch ($W/switch), and what it does to the
# radios as the gear's switch does (Wi-Fi's switch, Bluetooth blocked).
{ echo "#!$BASH"; cat <<'EOF'
case $(cat "$W/dock" 2>/dev/null) in
  up) ;;
  old) echo "daemon refused command: unknown command" >&2; exit 1 ;;
  *) echo "cannot connect to daemon" >&2; exit 1 ;;
esac
[ "$1" = airplane ] || exit 1
shift
echo "dock airplane $*" >> "$LOG"
on=$(cat "$W/switch" 2>/dev/null || echo false)
radios() {
  echo "$1" > "$W/wifi"
  awk -v s="$2" '$1 == "bluetooth" { $2 = s } { print }' "$W/rfkill" > "$W/rfkill.new" && mv "$W/rfkill.new" "$W/rfkill"
}
case "$*" in
  on) on=true; radios disabled blocked ;;
  off) on=false; radios enabled unblocked ;;
  "mark on") on=true ;;
  "mark off") on=false ;;
  *) exit 1 ;;
esac
echo "$on" > "$W/switch"
echo "{\"airplane\":$on}"
EOF
} > "$W/bin/waverunner-ctl"
chmod +x "$W/bin"/*

fails=0
is() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 — got [$2], wanted [$3]"; fails=$((fails + 1)); fi; }
did() { if [ -s "$LOG" ]; then paste -sd, "$LOG"; else echo nothing; fi; }
press() { : > "$LOG"; "$BASH" -euo pipefail "$script" "$@" > "$W/said" 2>&1; }
# A machine: Wi-Fi's switch, then its radios; no dock, its switch off.
machine() { echo "$1" > "$W/wifi"; printf '%s\n' "${@:2}" > "$W/rfkill"; rm -rf "$W/state" "$W/switch"; echo none > "$W/dock"; }
switch() { cat "$W/switch" 2>/dev/null || echo false; }

# Input devices as /proc/bus/input/devices prints them. KEY_RFKILL is key 247:
# bit 55 of the fourth word (81000300000000 there, a real Intel HID's map);
# KEY_WLAN (238) alone is bit 46 of it (400000000000).
device() { # <handlers> <key map>
  printf 'I: Bus=0019 Vendor=0000 Product=0000 Version=0000\nN: Name="hotkeys"\nP: Phys=\nH: Handlers=%s\nB: PROP=0\nB: EV=13\nB: KEY=%s\nB: MSC=10\n\n' "$1" "$2"
}
keyboard() { device "sysrq kbd event0 leds" "402000000 3803078f800d001 feffffdfffefffff fffffffffffffffe"; }

# 1. The kernel's rfkill handler on a device that sends the key: it switched
#    the radios itself; the key adds nothing.
{ keyboard; device "kbd rfkill event1 " "81000300000000 5000004000 1e294000000020 0"; } > "$W/devices"
machine disabled "wlan blocked unblocked" "bluetooth blocked unblocked"
press
is "the kernel takes the key: nothing added" "$(did)" nothing
is "…and it says why" "$(grep -c "the kernel switches the radios" "$W/said")" 1

# 2. The same handler on a device that only has the Wi-Fi key: not this key's.
{ keyboard; device "kbd rfkill event1" "400000000000 0 0 0"; } > "$W/devices"
machine enabled "wlan unblocked unblocked" "bluetooth unblocked unblocked"
press
is "a device with the handler but no airplane key: the key is ours" "$(did)" \
  "bluetoothctl power off,rfkill block bluetooth,wifi off"

# 3. Nobody takes it: off, then back — Bluetooth too, as it was on.
keyboard > "$W/devices"
machine enabled "wlan unblocked unblocked" "bluetooth unblocked unblocked"
press
is "radios on: airplane mode on (Bluetooth powered off, then blocked)" "$(did)" \
  "bluetoothctl power off,rfkill block bluetooth,wifi off"
press
is "pressed again: Wi-Fi back, Bluetooth unblocked then powered" "$(did)" \
  "wifi on,rfkill unblock bluetooth,bluetoothctl power on"

# 4. Bluetooth was off before: it stays off after airplane mode.
machine enabled "wlan unblocked unblocked" "bluetooth blocked unblocked"
press
is "Bluetooth already off: only Wi-Fi goes off" "$(did)" "wifi off"
press
is "…and only Wi-Fi comes back" "$(did)" "wifi on"

# 5. Only Bluetooth on (Wi-Fi turned off by hand): it is a radio on, so off.
machine disabled "wlan unblocked unblocked" "bluetooth unblocked unblocked"
press
is "Wi-Fi off, Bluetooth on: airplane mode on" "$(did)" \
  "bluetoothctl power off,rfkill block bluetooth,wifi off"

# 6. The firmware switches the radios a moment after the press: nothing added.
machine enabled "wlan unblocked unblocked" "bluetooth unblocked unblocked"
: > "$LOG"
AIRPLANE_KEY_SETTLE=1 "$BASH" -euo pipefail "$script" > "$W/said" 2>&1 &
sleep 0.3
printf 'wlan blocked unblocked\nbluetooth blocked unblocked\n' > "$W/rfkill"
wait
is "the firmware's own switch: nothing added" "$(did)" nothing
is "…and it says why" "$(grep -c "changed by themselves" "$W/said")" 1

# 7. A firmware switch that is a HARD block, made before the press got here:
#    the soft side follows it in step (off with it now, back with it later).
machine enabled "wlan unblocked blocked" "bluetooth unblocked blocked"
press
is "hard-blocked by the firmware: soft-blocked in step" "$(did)" \
  "bluetoothctl power off,rfkill block bluetooth,wifi off"
# …the firmware lets go at the next press, before it gets here:
awk '{ $3 = "unblocked"; print }' "$W/rfkill" > "$W/rfkill.new" && mv "$W/rfkill.new" "$W/rfkill"
press
is "…and back in step when the firmware lets go" "$(did)" "wifi on,rfkill unblock bluetooth,bluetoothctl power on"

# 8. No Bluetooth radio at all: Wi-Fi only, and bluetoothctl is never run.
machine enabled "wlan unblocked unblocked"
press
is "no Bluetooth: Wi-Fi off" "$(did)" "wifi off"
press
is "no Bluetooth: Wi-Fi back" "$(did)" "wifi on"

# 9. No NetworkManager answering, no radios: nothing breaks, nothing to do but say so.
machine enabled
rm -f "$W/wifi"
press; rc=$?
is "nothing answers: the key still ends well" "$rc" 0

# 10. The dock answers: the key is its Airplane mode switch, which lights;
#     the key itself switches nothing.
keyboard > "$W/devices"
machine enabled "wlan unblocked unblocked" "bluetooth unblocked unblocked"
echo up > "$W/dock"
press
is "the dock answers: its switch does it" "$(did)" "dock airplane on"
is "…and the switch is on" "$(switch)" true
press
is "pressed again: the dock's switch brings them back" "$(did)" "dock airplane off"
is "…and the switch is off" "$(switch)" false

# 11. The switch says on, but a radio came back by another hand: the radios
#     decide, and the dock is asked for on again (not toggled off).
machine enabled "wlan unblocked unblocked" "bluetooth blocked unblocked"
echo up > "$W/dock"; echo true > "$W/switch"
press
is "a radio on under a lit switch: on again" "$(did)" "dock airplane on"

# 12. A dock from before the verb: the key's own way, as before.
machine enabled "wlan unblocked unblocked" "bluetooth unblocked unblocked"
echo old > "$W/dock"
press
is "a dock without the verb: the key does it" "$(did)" \
  "bluetoothctl power off,rfkill block bluetooth,wifi off"

# 13. On through the dock with Bluetooth off, then the dock gone: the key's
#     own way still keeps Bluetooth off.
machine enabled "wlan unblocked unblocked" "bluetooth blocked unblocked"
echo up > "$W/dock"
press
is "on through the dock, Bluetooth off before" "$(did)" "dock airplane on"
echo none > "$W/dock"
press
is "…back without the dock: only Wi-Fi" "$(did)" "wifi on"

# 14. The kernel takes the key: no radio touched, the dock's switch FOLLOWS
#     (moves alone): on when no radio is left on, off when one is.
{ keyboard; device "kbd rfkill event1 " "81000300000000 5000004000 1e294000000020 0"; } > "$W/devices"
machine enabled "wlan blocked unblocked" "bluetooth blocked unblocked"
echo up > "$W/dock"
press
is "the kernel turned them off: the switch is only marked on" "$(did)" "dock airplane mark on"
is "…and it lights" "$(switch)" true
printf 'wlan unblocked unblocked\nbluetooth unblocked unblocked\n' > "$W/rfkill"
press
is "the kernel brought them back: the switch is only marked off" "$(did)" "dock airplane mark off"
is "…and it goes off" "$(switch)" false

# 15. The firmware switches the radios during the wait: only the switch follows.
keyboard > "$W/devices"
machine enabled "wlan unblocked unblocked" "bluetooth unblocked unblocked"
echo up > "$W/dock"
: > "$LOG"
AIRPLANE_KEY_SETTLE=0.6 "$BASH" -euo pipefail "$script" > "$W/said" 2>&1 &
sleep 0.3
printf 'wlan blocked unblocked\nbluetooth blocked unblocked\n' > "$W/rfkill"
wait
is "the firmware's own switch: the dock's switch only marked" "$(did)" "dock airplane mark on"

# 16. THE WI-FI KEY, nobody else taking it: Wi-Fi alone, off and back;
#     Bluetooth never touched. Back on, the dock's airplane mode is over.
keyboard > "$W/devices"
machine enabled "wlan unblocked unblocked" "bluetooth unblocked unblocked"
press wifi
is "the Wi-Fi key: Wi-Fi off, nothing else" "$(did)" "wifi off"
press wifi
is "…again: Wi-Fi on (no dock to tell)" "$(did)" "wifi on"
machine disabled "wlan unblocked unblocked" "bluetooth blocked unblocked"
echo up > "$W/dock"; echo true > "$W/switch"
press wifi
is "Wi-Fi on under airplane mode: the dock's switch marked off" "$(did)" "wifi on,dock airplane mark off"
is "…Bluetooth left off" "$(awk '$1 == "bluetooth" { print $2 }' "$W/rfkill")" blocked

# 17. The kernel's handler on a device that sends KEY_WLAN: the Wi-Fi key is
#     the kernel's; the airplane key's device map does not make it so.
{ keyboard; device "kbd rfkill event1" "400000000000 0 0 0"; } > "$W/devices"
machine enabled "wlan blocked unblocked" "bluetooth unblocked unblocked"
press wifi
is "the kernel takes the Wi-Fi key: nothing added" "$(did)" nothing
is "…and it says why" "$(grep -c "the kernel switches the radios" "$W/said")" 1
echo up > "$W/dock"; echo true > "$W/switch"
printf 'wlan unblocked unblocked\nbluetooth blocked unblocked\n' > "$W/rfkill"
press wifi
is "…Wi-Fi back by the kernel: the switch only marked off" "$(did)" "dock airplane mark off"
{ keyboard; device "kbd rfkill event1 " "81000300000000 5000004000 1e294000000020 0"; } > "$W/devices"
machine enabled "wlan unblocked unblocked" "bluetooth unblocked unblocked"
press wifi
is "a handler on the airplane key only: the Wi-Fi key is ours" "$(did)" "wifi off"

# 18. The Wi-Fi key's firmware switch, and a word it does not take.
keyboard > "$W/devices"
machine enabled "wlan unblocked unblocked" "bluetooth unblocked unblocked"
: > "$LOG"
AIRPLANE_KEY_SETTLE=0.6 "$BASH" -euo pipefail "$script" wifi > "$W/said" 2>&1 &
sleep 0.3
printf 'wlan blocked unblocked\nbluetooth unblocked unblocked\n' > "$W/rfkill"
wait
is "the firmware's Wi-Fi switch: nothing added" "$(did)" nothing
press bluetooth; rc=$?
is "an unknown key word: refused" "$rc" 2

if [ "$fails" -eq 0 ]; then echo "airplane-key: all good"; else echo "airplane-key: $fails FAILED"; exit 1; fi
