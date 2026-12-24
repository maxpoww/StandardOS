#!/usr/bin/env bash
# test/wl-rescue-test.sh — THE MEDIUM'S BROADCOM RESCUE (../wl-rescue.sh),
# its decisions proven with the kernel stood in for: a module list, the
# network interfaces, modprobe/insmod/rmmod that change them, and a medium
# whose Broadcom floor carries wl.ko. (The real proof is the lab MacBook.)
#
#   bash Installer/preinstall/test/wl-rescue-test.sh     (jq on PATH)
#   nix build .#checks.x86_64-linux.installer-wl-rescue
#
# What must hold: nothing is touched without the census's broadcomWifi, nor
# when an interface is already up (its driver keeps it); wl is loaded only
# with the in-tree holders out; when it brings up no interface, everything is
# as it was; it always exits 0.
set -u
here=$(cd "${BASH_SOURCE[0]%/*}" && pwd)
script=$here/../wl-rescue.sh
command -v jq >/dev/null || { echo "wl-rescue-test: needs jq on PATH" >&2; exit 2; }
ROOT=$(mktemp -d)
trap '[ -n "${KEEP:-}" ] || rm -rf "$ROOT"' EXIT

pass=0; fail=0
ok()  { echo "ok   $*"; pass=$((pass + 1)); }
bad() { echo "FAIL $*"; fail=$((fail + 1)); }
is()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 — got [$2], wanted [$3]"; fi; }

B=$ROOT/bin; mkdir -p "$B"
cat > "$B/rmmod" <<'EOF'
#!/usr/bin/env bash
echo "rmmod $*" >> "$T/calls"
[ ! -e "$T/rmmod-fails-$1" ] || exit 1
grep -q "^$1 " "$T/modules" || exit 1
grep -v "^$1 " "$T/modules" > "$T/modules.new"; mv "$T/modules.new" "$T/modules"
EOF
cat > "$B/modprobe" <<'EOF'
#!/usr/bin/env bash
echo "modprobe $*" >> "$T/calls"
grep -q "^$1 " "$T/modules" || echo "$1 1 0 - Live 0x0" >> "$T/modules"
EOF
cat > "$B/insmod" <<'EOF'
#!/usr/bin/env bash
echo "insmod $*" >> "$T/calls"
[ ! -e "$T/insmod-fails" ] || exit 1
echo "wl 1 0 - Live 0x0" >> "$T/modules"
if [ -e "$T/wl-brings-iface" ]; then ( sleep 0.3; mkdir -p "$T/sys/class/net/wlp3s0/wireless" ) & fi
exit 0
EOF
sed -i "1s|^#!/usr/bin/env bash|#!$BASH|" "$B"/*
chmod +x "$B"/*

case_setup() {
  echo "-- $1" >&2
  T=$ROOT/$1; export T
  mkdir -p "$T/sys/class/net/lo" "$T/sys/class/net/enp0s25" "$T/store/broadcom-sta" \
    "$T/floor/kernel-modules/lib/modules/6.18.66/kernel/net/wireless"
  : > "$T/calls"
  printf 'b43 1 0 - Live 0x0\nbcma 1 0 - Live 0x0\nssb 1 0 - Live 0x0\ncfg80211 1 0 - Live 0x0\n' > "$T/modules"
  printf '{\n  standard.hardware = {\n    broadcomWifi = true;\n  };\n}\n' > "$T/facts.nix"
  : > "$T/store/broadcom-sta/wl.ko.xz"; : > "$T/store/broadcom-sta/wl.ko.cer"
  ln -s "$T/store/broadcom-sta/wl.ko.xz" "$T/floor/kernel-modules/lib/modules/6.18.66/kernel/net/wireless/wl.ko.xz"
  ln -s "$T/store/broadcom-sta/wl.ko.cer" "$T/floor/kernel-modules/lib/modules/6.18.66/kernel/net/wireless/wl.ko.cer"
  printf '[{"isFloor": true, "floorFor": "", "toplevel": "%s/plain"}, {"isFloor": true, "floorFor": "broadcomWifi", "toplevel": "%s/floor"}]\n' "$T" "$T" > "$T/manifest.json"
  export GOLEM_WL_SYS=$T/sys GOLEM_WL_MODULES=$T/modules GOLEM_WL_FACTS=$T/facts.nix \
    GOLEM_WL_MANIFEST=$T/manifest.json GOLEM_WL_KVER=6.18.66 GOLEM_WL_WAIT=2 GOLEM_WL_TICK=0.5
}
run() { PATH="$B:$PATH" bash "$script" > "$T/out" 2>&1; rc=$?; calls=$(cat "$T/calls"); mods=$(cut -d' ' -f1 "$T/modules" | sort | tr '\n' ' '); }
touched() { grep -cE '^(rmmod|insmod|modprobe) ' <<< "$calls"; }

case_setup nofact; sed -i '/broadcomWifi/d' "$T/facts.nix"; run
is "nofact: exits 0" "$rc" 0
is "nofact: nothing touched" "$(touched)" 0

case_setup nofacts-file; rm -f "$T/facts.nix"; run
is "no census: exits 0, nothing touched" "$rc $(touched)" "0 0"

case_setup iface-up; mkdir -p "$T/sys/class/net/wlp3s0/wireless"; run
is "iface-up: exits 0" "$rc" 0
is "iface-up: a card another driver drives is never taken from it" "$(touched)" 0
is "iface-up: its modules as they were" "$mods" "b43 bcma cfg80211 ssb "

case_setup phy-up; mkdir -p "$T/sys/class/net/wlan0/phy80211"; run
is "phy-up: an interface known by its phy counts too" "$(touched)" 0

case_setup rescue-ok; : > "$T/wl-brings-iface"; run
is "rescue-ok: exits 0" "$rc" 0
is "rescue-ok: the holders out, the card's driver before the bus cores, then wl" \
  "$(tr '\n' ';' <<< "$calls")" "rmmod b43;rmmod bcma;rmmod ssb;modprobe cfg80211;insmod $T/store/broadcom-sta/wl.ko.xz;"
is "rescue-ok: wl stays, the holders stay out" "$mods" "cfg80211 wl "
grep -q 'wl drives the Wi-Fi now' "$T/out" && ok "rescue-ok: it says so" || bad "rescue-ok: it says so — $(cat "$T/out")"

case_setup rescue-none; run
is "rescue-none: exits 0" "$rc" 0
is "rescue-none: no interface: wl out, the holders back (bus cores first)" \
  "$(grep -E '^(rmmod wl|modprobe (ssb|bcma|b43))' <<< "$calls" | tr '\n' ';')" "rmmod wl;modprobe ssb;modprobe bcma;modprobe b43;"
is "rescue-none: the modules as they were" "$mods" "b43 bcma cfg80211 ssb "

case_setup insmod-fails; : > "$T/insmod-fails"; run
is "insmod-fails: exits 0" "$rc" 0
is "insmod-fails: no wl to take out" "$(grep -c '^rmmod wl' <<< "$calls")" 0
is "insmod-fails: the modules as they were" "$mods" "b43 bcma cfg80211 ssb "

case_setup only-bcma; printf 'bcma 1 0 - Live 0x0\n' > "$T/modules"; run
is "only-bcma: only what was loaded is taken out, and put back" \
  "$(grep -E '^(rmmod|modprobe) (b43|bcma|ssb|brcmsmac)' <<< "$calls" | tr '\n' ';')" "rmmod bcma;modprobe bcma;"
is "only-bcma: as it was" "$mods" "bcma cfg80211 "

case_setup rmmod-fails; : > "$T/rmmod-fails-bcma"; : > "$T/wl-brings-iface"; run
is "rmmod-fails: exits 0" "$rc" 0
is "rmmod-fails: a holder that would not go is not loaded again later" "$(grep -c '^modprobe bcma' <<< "$calls")" 0

case_setup no-floor; printf '[{"isFloor": true, "floorFor": "", "toplevel": "%s/plain"}]\n' "$T" > "$T/manifest.json"; run
is "no-floor: no wl on the medium: exits 0, nothing touched" "$rc $(touched)" "0 0"

case_setup other-kernel; export GOLEM_WL_KVER=6.18.99; run
is "other-kernel: a wl for another kernel is never loaded" "$rc $(touched)" "0 0"

echo "== $pass passed, $fail failed"
[ "$fail" = 0 ]
