#!/usr/bin/env bash
# wl-rescue — A BROADCOM WI-FI ONLY `wl` DRIVES, ON THE MEDIUM, AS A RESCUE
# (U1, 2026-12-23; max-4c). UNTRIED ON HARDWARE: the lab MacBook proves it.
#
# The installer builds the owner's own system before its one restart when it
# has internet (install.nix, 5d). A Mac's Broadcom card (BCM4360 and kin) is
# driven only by Broadcom's `wl`, which the medium's own system does not
# load: such a machine was offline in the installer, and fell to the first
# start's screen (whose system, the Broadcom floor, does carry wl). The
# medium boots the very kernel the Broadcom floor was built for, so that
# floor's wl.ko — in the medium's store already — loads here as it is.
#
# ONLY AS A RESCUE: when the census says the card is one only wl drives
# (broadcomWifi, system/hardware-detect.nix), AND no wireless interface
# exists once the medium's own drivers had their chance (after the census,
# itself after udev settled). A card some driver already gave an interface
# (a BCM43602 on brcmfmac) is never taken away from it. The in-tree drivers
# that hold such a card without driving it (b43 wants firmware the medium
# lacks; bcma and ssb hold the bus core) are unloaded only then; and when wl
# brings up no interface within a few seconds, everything is put back as it
# was. It never fails the boot: it always exits 0, saying what it did.
#
# Its places come from GOLEM_WL_*, so checks.installer-wl-rescue runs this
# same file with modprobe, insmod, rmmod and the kernel stood in for
# (test/wl-rescue-test.sh).
set -u
SYS=${GOLEM_WL_SYS:-/sys}
MODULES=${GOLEM_WL_MODULES:-/proc/modules}
FACTS=${GOLEM_WL_FACTS:-/var/log/golem-audit/golem-hardware.nix}
MANIFEST=${GOLEM_WL_MANIFEST:-/etc/golem/baked-manifest.json}
KVER=${GOLEM_WL_KVER:-$(uname -r)}
WAIT=${GOLEM_WL_WAIT:-8}
TICK=${GOLEM_WL_TICK:-1}

log() { echo "wl-rescue: $*" >&2; }
# A network interface with a radio behind it.
wireless_up() {
  local d
  for d in "$SYS"/class/net/*; do
    { [ -e "$d/wireless" ] || [ -e "$d/phy80211" ]; } && return 0
  done
  return 1
}
loaded() { grep -q "^$1 " "$MODULES" 2>/dev/null; }

if ! grep -qE '^[[:space:]]*broadcomWifi[[:space:]]*=[[:space:]]*true;' "$FACTS" 2>/dev/null; then
  log "no Broadcom card that only wl drives: nothing to do"
  exit 0
fi
if wireless_up; then
  log "a wireless interface is already up: its driver keeps it"
  exit 0
fi

# wl for THIS kernel, from the Broadcom floor the medium carries.
ko=""
while IFS= read -r top; do
  for f in "$top"/kernel-modules/lib/modules/"$KVER"/kernel/net/wireless/wl.ko*; do
    case $f in *.cer) continue ;; esac
    [ -e "$f" ] || continue
    ko=$(readlink -f "$f"); break 2
  done
done < <(jq -r '.[] | select((.floorFor // "") == "broadcomWifi") | .toplevel' "$MANIFEST" 2>/dev/null)
if [ -z "$ko" ]; then
  log "no wl for kernel $KVER on this medium: the first start's system brings it"
  exit 0
fi

# The in-tree drivers holding the card without driving it: out, in the
# order their dependencies allow (the card's drivers before the bus cores).
taken=()
for m in b43 brcmsmac bcma ssb; do
  if loaded "$m"; then
    if rmmod "$m" 2>/dev/null; then taken+=("$m"); else log "could not unload $m"; fi
  fi
done
modprobe cfg80211 2>/dev/null
if insmod "$ko" 2>/dev/null; then
  t=0
  while [ "$t" -lt "$WAIT" ]; do
    if wireless_up; then
      log "wl drives the Wi-Fi now ($ko${taken[*]:+; unloaded: ${taken[*]}})"
      exit 0
    fi
    sleep "$TICK"; t=$((t + 1))
  done
  log "wl brought up no interface in $WAIT s: putting things back as they were"
  rmmod wl 2>/dev/null
else
  log "wl did not load ($ko): putting things back as they were"
fi
# Back as they were: the bus cores first, then the card's drivers.
for (( i = ${#taken[@]} - 1; i >= 0; i-- )); do
  modprobe "${taken[$i]}" 2>/dev/null || log "could not load ${taken[$i]} again"
done
exit 0
