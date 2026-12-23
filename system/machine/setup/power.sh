# setup/power.sh — THE CHARGER AND THE BATTERY, shared by the screen (run.sh)
# and the installer's build (install-build.sh): one reading, sourced. Needs
# POWER (the power-supply folder); sets ac, batt and on_battery.
# shellcheck shell=bash
# The same signals the kernel's test battery fakes (updates/battery-test.nix).
# A charger that does not keep up — online, and the battery still discharging —
# counts as the battery (2026-12-04, the dev box's USB-C hub).
ac=1; batt=""; on_battery=0; power_at=0
read_power() {
  local d t online=0 any_mains=0 cap="" st=""
  for d in "$POWER"/*; do
    [ -r "$d/type" ] || continue
    t=$(cat "$d/type" 2>/dev/null)
    case $t in
      Mains | USB | USB_C | USB_PD | USB_PD_DRP | Wireless)
        any_mains=1
        [ "$(cat "$d/online" 2>/dev/null)" = 1 ] && online=1 ;;
      Battery)
        [ "$(cat "$d/present" 2>/dev/null || echo 1)" = 1 ] || continue
        [ -n "$cap" ] && continue
        cap=$(cat "$d/capacity" 2>/dev/null); st=$(cat "$d/status" 2>/dev/null) ;;
    esac
  done
  batt=$cap
  if [ -z "$cap" ]; then ac=1; on_battery=0; return 0; fi   # a desktop: no battery at all
  ac=$online
  [ "$any_mains" = 1 ] || ac=0
  on_battery=0
  if [ "$ac" = 0 ] || [ "$st" = Discharging ]; then on_battery=1; fi
}
