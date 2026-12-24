#!/usr/bin/env bash
# setup/install-build.sh — THIS MACHINE'S OWN SYSTEM, BUILT BY THE INSTALLER,
# before its one restart (U1; Max, 23-Dec: "¿no podemos hacer todo reiniciando
# una sola vez?" — "antes del ISO").
#
# golem-install runs this on the medium (Installer/preinstall/install.nix,
# step 5d) once the copied system (gen-1) is whole on the new disk and
# synced. It builds what the first start's screen would build — the SAME
# program, golem-setup-build (../setup-screen.nix: worker.sh, rung r1 the
# newest version from its published pieces, r2 the version as installed) —
# inside the new system (nixos-enter), as a unit of its own.
#
# FALLBACK BY CONSTRUCTION: only a finished build removes the installer's
# first-boot.pending (worker.sh). Whatever else happens here — no internet,
# too little memory, the battery, a stall, the time cap, ESC, an error, a
# power cut, a stick pulled — the disk is exactly what the installer left
# before this step existed, and the first start's screen finishes the job.
# Nothing here fails the install: it always exits 0, and says what happened
# on its last line:
#
#   ##own <pct>/100 <check|clock|prepare|download|build> [MB done, MB total]
#   ##own-result built                 the next start is the owner's system
#   ##own-result later <why>           the first start's screen finishes it:
#        asked (golem.later, --no-own-build) · none (nothing asked for) ·
#        unsupported (a system without golem-setup-build) · memory · battery ·
#        offline · clock · user (ESC) · slow (the cap) · disk · build ·
#        stopped (this program was told to stop)
#
# Its programs come from PATH and its places and times from GOLEM_OWN_*, so
# checks.install-own-build runs this same file with every program stood in
# for (test/install-build-test.sh).
set -u

MNT=${GOLEM_OWN_MNT:-/mnt}
RUN=${GOLEM_OWN_RUN:-/run/golem-install-own}       # the medium's: the surface writes skip here
LIB=${GOLEM_OWN_LIB:-${BASH_SOURCE[0]%/*}}
PROGRESS=${GOLEM_OWN_PROGRESS:-$LIB/progress.jq}
POWER=${GOLEM_OWN_POWER:-/sys/class/power_supply}
MEMINFO=${GOLEM_OWN_MEMINFO:-/proc/meminfo}
CMDLINE=${GOLEM_OWN_CMDLINE:-/proc/cmdline}
NOT_BEFORE=${GOLEM_OWN_NOT_BEFORE:-0}               # the medium's commit time: a clock before it is wrong
CACHE_URL=${GOLEM_OWN_CACHE_URL:-https://cache.nixos.org}
CACHE_HTTP=${GOLEM_OWN_CACHE_HTTP:-http://cache.nixos.org}
GITHUB_URL=${GOLEM_OWN_GITHUB_URL:-https://github.com}
TICK=${GOLEM_OWN_TICK:-1}
NTP_WAIT=${GOLEM_OWN_NTP_WAIT:-60}
ONLINE_WAIT=${GOLEM_OWN_ONLINE_WAIT:-20}            # a network just chosen: DHCP's time
STALL_AFTER=${GOLEM_OWN_STALL_AFTER:-90}            # no byte this long: is the internet still there?
CAP=${GOLEM_OWN_CAP:-2700}                          # 45 min: the first start's screen takes over
RAM_FLOOR_MB=${GOLEM_OWN_RAM_FLOOR_MB:-3300}        # the engine's local-eval floor (install.nix)
BATTERY_FLOOR=${GOLEM_OWN_BATTERY_FLOOR:-30}        # on battery, not started below this
BATTERY_STOP=${GOLEM_OWN_BATTERY_STOP:-7}           # …and stopped at this (the screen's "low")
POWER_EVERY=${GOLEM_OWN_POWER_EVERY:-5}
UNIT=${GOLEM_OWN_UNIT:-golem-install-own}

VAR=$MNT/var/lib/golem
pending=$VAR/first-boot.pending
log=$VAR/setup/nix.log
# THE WORKER'S RUN FOLDER IS ON THE NEW DISK, the same folder from both sides:
# inside nixos-enter /run is the chroot's own, not $MNT/run — a rung written
# to $MNT/run/golem-setup was never read, and the worker's exit code never
# seen (max-4c, by hand on the candidate medium, 2026-12-23: the worker ran
# r1 whatever the rung, and "worker.rc.tmp: No such file or directory").
WRUN_IN=/var/lib/golem/setup/run                     # as the new system sees it
wrun=$MNT$WRUN_IN                                    # as the medium sees it

say_log() { echo "own-system: $*" >&2; }
install -d -m 755 "$RUN" || { echo "##own-result later none"; exit 0; }
rm -f "$RUN/skip" "$RUN/result" "$RUN/progress"

# The clock, the probe and the power: the screen's own code (setup/*.sh).
for lib_f in clock net power; do
  # shellcheck source=/dev/null
  . "$LIB/$lib_f.sh" || { say_log "$LIB/$lib_f.sh is missing"; echo "##own-result later unsupported"; exit 0; }
done

reader=""
unit_started=0
result() {   # result built | result later <why>
  printf '%s\n' "$*" > "$RUN/result"
  echo "##own-result $*"
  exit 0
}
stop_unit() {
  [ "$unit_started" = 1 ] || return 0
  systemctl stop "$UNIT.service" >/dev/null 2>&1
  unit_started=0
}
reader_stop() {
  [ -n "$reader" ] || return 0
  sleep 0.5
  kill -- -"$reader" 2>/dev/null || kill "$reader" 2>/dev/null
  wait "$reader" 2>/dev/null
  reader=""
}
# Whatever ends this — a result, a signal, golem-install going away — the
# build is not left running under the install's feet (verify reads the disk,
# and the install unmounts it).
on_exit() { stop_unit; reader_stop; rm -rf "$wrun"; return 0; }
trap on_exit EXIT
trap 'say_log "stopped"; echo "later stopped" > "$RUN/result"; echo "##own-result later stopped"; exit 0' TERM INT

# A path inside the new system, its links followed inside it (the profile's
# links are relative, a store path's are absolute: both are the new system's).
target_path() {
  local p=$1 i=0 l
  while [ -L "$MNT$p" ] && [ "$i" -lt 40 ]; do
    l=$(readlink "$MNT$p")
    case $l in /*) p=$l ;; *) p=${p%/*}/$l ;; esac
    i=$((i + 1))
  done
  printf '%s' "$p"
}
skipped() { [ -e "$RUN/skip" ]; }
marker() { echo "##own $*"; }

# ── asked for, and possible at all ────────────────────────────────────────
if [ "${GOLEM_OWN_OFF:-0}" = 1 ] || grep -qw 'golem\.later' "$CMDLINE" 2>/dev/null; then
  say_log "asked to leave it to the first start (golem.later / --no-own-build)"
  result later asked
fi
[ -e "$pending" ] || { say_log "the installer asked for no build (no first-boot.pending)"; result later none; }
gen1=$(target_path /nix/var/nix/profiles/system)
cmd=$(target_path "$gen1/sw")/bin/golem-setup-build
if [ ! -e "$MNT$cmd" ] && [ ! -L "$MNT$cmd" ]; then
  say_log "the installed system has no golem-setup-build: the first start's screen builds it"
  result later unsupported
fi

# Memory: the medium's own / is a tmpfs in RAM, so the build here has less
# than the first start will. Below the floor the screen does it, with all of it.
mem_kb=$(awk '/^MemTotal:/ { print $2 }' "$MEMINFO" 2>/dev/null)
[[ $mem_kb =~ ^[0-9]+$ ]] || mem_kb=0
if [ $((mem_kb / 1024)) -lt "$RAM_FLOOR_MB" ]; then
  say_log "$((mem_kb / 1024)) MB of memory, under $RAM_FLOOR_MB: the first start builds it, with the whole memory"
  result later memory
fi

# The power: the charger, or enough battery to get there.
read_power
if [ "$on_battery" = 1 ] && [ "${batt:-100}" -lt "$BATTERY_FLOOR" ]; then
  say_log "on battery at ${batt} %: the first start builds it (it pauses for the charger there)"
  result later battery
fi

# ── the internet, and the clock it needs ─────────────────────────────────
marker "0/100 check"
t0=$(now)
while :; do
  skipped && result later user
  probe
  online && break
  # A clock before the medium was made shows as TLS failing: it is set below.
  if clock_wrong && { [ "$probe_why" = tls ] || [ "$probe_why" = portal ]; }; then break; fi
  [ $(( $(now) - t0 )) -lt "$ONLINE_WAIT" ] || break
  sleep "$TICK"
done
if clock_wrong; then
  clock_begin() { marker "0/100 clock"; }
  clock_tick() { skipped && result later user; return 0; }
  fix_clock
  probe
  if clock_wrong; then say_log "the clock could not be set"; result later clock; fi
fi
if ! online; then
  say_log "no internet ($probe_why): the first start's screen finishes it"
  result later offline
fi

# ── the build: r1, then r2 ────────────────────────────────────────────────
# GitHub not answering (the cache does): the version as installed at once —
# the newest version's pieces are found through GitHub.
rung=r1
if [ "$probe_github" != ok ]; then
  say_log "GitHub does not answer: the version as installed (r2)"
  rung=r2
fi
carried=0; floor=0
classify() {   # what a try that ended was: built, nocache, network, oom, disk, build
  local rc=$1 res=$2 gen2
  gen2=$(target_path /nix/var/nix/profiles/system)
  if [ "$rc" = 0 ] && [ ! -e "$pending" ] && [ "$gen2" != "$gen1" ]; then echo built; return; fi
  if [ "$res" = oom-kill ] || [ "$rc" = 137 ]; then echo oom; return; fi
  [ "$rc" = 76 ] && { echo nocache; return; }
  [ "$rc" = 75 ] && { echo network; return; }
  if tail -c 65536 "$log" 2>/dev/null | grep -qi 'no space left on device'; then echo disk; return; fi
  if tail -c 65536 "$log" 2>/dev/null | grep -qiE 'unable to download|could not resolve|couldn.t resolve|connection reset|connection refused|timed out|timeout was reached|network is unreachable|failed to connect|ssl connect error|HTTP error 5[0-9][0-9]|stalled'; then
    echo network; return
  fi
  echo build
}

since=$(now)
while :; do
  install -d -m 755 "$wrun"
  install -d -m 700 "$VAR/setup"
  printf '%s\n' "$rung" > "$wrun/rung"
  : > "$wrun/options"
  rm -f "$wrun/worker.rc"
  : > "$log"
  rm -f "$RUN/progress"
  setsid bash -c 'exec tail -n +1 -F "$1" 2>/dev/null | jq -nrR --unbuffered --argjson carried "$2" --argjson floor "$3" -f "$4" > "$5"' \
    _ "$log" "$carried" "$floor" "$PROGRESS" "$RUN/progress" </dev/null &
  reader=$!
  say_log "try: $rung"
  systemctl reset-failed "$UNIT.service" >/dev/null 2>&1
  # (The new system's own programs, by its own paths: in its root, /run/
  # current-system is the copied system, gen-1 — nixos-enter runs its
  # activation, which makes it — and that is what first-boot.built's from=
  # must name, for the trial's way back: setup/finished.sh. What nixos-enter
  # and the activation print goes to the unit's journal, never to the
  # surface's markers.) The unit gets THIS program's PATH: systemd's own is
  # bare, and nixos-enter's re-exec asks `id -u` whether it is root — with no
  # `id` it took itself for a user, unshared a user namespace too, and the
  # mount of /proc was refused (max-4c, the candidate ISO 296b744: "id:
  # command not found", "unshare: mount /proc failed"). Inside the new system
  # golem-setup-build sets its own PATH whole.
  if ! systemd-run --quiet --unit="$UNIT" --description="Standard: this machine's own system, built by the installer" \
       --setenv=PATH="$PATH" \
       --property=OOMScoreAdjust=500 --property=OOMPolicy=stop --property=KillMode=control-group \
       --property=TimeoutStopSec=60 \
       "$(command -v nixos-enter)" --root "$MNT" -- \
       /run/current-system/sw/bin/env GOLEM_SETUP_RUN="$WRUN_IN" GOLEM_SETUP_BOOTED=/run/current-system \
       /run/current-system/sw/bin/golem-setup-build; then
    say_log "the build could not be started"
    result later build
  fi
  unit_started=1
  last=""; last_bytes=-1; bytes_at=$(now); power_at=$(now); why=""; phase=""
  while :; do
    case "$(systemctl is-active "$UNIT.service" 2>/dev/null)" in
      active | activating | deactivating | reloading) ;;
      *) break ;;
    esac
    line=$(tail -n 1 "$RUN/progress" 2>/dev/null) || line=""
    if [ -n "$line" ] && [ "$line" != "$last" ]; then
      last=$line
      read -r pct done_b total_b bd bt phase _ <<< "$line"
      if [[ $pct =~ ^[0-9]+$ ]] && [[ $done_b =~ ^[0-9]+$ ]] && [[ $total_b =~ ^[0-9]+$ ]]; then
        mb_d=$(( (done_b + 524288) / 1048576 )); mb_t=$(( (total_b + 524288) / 1048576 ))
        [ "$mb_t" -ge "$mb_d" ] || mb_t=$mb_d
        case $phase in
          download) marker "$pct/100 download $mb_d $mb_t"
                    if [ "$done_b" != "$last_bytes" ]; then last_bytes=$done_b; bytes_at=$(now); fi ;;
          build | done) marker "$pct/100 build $bd $bt" ;;
          *) marker "$pct/100 prepare" ;;
        esac
      fi
    fi
    # No byte for a while: is the internet still there?
    if [ "${phase:-}" = download ] && [ $(( $(now) - bytes_at )) -ge "$STALL_AFTER" ]; then
      probe
      if ! online; then why=offline; say_log "no byte for $STALL_AFTER s and no internet"; break; fi
      bytes_at=$(now)
    fi
    if skipped; then why=user; say_log "ESC: the first start's screen finishes it"; break; fi
    if [ $(( $(now) - since )) -ge "$CAP" ]; then why=slow; say_log "$CAP s and not done: the first start's screen finishes it"; break; fi
    if [ $(( $(now) - power_at )) -ge "$POWER_EVERY" ]; then
      power_at=$(now); read_power
      if [ "$on_battery" = 1 ] && [ "${batt:-100}" -le "$BATTERY_STOP" ]; then why=battery; say_log "the battery is at ${batt} %"; break; fi
    fi
    sleep "$TICK"
  done
  if [ -n "$why" ]; then
    stop_unit; reader_stop
    result later "$why"
  fi
  # The try ended by itself.
  res=$(systemctl show -p Result --value "$UNIT.service" 2>/dev/null)
  unit_started=0
  systemctl reset-failed "$UNIT.service" >/dev/null 2>&1
  reader_stop
  rc=$(cat "$wrun/worker.rc" 2>/dev/null)
  [[ $rc =~ ^[0-9]+$ ]] || rc=1
  line=$(tail -n 1 "$RUN/progress" 2>/dev/null) || line=""
  if [ -n "$line" ]; then
    set -- $line
    [[ ${7:-} =~ ^[0-9]+$ ]] && carried=$((carried + $7))
    [[ ${1:-} =~ ^[0-9]+$ ]] && [ "$1" -gt "$floor" ] && floor=$1
  fi
  kind=$(classify "$rc" "$res")
  say_log "the try ended: exit $rc ($res) — $kind"
  case $kind in
    built)
      marker "100/100 done"
      say_log "built $(target_path /nix/var/nix/profiles/system): the next start is this machine's own system"
      result built ;;
    nocache | build)
      if [ "$rung" = r1 ]; then rung=r2; say_log "the ladder: the version as installed (r2)"; continue; fi
      result later build ;;
    network)
      probe
      if [ "$rung" = r1 ] && online && [ "$probe_github" != ok ]; then rung=r2; continue; fi
      if online; then
        if [ "$rung" = r1 ]; then rung=r2; continue; fi
        result later build
      fi
      result later offline ;;
    oom) result later memory ;;
    disk) result later disk ;;
  esac
  result later build
done
