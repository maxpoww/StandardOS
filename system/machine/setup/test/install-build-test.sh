#!/usr/bin/env bash
# test/install-build-test.sh — THE INSTALLER'S BUILD OF THIS MACHINE'S OWN
# SYSTEM (../install-build.sh), proven on its own script with every program it
# runs stood in for: systemd-run and systemctl (the unit is the stand-in
# nixos-enter, run for real in the background), nixos-enter (it runs the REAL
# ../worker.sh with the new system's paths), update (one behaviour a try, as
# in orchestrator-test.sh), curl (the network: cache, GitHub), date and
# timedatectl (a clock that can be wrong), a power-supply tree and a meminfo.
# Times are shrunk.
#
#   bash system/machine/setup/test/install-build-test.sh    (jq on PATH)
#   nix build .#checks.x86_64-linux.install-own-build
#
# What must hold in every case (U1; max-4c's rule 1): the install never fails
# because of this step — it exits 0 and its last line is its result; the
# installer's first-boot.pending is removed ONLY by a finished build, so any
# other end leaves exactly the disk of before (the first start's screen
# finishes it); a finished build names the copied system as the one it was
# built from (first-boot.built's from=, the trial's way back); no build is
# left running when it ends.
set -u
here=$(cd "${BASH_SOURCE[0]%/*}" && pwd)
setup=$here/..
command -v jq >/dev/null || { echo "install-build-test: needs jq on PATH" >&2; exit 2; }
ROOT=$(mktemp -d)
# (Every unit a case started, its whole process group, whatever the case left.)
cleanup() {
  local f
  for f in "$ROOT"/*/unit.pid; do [ -f "$f" ] && kill -TERM -- -"$(cat "$f")" 2>/dev/null; done
  [ -n "${KEEP:-}" ] || rm -rf "$ROOT"
}
trap cleanup EXIT
real_date=$(command -v date)

pass=0; fail=0
ok()  { [ "${SKIP:-no}" = yes ] && return 0; echo "ok   $*"; pass=$((pass + 1)); }
bad() { [ "${SKIP:-no}" = yes ] && return 0; echo "FAIL $*"; fail=$((fail + 1)); }
is()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 — got [$2], wanted [$3]"; fi; }
has() { if grep -qF -- "$3" <<< "$2"; then ok "$1"; else bad "$1 — [$3] not in: $(head -c 600 <<< "$2")"; fi; }
hasnt() { if grep -qF -- "$3" <<< "$2"; then bad "$1 — [$3] is in: $(head -c 600 <<< "$2")"; else ok "$1"; fi; }

# ── the stand-ins ──────────────────────────────────────────────────────────
B=$ROOT/bin; mkdir -p "$B"
# systemd-run: the unit is its command, started in a process group of its
# own — with systemd's bare PATH (here: a folder with nothing in it), unless
# the caller gives it one (--setenv=PATH=…), as the real one does.
cat > "$B/systemd-run" <<'EOF'
#!/usr/bin/env bash
echo "systemd-run $*" >> "$T/calls"
path=$T/bare-path; mkdir -p "$path"
while [ $# -gt 0 ]; do
  case $1 in --setenv=PATH=*) path=${1#--setenv=PATH=} ;; --*) ;; *) break ;; esac
  shift
done
echo success > "$T/unit.result"
ss=$(command -v setsid)
( cd / && PATH=$path exec "$ss" "$@" ) </dev/null >> "$T/unit.out" 2>&1 &
echo $! > "$T/unit.pid"
exit 0
EOF
cat > "$B/systemctl" <<'EOF'
#!/usr/bin/env bash
echo "systemctl $*" >> "$T/calls"
args=(); for a in "$@"; do case $a in --value | -p | --quiet) ;; *) args+=("$a") ;; esac; done
alive() { [ -f "$T/unit.pid" ] && kill -0 "$(cat "$T/unit.pid")" 2>/dev/null; }
case "${args[0]}" in
  is-active) if alive; then echo active; else echo inactive; exit 3; fi ;;
  show) cat "$T/unit.result" 2>/dev/null || echo success ;;
  stop)
    if alive; then
      kill -TERM -- -"$(cat "$T/unit.pid")" 2>/dev/null
      for _ in $(seq 1 50); do alive || break; sleep 0.1; done
    fi ;;
  reset-failed) rm -f "$T/unit.result" ;;
esac
exit 0
EOF
# nixos-enter --root R -- env NAME=VALUE… golem-setup-build: the REAL
# worker.sh, with the new system's places under R — and, as the real one,
# a /run of the chroot's OWN (not R/run: a file the medium writes to R/run
# is not there inside), where the copied system's activation makes
# current-system.
cat > "$B/nixos-enter" <<'EOF'
#!/usr/bin/env bash
# (The real one asks `id -u` whether it is root; without `id` it unshares a
# user namespace too, and mounting /proc is refused.)
if ! command -v id >/dev/null 2>&1 || [ "$(id -u)" != "$(cat "$T/uid")" ]; then
  echo "nixos-enter: line 12: id: command not found" >&2
  echo "unshare: mount /proc failed: Operation not permitted" >&2; exit 1
fi
[ "$1" = --root ] && [ "$3" = -- ] || { echo "nixos-enter: unexpected $*" >&2; exit 2; }
root=$2; shift 3
crun=$T/chroot-run; rm -rf "$crun"; mkdir -p "$crun"
ln -sfn "$root/nix/store/gen1" "$crun/current-system"
inside() {   # a path as the chroot sees it → where it is
  case $1 in /run/*) printf '%s' "$crun/${1#/run/}" ;; /*) printf '%s' "$root$1" ;; *) printf '%s' "$1" ;; esac
}
booted=""; wr=/run/golem-setup; cmd=""
for a in "$@"; do
  case $a in
    GOLEM_SETUP_BOOTED=*) booted=${a#*=} ;;
    GOLEM_SETUP_RUN=*) wr=${a#*=} ;;
    */golem-setup-build) cmd=$a ;;
  esac
done
echo "nixos-enter $root booted=$booted run=$wr cmd=$cmd" >> "$T/calls"
[ "$cmd" = /run/current-system/sw/bin/golem-setup-build ] || exit 127
export GOLEM_SETUP_RUN=$(inside "$wr") GOLEM_SETUP_VAR=$root/var/lib/golem \
  GOLEM_SETUP_PROFILE=$root/nix/var/nix/profiles/system GOLEM_SETUP_BOOTED=$(inside "$booted")
exec bash "$SETUP/worker.sh"
EOF
# update: the next behaviour of the list $T/updates, one a try.
cat > "$B/update" <<'EOF'
#!/usr/bin/env bash
echo "update $* NEED_CACHE=${GOLEM_REBUILD_NEED_CACHE:-}" >> "$T/calls"
what=$(head -n1 "$T/updates"); sed -i 1d "$T/updates"
fx=$SETUP/test/nix-internal.log
half=$(grep -n '"fields":\[1064951,1260416,0,0\]' "$fx" | head -1 | cut -d: -f1)
p=$MNTROOT/nix/var/nix/profiles
case $what in
  ok)     cat "$fx" >> "$GOLEM_REBUILD_LOG"; ln -sfn /nix/store/gen2 "$p/system-2-link"; ln -sfn system-2-link "$p/system"; exit 0 ;;
  slow)   head -n "$half" "$fx" >> "$GOLEM_REBUILD_LOG"; sleep 1; tail -n +"$((half + 1))" "$fx" >> "$GOLEM_REBUILD_LOG"
          ln -sfn /nix/store/gen2 "$p/system-2-link"; ln -sfn system-2-link "$p/system"; exit 0 ;;
  hang)   head -n "$half" "$fx" >> "$GOLEM_REBUILD_LOG"; exec sleep 1000 ;;
  net)    head -n "$half" "$fx" >> "$GOLEM_REBUILD_LOG"
          echo '@nix {"action":"msg","level":0,"msg":"error: unable to download '"'"'https://cache.nixos.org/nar/x.nar.zst'"'"': Couldn'"'"'t resolve host name (6)"}' >> "$GOLEM_REBUILD_LOG"
          exit 1 ;;
  enospc) echo '@nix {"action":"msg","level":0,"msg":"error: writing to file: No space left on device"}' >> "$GOLEM_REBUILD_LOG"; exit 1 ;;
  oom)    echo oom-kill > "$T/unit.result"; kill -9 $$ ;;
  76 | 75 | 1) exit "$what" ;;
  *)      exit 1 ;;
esac
EOF
# curl: $T/net (up | down | tls), $T/github (up | down)
cat > "$B/curl" <<'EOF'
#!/usr/bin/env bash
out=/dev/stdout; w=""; url=""
while [ $# -gt 0 ]; do
  case $1 in -o) out=$2; shift ;; -w) w=$2; shift ;; --max-time) shift ;; http*) url=$1 ;; esac
  shift
done
net=$(cat "$T/net" 2>/dev/null || echo up); gh=$(cat "$T/github" 2>/dev/null || echo up)
# ($T/tls-when-wrong: HTTPS refuses while the clock is years behind — the
# certificate "not yet valid" — as it does for real.)
if [ -e "$T/tls-when-wrong" ] && [ "$net" = up ] && [ "$(cat "$T/clock-offset" 2>/dev/null || echo 0)" -lt -3600 ]; then net=tls; fi
case $url in
  *github*) [ "$gh" = up ] && [ "$net" = up ] || exit 7; [ -z "$w" ] || printf 200; exit 0 ;;
  https://*)
    case $net in
      up) printf 'StoreDir: /nix/store\n' > "$out"; [ -z "$w" ] || printf 200; exit 0 ;;
      tls) exit 60 ;;
      *) exit 6 ;;
    esac ;;
  http://*nix-cache-info)
    case $net in
      tls) printf 'StoreDir: /nix/store\n' > "$out"; [ -z "$w" ] || printf 200; exit 0 ;;
      *) exit 6 ;;
    esac ;;
  http://*)
    [ "$net" != down ] || exit 6
    printf 'HTTP/1.1 200 OK\r\nDate: %s\r\n\r\n' "$(cat "$T/http-date" 2>/dev/null || echo 'Tue, 22 Dec 2026 10:00:00 GMT')" ;;
esac
EOF
cat > "$B/date" <<EOF
#!/usr/bin/env bash
off=\$(cat "\$T/clock-offset" 2>/dev/null || echo 0)
if [ "\${1:-}" = -s ]; then
  [ ! -e "\$T/date-s-fails" ] || exit 1
  w=\${2#@}; echo \$(( w - \$($real_date +%s) )) > "\$T/clock-offset"; echo "date -s \$2" >> "\$T/calls"; exit 0
fi
if [ "\${1:-}" = +%s ]; then echo \$(( \$($real_date +%s) + off )); exit 0; fi
exec $real_date "\$@"
EOF
cat > "$B/timedatectl" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  *NTPSynchronized*)
    if [ -e "$T/ntp-step" ]; then rm -f "$T/ntp-step"; echo 0 > "$T/clock-offset"; echo yes > "$T/ntp"; echo no; exit 0; fi
    cat "$T/ntp" 2>/dev/null || echo no ;;
esac
EOF
sed -i "1s|^#!/usr/bin/env bash|#!$BASH|" "$B"/*
chmod +x "$B"/*

# ── one case: a new system of its own under $T/mnt ────────────────────────
case_setup() {
  echo "-- $1" >&2
  SKIP=no
  if [ -n "${ONLY:-}" ] && [[ " $ONLY " != *" $1 "* ]]; then SKIP=yes; fi
  T=$ROOT/$1; M=$T/mnt
  export T SETUP=$setup MNTROOT=$M
  mkdir -p "$T"/{run,power/AC,power/BAT0} "$M"/var/lib/golem "$M"/run "$M"/nix/var/nix/profiles \
    "$M"/nix/store/gen1/sw "$M"/nix/store/sw1/bin
  : > "$M/var/lib/golem/first-boot.pending"; : > "$T/calls"; : > "$T/updates"; id -u > "$T/uid"
  # The copied system (gen-1) as the new system has it: the profile's links
  # are relative, the store's absolute — the new system's own paths.
  ln -sfn /nix/store/gen1 "$M/nix/var/nix/profiles/system-1-link"
  ln -sfn system-1-link "$M/nix/var/nix/profiles/system"
  rmdir "$M/nix/store/gen1/sw"; ln -sfn /nix/store/sw1 "$M/nix/store/gen1/sw"
  ln -sfn /nix/store/the-command/bin/golem-setup-build "$M/nix/store/sw1/bin/golem-setup-build"
  ln -sfn /nix/store/gen1 "$M/run/current-system"
  echo up > "$T/net"; echo up > "$T/github"
  echo Mains > "$T/power/AC/type"; echo 1 > "$T/power/AC/online"
  echo Battery > "$T/power/BAT0/type"; echo 80 > "$T/power/BAT0/capacity"; echo Charging > "$T/power/BAT0/status"
  printf 'MemTotal:        8000000 kB\n' > "$T/meminfo"
  printf 'BOOT_IMAGE=/boot/bzImage quiet\n' > "$T/cmdline"
  unset GOLEM_OWN_OFF
  export GOLEM_OWN_MNT=$M GOLEM_OWN_RUN=$T/run GOLEM_OWN_LIB=$setup GOLEM_OWN_POWER=$T/power \
    GOLEM_OWN_MEMINFO=$T/meminfo GOLEM_OWN_CMDLINE=$T/cmdline GOLEM_OWN_NOT_BEFORE=0 \
    GOLEM_OWN_TICK=0.1 GOLEM_OWN_NTP_WAIT=1 GOLEM_OWN_ONLINE_WAIT=1 GOLEM_OWN_STALL_AFTER=1 \
    GOLEM_OWN_CAP=1000 GOLEM_OWN_POWER_EVERY=0
}
# run_own [seconds]: the step, ended by itself or after the seconds.
run_own() {
  local max=${1:-30}
  if [ "$SKIP" = yes ]; then out=""; calls=""; orc=skip; return; fi
  PATH="$B:$PATH" bash "$setup/install-build.sh" < /dev/null > "$T/out" 2> "$T/err" &
  own=$!
  local i=0
  while kill -0 "$own" 2>/dev/null && [ "$i" -lt $((max * 10)) ]; do sleep 0.1; i=$((i + 1)); done
  if kill -0 "$own" 2>/dev/null; then kill -TERM "$own"; wait "$own" 2>/dev/null; orc=timeout; else wait "$own"; orc=$?; fi
  out=$(cat "$T/out"); calls=$(cat "$T/calls")
}
later() { ( sleep "$1"; shift; eval "$*" ) & }
pending() { [ -e "$T/mnt/var/lib/golem/first-boot.pending" ] && echo there || echo gone; }
tries_of() { grep -c '^nixos-enter ' <<< "$calls"; }
last_line() { tail -n 1 <<< "$out"; }
unit_alive() { [ -f "$T/unit.pid" ] && kill -0 "$(cat "$T/unit.pid")" 2>/dev/null && echo alive || echo gone; }
# Every case: exit 0, the result last, only well-formed markers, nothing left
# running, and the pending file there unless built.
always() {   # always <case> <built|later>
  [ "$SKIP" = yes ] && return 0
  is "$1: exits 0" "$orc" 0
  has "$1: the last line is the result" "$(last_line)" "##own-result "
  local badm
  badm=$(grep '^##own ' <<< "$out" | grep -vE '^##own [0-9]{1,3}/100 (check|clock|prepare|download [0-9]+ [0-9]+|build [0-9]+ [0-9]+|done)$' || true)
  is "$1: every marker is one the surface reads" "$badm" ""
  is "$1: no build left running" "$(unit_alive)" gone
  if [ "$2" = built ]; then is "$1: the pending file is gone" "$(pending)" gone
  else is "$1: the pending file stays (the first start's screen finishes it)" "$(pending)" there; fi
  [ -e "$T/mnt/var/lib/golem/setup/run" ] && bad "$1: the worker's run folder was left on the new disk" || ok "$1: the worker's run folder is cleaned"
}

# ── the cases ─────────────────────────────────────────────────────────────
case_setup built-r1; echo slow > "$T/updates"
run_own
always built-r1 built
is "built-r1: the result" "$(last_line)" "##own-result built"
is "built-r1: one try" "$(tries_of)" 1
has "built-r1: the newest version, from its published pieces" "$calls" "update --converge NEED_CACHE=published"
has "built-r1: run inside the new system, booted = its copied system, its run folder on the disk" "$calls" "nixos-enter $T/mnt booted=/run/current-system run=/var/lib/golem/setup/run cmd=/run/current-system/sw/bin/golem-setup-build"
has "built-r1: the unit's memory comes first to go" "$calls" "--property=OOMScoreAdjust=500"
has "built-r1: an out-of-memory kill stops the unit" "$calls" "--property=OOMPolicy=stop"
has "built-r1: the unit gets the driver's PATH (systemd's is bare)" "$calls" "--setenv=PATH="
built=$(cat "$T/mnt/var/lib/golem/first-boot.built" 2>/dev/null)
has "built-r1: first-boot.built names the copied system as where it came from" "$built" "from=$T/mnt/nix/store/gen1"
has "built-r1: first-boot.built names the rung" "$built" "rung=r1"
has "built-r1: the bar showed the download" "$out" "download "
has "built-r1: the bar ends full" "$out" "##own 100/100 done"
is "built-r1: the result is kept for the installer" "$(cat "$T/run/result")" "built"
prev=0; back=no
while read -r m; do p=${m#\#\#own }; p=${p%%/*}; [ "$p" -ge "$prev" ] || back=yes; prev=$p; done < <(grep '^##own [0-9]' <<< "$out")
is "built-r1: the bar never goes back" "$back" no

case_setup nocache-r2; printf '76\nok\n' > "$T/updates"
run_own
always nocache-r2 built
is "nocache-r2: two tries" "$(tries_of)" 2
has "nocache-r2: then the version as installed" "$calls" "update --as-installed"
has "nocache-r2: first-boot.built says r2" "$(cat "$T/mnt/var/lib/golem/first-boot.built" 2>/dev/null)" "rung=r2"
prev=0; back=no
while read -r m; do p=${m#\#\#own }; p=${p%%/*}; [ "$p" -ge "$prev" ] || back=yes; prev=$p; done < <(grep '^##own [0-9]' <<< "$out")
is "nocache-r2: the bar never goes back across the two tries" "$back" no

case_setup r2-fails; printf '76\n1\n' > "$T/updates"
run_own
always r2-fails later
is "r2-fails: the result" "$(last_line)" "##own-result later build"
is "r2-fails: two tries, no more" "$(tries_of)" 2
[ -e "$T/mnt/var/lib/golem/first-boot.built" ] && bad "r2-fails: first-boot.built written" || ok "r2-fails: no first-boot.built"

case_setup build-fails-r1; printf '1\nok\n' > "$T/updates"
run_own
always build-fails-r1 built
has "build-fails-r1: a failed newest version climbs to the version as installed" "$calls" "update --as-installed"

case_setup github-down; echo ok > "$T/updates"; echo down > "$T/github"
run_own
always github-down built
is "github-down: one try" "$(tries_of)" 1
has "github-down: the version as installed at once" "$calls" "update --as-installed"
hasnt "github-down: never the newest" "$calls" "--converge"

case_setup asked-cmdline; echo ok > "$T/updates"; printf 'quiet golem.later\n' > "$T/cmdline"
run_own
always asked-cmdline later
is "asked-cmdline: the result" "$(last_line)" "##own-result later asked"
is "asked-cmdline: nothing run" "$(tries_of)" 0

case_setup asked-flag; echo ok > "$T/updates"; export GOLEM_OWN_OFF=1
run_own
always asked-flag later
is "asked-flag: the result" "$(last_line)" "##own-result later asked"
unset GOLEM_OWN_OFF

case_setup no-pending; echo ok > "$T/updates"; rm -f "$T/mnt/var/lib/golem/first-boot.pending"
run_own
is "no-pending: exits 0" "$orc" 0
is "no-pending: the result" "$(last_line)" "##own-result later none"
is "no-pending: nothing run" "$(tries_of)" 0

case_setup unsupported; echo ok > "$T/updates"; rm -f "$T/mnt/nix/store/sw1/bin/golem-setup-build"
run_own
always unsupported later
is "unsupported: the result" "$(last_line)" "##own-result later unsupported"
is "unsupported: nothing run" "$(tries_of)" 0

case_setup memory; echo ok > "$T/updates"; printf 'MemTotal:        3300000 kB\n' > "$T/meminfo"
run_own
always memory later
is "memory: under 3300 MB, the first start builds it" "$(last_line)" "##own-result later memory"
is "memory: nothing run" "$(tries_of)" 0

case_setup memory-enough; echo ok > "$T/updates"; printf 'MemTotal:        3400000 kB\n' > "$T/meminfo"
run_own
always memory-enough built

case_setup battery-low; echo ok > "$T/updates"; echo 0 > "$T/power/AC/online"; echo 29 > "$T/power/BAT0/capacity"; echo Discharging > "$T/power/BAT0/status"
run_own
always battery-low later
is "battery-low: on battery under 30 %, the first start builds it" "$(last_line)" "##own-result later battery"
is "battery-low: nothing run" "$(tries_of)" 0

case_setup battery-enough; echo ok > "$T/updates"; echo 0 > "$T/power/AC/online"; echo 30 > "$T/power/BAT0/capacity"; echo Discharging > "$T/power/BAT0/status"
run_own
always battery-enough built

case_setup offline; echo ok > "$T/updates"; echo down > "$T/net"
run_own
always offline later
is "offline: the result" "$(last_line)" "##own-result later offline"
is "offline: nothing run" "$(tries_of)" 0

case_setup online-late; echo ok > "$T/updates"; echo down > "$T/net"; export GOLEM_OWN_ONLINE_WAIT=5
later 1 'echo up > "$T/net"'
run_own
always online-late built
export GOLEM_OWN_ONLINE_WAIT=1

case_setup clock-http; echo ok > "$T/updates"
echo $(( -10 * 365 * 86400 )) > "$T/clock-offset"; export GOLEM_OWN_NOT_BEFORE=$(( $($real_date +%s) - 86400 ))
: > "$T/tls-when-wrong"; LC_ALL=C $real_date -u '+%a, %d %b %Y %H:%M:%S GMT' > "$T/http-date"
run_own
always clock-http built
has "clock-http: the clock was set forward from an HTTP Date" "$(cat "$T/err")" "the clock: set forward"
has "clock-http: the bar said so" "$out" "##own 0/100 clock"
export GOLEM_OWN_NOT_BEFORE=0

case_setup clock-ntp; echo ok > "$T/updates"
echo $(( -10 * 365 * 86400 )) > "$T/clock-offset"; export GOLEM_OWN_NOT_BEFORE=$(( $($real_date +%s) - 86400 ))
# (NTP's wait is counted in whole seconds: one of 1 s can end after a single
# ask, before NTP's answer is read.)
: > "$T/ntp-step"; export GOLEM_OWN_NTP_WAIT=3
run_own
always clock-ntp built
has "clock-ntp: the clock was set by NTP" "$(cat "$T/err")" "the clock: set by NTP"
export GOLEM_OWN_NOT_BEFORE=0 GOLEM_OWN_NTP_WAIT=1

case_setup clock-fails; echo ok > "$T/updates"
echo $(( -10 * 365 * 86400 )) > "$T/clock-offset"; export GOLEM_OWN_NOT_BEFORE=$(( $($real_date +%s) - 86400 ))
: > "$T/date-s-fails"
run_own
always clock-fails later
is "clock-fails: a clock that cannot be set is left to the first start" "$(last_line)" "##own-result later clock"
is "clock-fails: nothing run" "$(tries_of)" 0
export GOLEM_OWN_NOT_BEFORE=0

case_setup oom; echo oom > "$T/updates"
run_own
always oom later
is "oom: the result" "$(last_line)" "##own-result later memory"
is "oom: one try" "$(tries_of)" 1

case_setup disk; echo enospc > "$T/updates"
run_own
always disk later
is "disk: the result" "$(last_line)" "##own-result later disk"

case_setup net-drop; echo net > "$T/updates"
later 0.5 'echo down > "$T/net"'
run_own
always net-drop later
is "net-drop: the result" "$(last_line)" "##own-result later offline"

case_setup stall-offline; echo hang > "$T/updates"
later 1 'echo down > "$T/net"'
run_own
always stall-offline later
is "stall-offline: no byte and no internet" "$(last_line)" "##own-result later offline"
has "stall-offline: the unit was stopped" "$calls" "systemctl stop golem-install-own.service"

case_setup cap; echo hang > "$T/updates"; export GOLEM_OWN_CAP=3
run_own
always cap later
is "cap: past the cap, the first start finishes it" "$(last_line)" "##own-result later slow"
export GOLEM_OWN_CAP=1000

case_setup esc; echo hang > "$T/updates"
later 1.5 ': > "$T/run/skip"'
run_own
always esc later
is "esc: ESC leaves it to the first start" "$(last_line)" "##own-result later user"

case_setup esc-clock; echo ok > "$T/updates"
echo $(( -10 * 365 * 86400 )) > "$T/clock-offset"; export GOLEM_OWN_NOT_BEFORE=$(( $($real_date +%s) - 86400 ))
export GOLEM_OWN_NTP_WAIT=30
later 1 ': > "$T/run/skip"'
run_own
always esc-clock later
is "esc-clock: ESC also while the clock is being set" "$(last_line)" "##own-result later user"
export GOLEM_OWN_NOT_BEFORE=0 GOLEM_OWN_NTP_WAIT=1

case_setup battery-drop; echo hang > "$T/updates"; echo 0 > "$T/power/AC/online"; echo 50 > "$T/power/BAT0/capacity"; echo Discharging > "$T/power/BAT0/status"
later 1 'echo 7 > "$T/power/BAT0/capacity"'
run_own
always battery-drop later
is "battery-drop: at 7 % the build stops" "$(last_line)" "##own-result later battery"

case_setup stopped; echo hang > "$T/updates"
run_own 2
is "stopped: a TERM ends it with exit 0" "$orc" timeout
has "stopped: its result is said" "$(cat "$T/out")" "##own-result later stopped"
is "stopped: no build left running" "$(unit_alive)" gone
is "stopped: the pending file stays" "$(pending)" there

echo "== $pass passed, $fail failed"
[ "$fail" = 0 ]
