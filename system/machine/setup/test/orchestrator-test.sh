#!/usr/bin/env bash
# test/orchestrator-test.sh — THE ORCHESTRATOR (../run.sh), its build (../worker.sh)
# and its ExecStopPost (../after.sh), proven on their own scripts with every
# program they run stood in for: systemctl (the build unit is worker.sh run
# for real, in the background), update (one behaviour a try, from a list),
# curl (the network: cache, GitHub, a portal), nmcli, systemd-inhibit,
# golem-diary, nix-store, date (a clock that can be wrong), and a power-supply
# tree. Times are shrunk (a tick of 0.1 s, the offer after 2 s…).
#
#   bash system/machine/setup/test/orchestrator-test.sh    (jq on PATH)
#   nix build .#checks.x86_64-linux.setup-orchestrator
#
# What must hold in every case (Max, 13-Dec: "no puede fallar"): the pending
# file is removed only by a finished build; a finished build asks for exactly
# one restart and anything else for none; no state is written without its
# cause (the screen's words); a failure never loops — the ladder ends at the
# desktop.
set -u
here=$(cd "${BASH_SOURCE[0]%/*}" && pwd)
setup=$here/..
command -v jq >/dev/null || { echo "orchestrator-test: needs jq on PATH" >&2; exit 2; }
ROOT=$(mktemp -d)
trap 'pkill -P $$ 2>/dev/null; [ -n "${KEEP:-}" ] || rm -rf "$ROOT"' EXIT
real_date=$(command -v date)

pass=0; fail=0
# (ONLY="wifi clock": those cases alone, by hand.)
ok()  { [ "${SKIP:-no}" = yes ] && return 0; echo "ok   $*"; pass=$((pass + 1)); }
bad() { [ "${SKIP:-no}" = yes ] && return 0; echo "FAIL $*"; fail=$((fail + 1)); }
is()  { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 — got [$2], wanted [$3]"; fi; }
has() { if grep -qF -- "$3" <<< "$2"; then ok "$1"; else bad "$1 — [$3] not in: $(head -c 400 <<< "$2")"; fi; }
hasnt() { if grep -qF -- "$3" <<< "$2"; then bad "$1 — [$3] is in: $(head -c 400 <<< "$2")"; else ok "$1"; fi; }

# ── the stand-ins ──────────────────────────────────────────────────────────
B=$ROOT/bin; mkdir -p "$B"
cat > "$B/systemctl" <<'EOF'
#!/usr/bin/env bash
echo "systemctl $*" >> "$T/calls"
args=(); for a in "$@"; do case $a in --no-block | -i | --value | -p) ;; *) args+=("$a") ;; esac; done
case "${args[0]} ${args[1]:-}" in
  "is-active golem-setup-build.service")
    if [ -f "$T/worker.pid" ] && kill -0 "$(cat "$T/worker.pid")" 2>/dev/null; then echo activating; else echo inactive; exit 3; fi ;;
  "start golem-setup-build.service")
    echo success > "$T/result"
    ( cd / && exec setsid bash "$SETUP/worker.sh" ) </dev/null >> "$T/worker.out" 2>&1 &
    echo $! > "$T/worker.pid" ;;
  "stop golem-setup-build.service")
    [ -f "$T/worker.pid" ] && kill -TERM -- -"$(cat "$T/worker.pid")" 2>/dev/null ;;
  "show Result") cat "$T/result" 2>/dev/null || echo success ;;
  "start golem-first-boot.service") ;;
  "reboot "* | "poweroff "*) echo "${args[0]}" >> "$T/power-asked" ;;
esac
exit 0
EOF
# update: the next behaviour of the list $T/updates, one a try.
cat > "$B/update" <<'EOF'
#!/usr/bin/env bash
echo "update $* NEED_CACHE=${GOLEM_REBUILD_NEED_CACHE:-} NIX_CONFIG=$(tr '\n' ',' <<< "${NIX_CONFIG:-}")" >> "$T/calls"
what=$(head -n1 "$T/updates"); sed -i 1d "$T/updates"
fx=$SETUP/test/nix-internal.log
half=$(grep -n '"fields":\[1064951,1260416,0,0\]' "$fx" | head -1 | cut -d: -f1)
case $what in
  ok)     cat "$fx" >> "$GOLEM_REBUILD_LOG"; ln -sfn "$T/sys-new" "$T/profile"; exit 0 ;;
  slow)   head -n "$half" "$fx" >> "$GOLEM_REBUILD_LOG"; sleep "${SLOW:-2}"; tail -n +"$((half + 1))" "$fx" >> "$GOLEM_REBUILD_LOG"
          ln -sfn "$T/sys-new" "$T/profile"; exit 0 ;;
  net)    head -n "$half" "$fx" >> "$GOLEM_REBUILD_LOG"
          echo '@nix {"action":"msg","level":0,"msg":"error: unable to download '"'"'https://cache.nixos.org/nar/x.nar.zst'"'"': Couldn'"'"'t resolve host name (6)"}' >> "$GOLEM_REBUILD_LOG"
          exit 1 ;;
  hang)   head -n "$half" "$fx" >> "$GOLEM_REBUILD_LOG"; exec sleep 1000 ;;
  enospc) echo '@nix {"action":"msg","level":0,"msg":"error: writing to file: No space left on device"}' >> "$GOLEM_REBUILD_LOG"; exit 1 ;;
  oom)    echo oom-kill > "$T/result"; kill -9 $$ ;;
  76 | 75 | 1) exit "$what" ;;
  *)      exit 1 ;;
esac
EOF
# curl: $T/net (up | down | portal | tls), $T/github (up | down)
cat > "$B/curl" <<'EOF'
#!/usr/bin/env bash
out=/dev/stdout; w=""; url=""
while [ $# -gt 0 ]; do
  case $1 in -o) out=$2; shift ;; -w) w=$2; shift ;; --max-time) shift ;; http*) url=$1 ;; esac
  shift
done
net=$(cat "$T/net" 2>/dev/null || echo up); gh=$(cat "$T/github" 2>/dev/null || echo up)
case $url in
  *github*) [ "$gh" = up ] && [ "$net" = up ] || exit 7; [ -z "$w" ] || printf 200; exit 0 ;;
  https://*)
    case $net in
      up) printf 'StoreDir: /nix/store\n' > "$out"; [ -z "$w" ] || printf 200; exit 0 ;;
      portal | tls) exit 60 ;;
      *) exit 6 ;;
    esac ;;
  http://*nix-cache-info)
    case $net in
      portal) printf '<html>sign in</html>' > "$out"; [ -z "$w" ] || printf 200; exit 0 ;;
      tls) printf 'StoreDir: /nix/store\n' > "$out"; [ -z "$w" ] || printf 200; exit 0 ;;
      *) exit 6 ;;
    esac ;;
  http://*)   # the clock's plain-HTTP Date
    [ "$net" != down ] || exit 6
    printf 'HTTP/1.1 200 OK\r\nDate: %s\r\n\r\n' "$(cat "$T/http-date" 2>/dev/null || echo 'Tue, 22 Dec 2026 10:00:00 GMT')" ;;
esac
EOF
# nmcli: the devices, the radio, the list, and a connection that comes up
# when the password is $T/wifi-psk.
cat > "$B/nmcli" <<'EOF'
#!/usr/bin/env bash
echo "nmcli $*" >> "$T/calls"
case "$*" in
  "-t -f TYPE,STATE,CONNECTION device") cat "$T/nm-devices" 2>/dev/null ;;
  "-t -f WIFI-HW,WIFI radio") cat "$T/nm-radio" 2>/dev/null || echo enabled:enabled ;;
  "radio wifi on") echo enabled:enabled > "$T/nm-radio"; : > "$T/nm-waking" ;;
  # (A radio switched off finds nothing; one just turned back on, nothing
  # the first time it is asked.)
  *"device wifi list"*)
    case $(cat "$T/nm-radio" 2>/dev/null) in *:disabled) exit 0 ;; esac
    [ -e "$T/nm-waking" ] && { rm -f "$T/nm-waking"; exit 0; }
    cat "$T/nm-wifi" 2>/dev/null ;;
  "connection load "*) ;;
  *"connection up uuid "*)
    f=$(grep -l "uuid=${@: -1}" "$NMDIR"/*.nmconnection | head -1)
    if grep -qx "psk=$(cat "$T/wifi-psk")" "$f"; then
      printf 'wifi:connected:%s\n' "$(sed -n 's/^id=//p' "$f")" > "$T/nm-devices"; echo up > "$T/net"; exit 0
    fi
    echo "Error: Connection activation failed: Secrets were required, but not provided." >&2; exit 4 ;;
  *"connection delete"*) ;;
esac
exit 0
EOF
cat > "$B/date" <<EOF
#!/usr/bin/env bash
off=\$(cat "\$T/clock-offset" 2>/dev/null || echo 0)
if [ "\${1:-}" = -s ]; then
  w=\${2#@}; echo \$(( w - \$($real_date +%s) )) > "\$T/clock-offset"; echo "date -s \$2" >> "\$T/calls"; exit 0
fi
if [ "\${1:-}" = +%s ]; then echo \$(( \$($real_date +%s) + off )); exit 0; fi
exec $real_date "\$@"
EOF
cat > "$B/timedatectl" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  *NTPSynchronized*)
    # ($T/ntp-step: NTP puts the clock right now — the wall clock jumps — and
    # says it is synchronised at the next ask.)
    if [ -e "$T/ntp-step" ]; then rm -f "$T/ntp-step"; echo 0 > "$T/clock-offset"; echo yes > "$T/ntp"; echo no; exit 0; fi
    cat "$T/ntp" 2>/dev/null || echo no ;;
esac
EOF
printf '#!/usr/bin/env bash\necho "inhibit $1" >> "$T/calls"\nexec sleep 1000\n' > "$B/systemd-inhibit"
printf '#!/usr/bin/env bash\necho "diary $*" >> "$T/calls"\n' > "$B/golem-diary"
printf '#!/usr/bin/env bash\necho "nix-store $*" >> "$T/calls"\n' > "$B/nix-store"
# (Their bash by its own path: a build sandbox has no /usr/bin/env.)
sed -i "1s|^#!/usr/bin/env bash|#!$BASH|" "$B"/*
chmod +x "$B"/*

# ── one case: a world of its own, the orchestrator run until it ends ──────
# case_setup <name>: $T is the world; then the case writes its scenario and
# calls run_orch [seconds].
case_setup() {
  echo "-- $1" >&2
  SKIP=no
  if [ -n "${ONLY:-}" ] && [[ " $ONLY " != *" $1 "* ]]; then SKIP=yes; fi
  T=$ROOT/$1; export T SETUP=$setup
  mkdir -p "$T"/{run,var/setup,power/AC,power/BAT0,nm,store,sys-old,sys-new/sw/bin}
  : > "$T/var/first-boot.pending"; : > "$T/calls"; : > "$T/updates"
  # The shebang names this shell itself: the build sandbox has no /usr/bin/env.
  printf '#!%s\necho 1111111111111111111111111111111111111111\n' "$(command -v bash)" > "$T/sys-new/sw/bin/nixos-version"; chmod +x "$T/sys-new/sw/bin/nixos-version"
  ln -sfn "$T/sys-old" "$T/profile"; ln -sfn "$T/sys-old" "$T/booted"
  echo up > "$T/net"; echo up > "$T/github"
  printf 'ethernet:connected:Wired connection 1\n' > "$T/nm-devices"
  echo Mains > "$T/power/AC/type"; echo 1 > "$T/power/AC/online"
  echo Battery > "$T/power/BAT0/type"; echo 80 > "$T/power/BAT0/capacity"; echo Charging > "$T/power/BAT0/status"
  export NMDIR=$T/nm
  export GOLEM_SETUP_RUN=$T/run GOLEM_SETUP_VAR=$T/var GOLEM_SETUP_POWER=$T/power \
    GOLEM_SETUP_PROFILE=$T/profile GOLEM_SETUP_BOOTED=$T/booted GOLEM_SETUP_NM_DIR=$T/nm GOLEM_SETUP_NOTICES=$T/notices \
    GOLEM_SETUP_LOCK=$T/run/rebuild.lock GOLEM_SETUP_PROC_LOCKS=$T/locks GOLEM_SETUP_STORE=$T/store \
    GOLEM_SETUP_PROGRESS=$setup/progress.jq GOLEM_SETUP_NOT_BEFORE=0 \
    GOLEM_SETUP_MEDIUM=$T/medium GOLEM_SETUP_CRYPT=$T/crypt GOLEM_SETUP_TRACE=$T/trace \
    GOLEM_SETUP_TICK=0.1 GOLEM_SETUP_OFFER_AFTER=2 GOLEM_SETUP_GITHUB_WAIT=2 GOLEM_SETUP_STALL_AFTER=1 \
    GOLEM_SETUP_LONG_AFTER=1000 GOLEM_SETUP_NTP_WAIT=1 GOLEM_SETUP_DEFER_PROBE=1 GOLEM_SETUP_DONE_HOLD=0 \
    GOLEM_SETUP_BACKOFF="0 0 1 1" GOLEM_SETUP_PROBE_EVERY=0 GOLEM_SETUP_SCAN_EVERY=0 GOLEM_SETUP_POWER_EVERY=0 \
    GOLEM_SETUP_POWER_WAIT=0
}
# run_orch [seconds]: the orchestrator, ended by itself or after the seconds.
run_orch() {
  local max=${1:-30}
  if [ "$SKIP" = yes ]; then calls=""; trace=""; asked=""; orc=skip; return; fi
  PATH="$B:$PATH" bash "$setup/run.sh" < /dev/null > "$T/out" 2>&1 &
  orch=$!
  local i=0
  while kill -0 "$orch" 2>/dev/null && [ "$i" -lt $((max * 10)) ]; do sleep 0.1; i=$((i + 1)); done
  if kill -0 "$orch" 2>/dev/null; then kill -TERM "$orch"; wait "$orch" 2>/dev/null; orc=timeout; else wait "$orch"; orc=$?; fi
  [ -f "$T/worker.pid" ] && kill -TERM -- -"$(cat "$T/worker.pid")" 2>/dev/null
  pkill -f "sleep 1000" -P "$orch" 2>/dev/null
  calls=$(cat "$T/calls"); trace=$(cat "$T/trace" 2>/dev/null)
  asked=$(cat "$T/power-asked" 2>/dev/null | tr '\n' ' ')
}
later() { ( sleep "$1"; shift; eval "$*" ) & }
pending() { [ -e "$T/var/first-boot.pending" ] && echo there || echo gone; }
tries_of() { grep -c '^update ' <<< "$calls"; }

# Every state written has a cause the screen has words for.
CAUSES=" checking no-device choose no-internet portal enterprise hardblock waiting-net clock prepare download build finish battery-low lock handover deferred shutdown poweroff cable-wifi cable cable-portal-wifi cable-portal "
every_state_has_its_words() {
  local bad_lines
  bad_lines=$(awk -v c="$CAUSES" '{ if ($2 == "" || index(c, " " $2 " ") == 0) print }' "$T/trace" 2>/dev/null | head -3)
  is "$1: every state written has its words" "$bad_lines" ""
}

# ── the cases ──────────────────────────────────────────────────────────────
case_setup fine
echo slow > "$T/updates"
run_orch
is "fine: the pending file is gone" "$(pending)" gone
is "fine: exactly one restart asked for" "$asked" "reboot "
has "fine: the newest version, from its published pieces only" "$calls" "update --converge NEED_CACHE=published"
has "fine: nix waits 90 s at most on a hung download" "$calls" "stalled-download-timeout = 90"
hasnt "fine: …and never compiles a failed download" "$calls" "fallback"
has "fine: first-boot.built names the new system" "$(cat "$T/var/first-boot.built")" "system=$T/sys-new"
has "fine: …and its version" "$(cat "$T/var/first-boot.built")" "rev=1111111111111111111111111111111111111111"
has "fine: on the charger the lid keeps building" "$calls" "inhibit --what=idle:sleep:handle-lid-switch"
has "fine: the bar reached 100" "$(cat "$T/run/state")" "pct=100"
has "fine: the bar went through the download" "$trace" "download download"
is "fine: the bar never went back" "$(awk '{ print $3 }' "$T/trace" | awk 'NR > 1 && $1 + 0 < p { b = 1 } { p = $1 + 0 } END { print b + 0 }')" 0
is "fine: the screen's active flag stays until the restart (the background jobs held)" "$([ -e "$T/run/active" ] && echo held || echo open)" held
every_state_has_its_words fine

case_setup drop
printf 'net\nok\n' > "$T/updates"
later 0.5 'echo down > "$T/net"'
later 2 'echo up > "$T/net"'
run_orch
is "a download dropped half-way: done" "$(pending) $asked" "gone reboot "
is "…in two tries of the same rung, never climbing" "$(tries_of) $(grep -c -- '--as-installed' <<< "$calls")" "2 0"
has "…and it said it was waiting for the internet" "$trace" "wait-net waiting-net"
is "…the bar never went back" "$(awk '{ print $3 }' "$T/trace" | awk 'NR > 1 && $1 + 0 < p { b = 1 } { p = $1 + 0 } END { print b + 0 }')" 0
every_state_has_its_words drop

case_setup offline
echo down > "$T/net"; printf 'ethernet:unavailable:\n' > "$T/nm-devices"; echo ok > "$T/updates"
later 3 'echo up > "$T/net"'
run_orch
is "offline at the start, then online: done" "$(pending) $asked" "gone reboot "
has "…it said: no Wi-Fi, a cable or the phone" "$trace" "connect no-device"
grep -q ' offer=1' "$T/trace" && ok "…after a while it offered the computer now (decision 2)" || bad "…the offer was never shown"
every_state_has_its_words offline

case_setup use-now
echo down > "$T/net"; printf 'ethernet:unavailable:\n' > "$T/nm-devices"
later 2.5 'printf "verb=use-now\n" > "$T/run/request"'
run_orch
is "use it now: the screen ends, no restart, the build stays pending" "$orc $(pending) [$asked]" "0 there []"
is "…not handed over for good (the next start looks for the internet)" "$([ -e "$T/var/setup.deferred" ] && echo deferred) $([ -e "$T/var/setup.handed-over" ] && echo handed)" "deferred "
has "…the build in the background" "$calls" "start --no-block golem-first-boot.service"
has "…the diary says the person chose it" "$calls" "who=you"
is "…no notice for a choice the person made" "$([ -e "$T/notices/setup-later" ] && echo there || echo none)" none
is "…the background jobs are let go" "$([ -e "$T/run/active" ] && echo held || echo open)" open
# The next start, still offline: straight to the desktop.
: > "$T/calls"; rm -f "$T/trace"
run_orch
is "the next start, still offline: the desktop at once" "$orc $(tries_of) $(pending)" "0 0 there"
has "…the background job again" "$calls" "start --no-block golem-first-boot.service"
# …and online: the screen runs.
echo up > "$T/net"; echo ok > "$T/updates"; : > "$T/calls"
run_orch
is "the start after, online: the screen runs and finishes" "$(pending) $asked" "gone reboot "
is "…the deferral is over" "$([ -e "$T/var/setup.deferred" ] && echo still || echo over)" over

case_setup github-down
echo down > "$T/github"; printf '75\nok\n' > "$T/updates"
run_orch
is "GitHub down, the cache up: done" "$(pending) $asked" "gone reboot "
has "…on the version as installed (r2), after the wait" "$calls" "update --as-installed NEED_CACHE="
is "…r1 tried once, then r2" "$(grep -c -- '--converge' <<< "$calls") $(grep -c -- '--as-installed' <<< "$calls")" "1 1"
has "…and it said it was waiting for the internet meanwhile" "$trace" "wait-net waiting-net"

case_setup nocache
printf '76\nok\n' > "$T/updates"
run_orch
is "no published pieces (76): r2 at once, done" "$(pending) $asked $(grep -c -- '--as-installed' <<< "$calls")" "gone reboot  1"
hasnt "…nothing waited for the network" "$trace" "waiting-net"

case_setup ladder
printf '1\n1\nok\n' > "$T/updates"
run_orch
is "two build failures of r1: r2, which finishes" "$(pending) $asked $(grep -c -- '--converge NEED' <<< "$calls") $(grep -c -- '--as-installed' <<< "$calls")" "gone reboot  2 1"

case_setup r3
printf '1\n1\n1\n1\n1\n1\n' > "$T/updates"
run_orch
is "r2 failing too: the desktop (r3) — no restart, the build still pending" "$orc [$asked] $(pending)" "0 [] there"
is "…four tries, never a loop" "$(tries_of)" 4
is "…handed over for good" "$([ -e "$T/var/setup.handed-over" ] && echo yes)" yes
has "…the build in the background" "$calls" "start --no-block golem-first-boot.service"
has "…the diary says it finishes later" "$calls" 'diary Could not finish setting up this computer yet -- job=setup ok=no'
has "…and the screen said so" "$trace" "handover handover"
is "…and the owner's desktop has its notice to say (readable by the owner)" "$(stat -c %a "$T/notices/setup-later" 2>/dev/null)" 644
every_state_has_its_words r3

case_setup enospc
printf 'enospc\nok\n' > "$T/updates"
run_orch
is "a full disk: collected, tried again, done" "$(pending) $asked $(grep -c '^nix-store --gc' <<< "$calls")" "gone reboot  1"

case_setup oom
printf 'oom\nok\n' > "$T/updates"
run_orch
is "out of memory: tried again, one build at a time, done" "$(pending) $asked" "gone reboot "
has "…the second try with max-jobs 1 and one core" "$(grep '^update' <<< "$calls" | tail -1)" "max-jobs = 1,cores = 1"
is "…on the same rung" "$(grep -c -- '--as-installed' <<< "$calls")" 0

case_setup battery
echo 0 > "$T/power/AC/online"; echo Discharging > "$T/power/BAT0/status"; echo 41 > "$T/power/BAT0/capacity"
printf 'hang\nok\n' > "$T/updates"
later 1 'echo 7 > "$T/power/BAT0/capacity"'
later 2.5 'echo 1 > "$T/power/AC/online"; echo Charging > "$T/power/BAT0/status"'
run_orch
is "battery: at 7 % the build waits, the charger resumes it, done" "$(pending) $asked" "gone reboot "
grep -qx "inhibit --what=idle:sleep" <<< "$calls" && ok "…on the battery the lid's own sleep stays" || bad "…on the battery the lid's own sleep stays: $(grep inhibit <<< "$calls" | head -3)"
has "…the build was stopped, not frozen" "$calls" "stop --no-block golem-setup-build.service"
has "…and the screen said to plug it in" "$trace" "battery-pause battery-low"
is "…a stop for the battery is no failure (r1 twice, no r2)" "$(grep -c -- '--converge' <<< "$calls") $(grep -c -- '--as-installed' <<< "$calls")" "2 0"
every_state_has_its_words battery

case_setup charger-not-keeping-up
echo 1 > "$T/power/AC/online"; echo Discharging > "$T/power/BAT0/status"; echo 6 > "$T/power/BAT0/capacity"
echo ok > "$T/updates"
later 1.5 'echo Charging > "$T/power/BAT0/status"'
run_orch
has "a charger that does not keep up counts as the battery: no build at 6 %" "$trace" "battery-pause battery-low"
is "…a charger that charges: done" "$(pending) $asked" "gone reboot "

case_setup critical
echo 0 > "$T/power/AC/online"; echo Discharging > "$T/power/BAT0/status"; echo 5 > "$T/power/BAT0/capacity"
echo hang > "$T/updates"
run_orch 10
is "5 % unplugged: a clean power-off, the build pending for the next start" "$asked $(pending)" "poweroff  there"
has "…and the screen said why" "$trace" "poweroff poweroff"

case_setup wifi
echo down > "$T/net"; printf 'wifi:disconnected:\n' > "$T/nm-devices"
printf ' :Casa:72:WPA2\n :Vecino:40:WPA1 WPA2\n' > "$T/nm-wifi"; echo 'la clave secreta' > "$T/wifi-psk"
echo ok > "$T/updates"
later 0.8 'printf "verb=wifi\nssid=Casa\npsk=mal\nsecurity=WPA2\n" > "$T/run/request"'
later 2 'grep -q "wifi_err=wrong" "$T/run/state" && touch "$T/saw-wrong"; printf "verb=wifi\nssid=Casa\npsk=la clave secreta\nsecurity=WPA2\n" > "$T/run/request"'
run_orch
is "Wi-Fi: a wrong password, then the right one: done" "$(pending) $asked" "gone reboot "
has "…the list was shown" "$trace" "wifi choose"
is "…the wrong password was said" "$([ -e "$T/saw-wrong" ] && echo said)" said
f=$(ls "$T"/nm/*.nmconnection 2>/dev/null)
is "…one network file kept (the wrong one taken away), root's alone" "$(wc -w <<< "$f") $(stat -c %a $f 2>/dev/null)" "1 600"
has "…named after the network" "$(cat $f)" "id=Casa"
has "…its password inside" "$(cat $f)" "psk=la clave secreta"
hasnt "…and never on a command line" "$calls" "secreta"
has "…the connection row says the network" "$(cat "$T/run/state")" "net=Casa"
every_state_has_its_words wifi

case_setup portal
echo portal > "$T/net"; printf 'wifi:connected:Hotel\n' > "$T/nm-devices"; printf ' :Hotel:80:\n' > "$T/nm-wifi"
later 1 'echo up > "$T/net"'
echo ok > "$T/updates"
run_orch
has "a captive portal is named for what it is" "$trace" "wifi portal"
is "…another network, then done" "$(pending) $asked" "gone reboot "

# A CABLE WITH NO INTERNET BEHIND IT (a router offline, a login page): the
# cable is said to be one — never «» — with the actions this machine has.
case_setup cable
echo down > "$T/net"; printf 'ethernet:connected:Wired connection 1\n' > "$T/nm-devices"
later 2.5 'echo up > "$T/net"'
echo ok > "$T/updates"
run_orch
has "a cable with no internet, no Wi-Fi card: the cable is named, the router and the phone are the actions" "$trace" "connect cable "
hasnt "…never a Wi-Fi list, never an empty name" "$trace" "wifi "
is "…the internet back: done" "$(pending) $asked" "gone reboot "
every_state_has_its_words cable

case_setup cable-wifi
echo down > "$T/net"; printf 'ethernet:connected:Wired connection 1\nwifi:disconnected:\n' > "$T/nm-devices"
printf ' :Casa:72:WPA2\n' > "$T/nm-wifi"
later 2.5 'echo up > "$T/net"'
echo ok > "$T/updates"
run_orch
has "a cable with no internet and a Wi-Fi card: the cable is named, with the Wi-Fi list" "$trace" "wifi cable-wifi"
hasnt "…never an empty name" "$trace" "wifi no-internet"
is "…the internet back: done" "$(pending) $asked" "gone reboot "

case_setup cable-portal
echo portal > "$T/net"; printf 'ethernet:connected:Wired connection 1\n' > "$T/nm-devices"
later 2.5 'echo up > "$T/net"'
echo ok > "$T/updates"
run_orch
has "a login page on the cable: said as the cable's" "$trace" "connect cable-portal"
is "…then done" "$(pending) $asked" "gone reboot "

# THE RADIO SWITCHED OFF: turned back on, its networks asked for at once, and
# the list never emptied meanwhile — "No Wi-Fi found" is never said of a
# machine that has Wi-Fi.
case_setup radio-back
echo down > "$T/net"; printf 'wifi:disconnected:\n' > "$T/nm-devices"; echo enabled:disabled > "$T/nm-radio"
printf ' :Casa:72:WPA2\n' > "$T/nm-wifi"
later 4 'echo up > "$T/net"'
echo ok > "$T/updates"
run_orch
has "the radio switched off: turned back on" "$calls" "nmcli radio wifi on"
has "…and its networks asked for at once" "$calls" "nmcli device wifi rescan"
has "…the list shown" "$trace" "wifi choose"
hasnt "…never \"no Wi-Fi found\"" "$trace" "connect no-device"
is "…then done" "$(pending) $asked" "gone reboot "

case_setup clock
d=$($real_date +%s); echo $(( -20 * 365 * 86400 )) > "$T/clock-offset"; export GOLEM_SETUP_NOT_BEFORE=$((d - 86400))
echo tls > "$T/net"; echo 'Tue, 22 Dec 2026 10:00:00 GMT' > "$T/http-date"
later 1.5 'echo up > "$T/net"'
echo ok > "$T/updates"
run_orch
has "a clock in 2006, no NTP: set forward from a plain HTTP Date" "$calls" "date -s @"
has "…the screen said so" "$trace" "clock clock"
is "…and never earlier than the medium's own time" "$(( $(PATH="$B:$PATH" date +%s) >= GOLEM_SETUP_NOT_BEFORE ))" 1
is "…then done" "$(pending) $asked" "gone reboot "
export GOLEM_SETUP_NOT_BEFORE=0

case_setup clock-ntp
d=$($real_date +%s); echo $(( -20 * 365 * 86400 )) > "$T/clock-offset"; export GOLEM_SETUP_NOT_BEFORE=$((d - 86400))
echo tls > "$T/net"; : > "$T/ntp-step"
later 1.5 'echo up > "$T/net"'
echo ok > "$T/updates"
# (A wait of whole seconds: 1 s could end after a single tick, before NTP's
# second answer. A machine waits 60.)
export GOLEM_SETUP_NTP_WAIT=3
run_orch
export GOLEM_SETUP_NTP_WAIT=1
has "a clock in 2006, NTP answering: NTP sets it, and the wait sees it (not timed with the clock that jumped)" "$(cat "$T/out")" "the clock: set by NTP"
hasnt "…no HTTP Date after it" "$calls" "date -s @"
is "…then done" "$(pending) $asked" "gone reboot "
export GOLEM_SETUP_NOT_BEFORE=0

case_setup usb
: > "$T/medium"; : > "$T/crypt"
echo ok > "$T/updates"
later 1.5 'rm -f "$T/medium"'
run_orch
has "the installer's memory stick still in: it says so" "$trace" "usb=1"
is "…and restarts only once it is out" "$(pending) $asked" "gone reboot "
has "…an encrypted disk: the password once more, said before" "$(cat "$T/run/state")" "crypt=1"

case_setup stall
printf 'hang\n' > "$T/updates"
run_orch 4
has "no byte for a while: the screen says the connection is very slow or stopped" "$trace" "stall=1"

case_setup resumed
echo 3 > "$T/var/setup.tries"; printf 'carried=1000000\nfloor=40\nrung=r2\n' > "$T/var/setup.progress"
echo slow > "$T/updates"
run_orch
has "after a power cut: \"continuing where it left off\"" "$(cat "$T/run/state")" "resumed=1"
has "…on the rung it had reached" "$calls" "update --as-installed"
is "…the bar starts where it was, never below" "$(awk '$3 + 0 < 40 { print; exit }' "$T/trace")" ""

case_setup lock-held
printf 'hang\n' > "$T/updates"; : > "$T/run/rebuild.lock"
dev=$(stat -c '%Hd %Ld' "$T/run/rebuild.lock"); ino=$(stat -c %i "$T/run/rebuild.lock")
printf '1: FLOCK  ADVISORY  WRITE %s %02x:%02x:%s 0 EOF\n' $$ ${dev% *} ${dev#* } "$ino" > "$T/locks"
run_orch 3
has "another of the system's jobs holds the rebuild lock: the screen names it" "$trace" "waiting-lock lock"

# ── the ExecStopPost: the orchestrator itself ended badly ──────────────────
case_setup after
: > "$T/run/active"
SERVICE_RESULT=exit-code EXIT_CODE=killed EXIT_STATUS=SEGV PATH="$B:$PATH" bash "$setup/after.sh"
calls=$(cat "$T/calls")
is "the orchestrator crashed: the desktop (r3), the build in the background" "$([ -e "$T/var/setup.handed-over" ] && echo handed) $(grep -c 'start --no-block golem-first-boot.service' <<< "$calls")" "handed 1"
is "…the background jobs let go" "$([ -e "$T/run/active" ] && echo held || echo open)" open
is "…and the owner's desktop has its notice to say" "$(stat -c %a "$T/notices/setup-later" 2>/dev/null)" 644
case_setup after-shutdown
: > "$T/run/stopping"
SERVICE_RESULT=signal PATH="$B:$PATH" bash "$setup/after.sh"
is "a shutdown is not a crash: nothing handed over" "$([ -e "$T/var/setup.handed-over" ] && echo handed || echo no) $(wc -l < "$T/calls")" "no 0"
case_setup after-ok
SERVICE_RESULT=success PATH="$B:$PATH" bash "$setup/after.sh"
is "a screen that ended well: nothing to do" "$([ -e "$T/var/setup.handed-over" ] && echo handed || echo no) $(wc -l < "$T/calls")" "no 0"

echo "== $pass passed, $fail failed"
[ "$fail" = 0 ]
