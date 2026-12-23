#!/usr/bin/env bash
# setup/run.sh — THE ORCHESTRATOR of the "Finishing the installation" screen
# (../setup-screen.nix; proyectos/pantalla-terminando-de-instalar.md §2.5–2.11).
#
# After the installer's restart, before any desktop: the machine's own system
# is built (update --converge, the same as ever) and the machine restarts into
# it by itself. This is the screen's main process, root, on tty1. It decides;
# it never draws. Three processes, so that neither drawing nor a restart of
# the screen touches the build:
#
#   run.sh        this: the states, the network, the clock, the power, the
#                 ladder; writes $RUN/state (key=value) for the screen
#   screen.sh     the screen (its child): draws $RUN/state, writes the
#                 person's answers (a Wi-Fi network, "use it now") to
#                 $RUN/request; restarted within a second if it dies
#   worker.sh     the build (golem-setup-build.service): one try of a rung
#
# "NO PUEDE FALLAR" (Max, 13-Dec): there is no failure state and no dead end.
# Every wait says its cause and its action. A network that fails is waited
# for, and said, without limit; a build that fails climbs THE LADDER:
#
#   r1  the newest version, only from its published pieces
#       (update --converge, GOLEM_REBUILD_NEED_CACHE=published)
#   r2  the version as installed (update --as-installed)
#   r3  the desktop of today, the build finishing in the background
#       (golem-first-boot.service) — the safety net, never a loop
#
# Its programs are taken from PATH and its places and times from GOLEM_SETUP_*
# (below), so checks.setup-orchestrator runs this same file with every
# program stood in for (test/orchestrator-test.sh).
set -u

RUN=${GOLEM_SETUP_RUN:-/run/golem-setup}
VAR=${GOLEM_SETUP_VAR:-/var/lib/golem}
POWER=${GOLEM_SETUP_POWER:-/sys/class/power_supply}
PROFILE=${GOLEM_SETUP_PROFILE:-/nix/var/nix/profiles/system}
BOOTED=${GOLEM_SETUP_BOOTED:-/run/booted-system}
NMDIR=${GOLEM_SETUP_NM_DIR:-/etc/NetworkManager/system-connections}
LOCKFILE=${GOLEM_SETUP_LOCK:-/run/golem-rebuild.lock}
PROC_LOCKS=${GOLEM_SETUP_PROC_LOCKS:-/proc/locks}
STORE=${GOLEM_SETUP_STORE:-/nix/store}
SCREEN=${GOLEM_SETUP_SCREEN:-}                 # the screen's program; none in the checks
PROGRESS=${GOLEM_SETUP_PROGRESS:-${BASH_SOURCE[0]%/*}/progress.jq}
NOT_BEFORE=${GOLEM_SETUP_NOT_BEFORE:-0}        # the medium's commit time: a clock before it is wrong
CACHE_URL=${GOLEM_SETUP_CACHE_URL:-https://cache.nixos.org}
CACHE_HTTP=${GOLEM_SETUP_CACHE_HTTP:-http://cache.nixos.org}
GITHUB_URL=${GOLEM_SETUP_GITHUB_URL:-https://github.com}
MEDIUM=${GOLEM_SETUP_MEDIUM:-/dev/disk/by-label/STANDARD_INST}
CRYPT=${GOLEM_SETUP_CRYPT:-/dev/disk/by-partlabel/crypt}
TICK=${GOLEM_SETUP_TICK:-1}
OFFER_AFTER=${GOLEM_SETUP_OFFER_AFTER:-120}    # no way online this long: "use it now" (decision 2)
GITHUB_WAIT=${GOLEM_SETUP_GITHUB_WAIT:-600}    # GitHub down, the cache up, this long: r2
STALL_AFTER=${GOLEM_SETUP_STALL_AFTER:-60}     # no byte this long: "very slow or stopped"
LONG_AFTER=${GOLEM_SETUP_LONG_AFTER:-2700}     # 45 min: "taking longer than usual"
NTP_WAIT=${GOLEM_SETUP_NTP_WAIT:-60}
DEFER_PROBE=${GOLEM_SETUP_DEFER_PROBE:-10}     # after "use it now": the next start looks this long
DONE_HOLD=${GOLEM_SETUP_DONE_HOLD:-5}
BACKOFF=(${GOLEM_SETUP_BACKOFF:-10 30 60 120})
PROBE_EVERY=${GOLEM_SETUP_PROBE_EVERY:-5}
SCAN_EVERY=${GOLEM_SETUP_SCAN_EVERY:-15}
RESCAN_EVERY=${GOLEM_SETUP_RESCAN_EVERY:-2}    # the radio just back on: the list asked for this often…
RESCAN_GRACE=${GOLEM_SETUP_RESCAN_GRACE:-30}   # …this long, or until it finds a network
NOTICES=${GOLEM_SETUP_NOTICES:-/var/lib/golem-notices}   # what the owner's desktop reads (a hand-over's notice)
POWER_EVERY=${GOLEM_SETUP_POWER_EVERY:-5}

pending=$VAR/first-boot.pending
handed=$VAR/setup.handed-over
deferred=$VAR/setup.deferred
tries_file=$VAR/setup.tries
kept_file=$VAR/setup.progress
built_file=$VAR/first-boot.built
log=$VAR/setup/nix.log

say_log() { echo "golem-setup: $*" >&2; }
# Seconds that only go forward (/proc/uptime): every wait and every "for how
# long" is measured with these. The wall clock is what this screen may put
# right — from 2009 to today in one step — and a wait measured with it ended
# the moment NTP set the clock (fix_clock never saw NTP's answer, and every
# timer here, "taking longer than usual" too, ran out at once: checks.setup-vm,
# clock-ntp). The wall clock (wall) is only asked whether it is wrong.
now() { local up; { read -r up _ < /proc/uptime; } 2>/dev/null && [ -n "$up" ] && { echo "${up%.*}"; return; }; date +%s; }
wall() { date +%s; }
# A file the next start must find after a power cut (the tries, the bar
# kept): written whole and flushed, the file and then its folder. Without it
# a cut in a try's first seconds lost them — ext4 holds a new file's data up
# to 30 s — and the next start said nothing of "where it left off"
# (checks.setup-vm, reset).
persist() {   # persist <file> <content>
  printf '%s' "$2" > "$1.tmp" || return 0
  sync -- "$1.tmp" 2>/dev/null
  mv -f "$1.tmp" "$1" && sync -- "${1%/*}" 2>/dev/null
  return 0
}

# ── what the screen draws ─────────────────────────────────────────────────
# One key=value a line, written whole (tmp + rename): the screen never reads
# half a file. Every state carries a cause the screen says, and the action
# with it — a state the screen has no words for does not exist (the checks).
declare -A S=()
S[state]=connect; S[cause]=checking; S[pct]=0; S[step]=1
publish() {
  local k tmp=$RUN/state.tmp
  {
    for k in "${!S[@]}"; do printf '%s=%s\n' "$k" "${S[$k]}"; done
  } > "$tmp" && mv -f "$tmp" "$RUN/state"
  # (GOLEM_SETUP_TRACE: every state written, a line each — for the checks.)
  [ -z "${GOLEM_SETUP_TRACE:-}" ] || printf '%s %s %s offer=%s usb=%s stall=%s wifi_err=%s\n' \
    "${S[state]}" "${S[cause]}" "${S[pct]}" "${S[offer]:-0}" "${S[usb]:-0}" "${S[stall]:-0}" "${S[wifi_err]:-}" >> "$GOLEM_SETUP_TRACE"
  return 0
}
set_state() {   # set_state <state> <cause> [arg]
  S[state]=$1; S[cause]=$2; S[arg]=${3:-}
}
bar() {   # the bar never goes back
  [ "${1:-0}" -gt "${S[pct]:-0}" ] 2>/dev/null && S[pct]=$1
  return 0
}

# ── the screen itself (screen.sh), restarted if it dies ───────────────────
tui=""; tui_starts=0; tui_window=0
tui_tick() {
  [ -n "$SCREEN" ] || return 0
  if [ -n "$tui" ] && kill -0 "$tui" 2>/dev/null; then return 0; fi
  # (A screen that keeps dying is started again at most once a second.)
  local t; t=$(now)
  if [ "$tui_window" != "$t" ]; then tui_window=$t; tui_starts=0; fi
  tui_starts=$((tui_starts + 1))
  [ "$tui_starts" -le 1 ] || return 0
  [ -z "$tui" ] || say_log "the screen ended: started again"
  "$SCREEN" <&3 &
  tui=$!
}

# ── the power: the charger, the battery, the lid ──────────────────────────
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

inhibitor=""; inhibit_what=""
inhibit() {
  # On the charger a closed lid keeps building (decision 3); on the battery the
  # lid's own sleep stays (it sleeps, and the build goes on at the wake).
  local what=idle:sleep:handle-lid-switch
  [ "$on_battery" = 1 ] && what=idle:sleep
  if [ "$what" = "$inhibit_what" ] && [ -n "$inhibitor" ] && kill -0 "$inhibitor" 2>/dev/null; then return 0; fi
  [ -z "$inhibitor" ] || kill "$inhibitor" 2>/dev/null
  systemd-inhibit --what="$what" --mode=block --who=Standard \
    --why="Finishing the installation" sleep infinity </dev/null >/dev/null 2>&1 &
  inhibitor=$!; inhibit_what=$what
}

# ── the network ───────────────────────────────────────────────────────────
# The probe: cache.nixos.org must answer as the cache it is (client.nix's
# test), and GitHub must answer (the newest version's pieces are there).
# curl's code names the cause: 6 DNS, 7/28 unreachable, a TLS error the clock
# or an interception; an http:// answer that is not the cache, a portal.
probe_cache=fail; probe_github=fail; probe_why=""
probe() {
  local body code rc=0
  body=$(mktemp "$RUN/probe.XXXXXX")
  code=$(curl -sS --max-time 8 -o "$body" -w '%{http_code}' "$CACHE_URL/nix-cache-info" 2>/dev/null) || rc=$?
  if [ "$rc" = 0 ] && [ "$code" = 200 ] && grep -q '^StoreDir: /nix/store$' "$body"; then
    probe_cache=ok; probe_why=""
  else
    probe_cache=fail
    case $rc in
      6) probe_why=dns ;;
      7 | 28 | 56 | 52) probe_why=unreachable ;;
      35 | 51 | 53 | 54 | 58 | 59 | 60 | 77 | 80 | 82 | 83 | 90 | 91) probe_why=tls ;;
      *) probe_why=other ;;
    esac
    if [ "$probe_why" = tls ] || [ "$probe_why" = other ]; then
      : > "$body"; rc=0
      code=$(curl -s --max-time 8 -o "$body" -w '%{http_code}' "$CACHE_HTTP/nix-cache-info" 2>/dev/null) || rc=$?
      if [ "$rc" = 0 ] && { [ "$code" != 200 ] || ! grep -q '^StoreDir: /nix/store$' "$body"; }; then
        probe_why=portal
      fi
    fi
  fi
  rm -f "$body"
  rc=0
  code=$(curl -sS --max-time 8 -o /dev/null -w '%{http_code}' "$GITHUB_URL" 2>/dev/null) || rc=$?
  if [ "$rc" = 0 ] && [[ "$code" =~ ^[23] ]]; then probe_github=ok; else probe_github=fail; fi
  return 0
}
online() { [ "$probe_cache" = ok ]; }

# What NetworkManager has: a device that works, Wi-Fi, its radio. A
# connection that is not Wi-Fi is a cable (a phone's USB tethering is one
# too): it has no name to say — the screen says "by cable".
wifi_dev=0; connected_ssid=""; connected=0; wired=0; radio=on
read_devices() {
  local line t st con
  wifi_dev=0; connected=0; wired=0; connected_ssid=""
  while IFS= read -r line; do
    t=${line%%:*}; line=${line#*:}; st=${line%%:*}; con=${line#*:}
    case $t in
      wifi) wifi_dev=1
            case $st in connected | 'connected '*) connected=1; connected_ssid=$con ;; esac ;;
      loopback | bridge | tun | wireguard | dummy | wifi-p2p) ;;
      *) case $st in connected | 'connected '*) connected=1; wired=1 ;; esac ;;
    esac
  done < <(nmcli -t -f TYPE,STATE,CONNECTION device 2>/dev/null)
  read_radio
}
read_radio() {
  local line
  radio=on
  line=$(nmcli -t -f WIFI-HW,WIFI radio 2>/dev/null) || line=""
  case $line in
    disabled:* | missing:*) radio=hard ;;
    *:disabled) radio=soft ;;
  esac
}
# THE WI-FI LIST. A radio switched off finds nothing, and a radio just turned
# back on finds nothing for a moment: neither empties the list the screen
# shows (a scan then once left "No Wi-Fi found" on a machine that has it,
# checks.setup-vm-wifi). Just after the radio is back, the list is asked for
# every RESCAN_EVERY seconds until networks are found or RESCAN_GRACE is up.
scan_at=0; rescan_until=0
scan() {
  scan_at=$(now)
  read_radio
  [ "$radio" = on ] || return 0
  # in-use:ssid:signal:security, as the screen lists them (strongest first,
  # one line a network; nmcli escapes a ':' in a name as '\:').
  nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY device wifi list --rescan auto 2>/dev/null \
    | awk -F'\n' 'length($0) > 0' > "$RUN/wifi.tmp"
  if [ ! -s "$RUN/wifi.tmp" ] && [ "$(now)" -lt "$rescan_until" ]; then rm -f "$RUN/wifi.tmp"; return 0; fi
  mv -f "$RUN/wifi.tmp" "$RUN/wifi"
  [ ! -s "$RUN/wifi" ] || rescan_until=0
}
radio_on() {   # the radio was switched off in software: on again, and a scan at once
  say_log "the Wi-Fi radio was off: turned back on, and its networks asked for"
  nmcli radio wifi on >/dev/null 2>&1
  radio=on
  nmcli device wifi rescan >/dev/null 2>&1   # (refused while the card wakes: the list below asks again)
  rescan_until=$(( $(now) + RESCAN_GRACE )); scan_at=0
}

# A NETWORK THE PERSON CHOSE, made by root as NetworkManager's own file: the
# password is never on a command line (/proc/*/cmdline is anyone's to read).
# Named after the network, kept for the owner's own system (gen-2 starts
# online).
kf_escape() {   # a keyfile string value
  local v=$1
  v=${v//\\/\\\\}; v=${v//$'\n'/\\n}; v=${v//$'\t'/\\t}; v=${v//$'\r'/\\r}
  [[ $v == ' '* ]] && v="\\s${v# }"
  printf '%s' "$v"
}
kf_ssid() {   # a name with nothing but plain characters as itself; else its bytes
  local s=$1
  if [[ $s =~ ^[A-Za-z0-9\ _.@+-]+$ ]] && [[ $s != ' '* ]] && [[ $s != *' ' ]]; then printf '%s' "$s"; return; fi
  printf '%s' "$s" | od -An -tu1 -v | tr -s ' \n' ' ' | sed 's/^ //; s/ $//; s/ /;/g; s/$/;/'
}
wifi_connect() {   # ssid psk security hidden → 0 connected, 1 refused (the password), 2 other
  local ssid=$1 psk=$2 sec=$3 hidden=$4 uuid name file mgmt=""
  if [[ $sec == *802.1X* ]]; then return 3; fi
  if [ -n "$psk" ]; then
    if [[ $sec == *WPA3* ]] && [[ $sec != *WPA2* ]] && [[ $sec != *WPA1* ]]; then mgmt=sae
    elif [[ $sec == *WEP* ]]; then mgmt=wep
    else mgmt=wpa-psk; fi
  fi
  uuid=$(cat /proc/sys/kernel/random/uuid 2>/dev/null || od -An -tx1 -N16 /dev/urandom | tr -d ' \n' | sed 's/^\(.\{8\}\)\(.\{4\}\)\(.\{4\}\)\(.\{4\}\)/\1-\2-\3-\4-/')
  name=$(printf '%s' "$ssid" | tr -c 'A-Za-z0-9_.-' '_' | cut -c1-40)
  file=$NMDIR/${name:-wifi}-${uuid:0:8}.nmconnection
  install -d -m 700 "$NMDIR"
  (
    umask 077
    {
      printf '[connection]\nid=%s\nuuid=%s\ntype=wifi\nautoconnect=true\n\n' "$(kf_escape "$ssid")" "$uuid"
      printf '[wifi]\nmode=infrastructure\nssid=%s\n' "$(kf_ssid "$ssid")"
      [ "$hidden" = 1 ] && printf 'hidden=true\n'
      case $mgmt in
        wpa-psk | sae) printf '\n[wifi-security]\nkey-mgmt=%s\npsk=%s\n' "$mgmt" "$(kf_escape "$psk")" ;;
        wep) printf '\n[wifi-security]\nkey-mgmt=none\nwep-key-type=2\nwep-key0=%s\n' "$(kf_escape "$psk")" ;;
      esac
      printf '\n[ipv4]\nmethod=auto\n\n[ipv6]\nmethod=auto\n'
    } > "$file.tmp"
  )
  chmod 600 "$file.tmp" && mv -f "$file.tmp" "$file"
  nmcli connection load "$file" >/dev/null 2>&1 || nmcli connection reload >/dev/null 2>&1
  if nmcli --wait 45 connection up uuid "$uuid" >/dev/null 2>"$RUN/nmcli.err"; then
    return 0
  fi
  say_log "the network '$ssid' did not come up: $(head -c 300 "$RUN/nmcli.err")"
  # A profile that did not work does not stay (nor reach the owner's system).
  nmcli connection delete uuid "$uuid" >/dev/null 2>&1
  rm -f "$file"
  if [ -n "$psk" ] && grep -qiE 'secrets were required|password|802-11-wireless-security|psk|auth' "$RUN/nmcli.err"; then return 1; fi
  [ -n "$psk" ] && return 1
  return 2
}

# The person's answers, from the screen.
handle_request() {
  local f=$RUN/request verb="" ssid="" psk="" sec="" hidden=0 id="" k v rc
  [ -f "$f" ] || return 0
  while IFS= read -r line; do
    k=${line%%=*}; v=${line#*=}
    case $k in verb) verb=$v ;; ssid) ssid=$v ;; psk) psk=$v ;; security) sec=$v ;; hidden) hidden=$v ;; id) id=$v ;; esac
  done < "$f"
  rm -f "$f"
  case $verb in
    use-now)
      [ "${S[offer]:-0}" = 1 ] || return 0
      say_log "the person chose to use the computer now; it finishes the next time there is internet"
      hand_over deferred ;;
    wifi)
      [ -n "$ssid" ] || return 0
      S[connecting]=$ssid; S[wifi_err]=""; publish
      rc=0; wifi_connect "$ssid" "$psk" "$sec" "$hidden" || rc=$?
      S[connecting]=""; S[wifi_id]=$id
      case $rc in
        0) S[wifi_err]=""; probe_at=0 ;;
        1) S[wifi_err]=wrong; S[wifi_ssid]=$ssid ;;
        3) S[wifi_err]=enterprise; S[wifi_ssid]=$ssid ;;
        *) S[wifi_err]=failed; S[wifi_ssid]=$ssid ;;
      esac ;;
    rescan) scan ;;
  esac
  psk=""
}

# ── the clock ─────────────────────────────────────────────────────────────
# A dead CMOS battery starts the machine in 2009, 2000 or 2020, and HTTPS then
# fails as "not yet valid". NTP first (it needs no TLS); else the Date of a
# plain HTTP answer — only ever FORWARD, and never earlier than the medium's
# own commit time (nix's signatures, not TLS, decide what is installed).
clock_wrong() { [ "$(wall)" -lt "$NOT_BEFORE" ]; }
fix_clock() {
  local t0 d="" when
  set_state clock clock; S[step]=1; publish
  timedatectl set-ntp true >/dev/null 2>&1
  t0=$(now)
  while [ $(( $(now) - t0 )) -lt "$NTP_WAIT" ]; do
    if [ "$(timedatectl show -p NTPSynchronized --value 2>/dev/null)" = yes ] && ! clock_wrong; then
      say_log "the clock: set by NTP"
      return 0
    fi
    sleep "$TICK"; tui_tick; power_tick
  done
  d=$(curl -sI --max-time 8 "$CACHE_HTTP/" 2>/dev/null | tr -d '\r' | sed -n 's/^[Dd]ate: *//p' | head -n1)
  when=""
  [ -n "$d" ] && when=$(date -d "$d" +%s 2>/dev/null)
  [[ "$when" =~ ^[0-9]+$ ]] || when=0
  [ "$when" -ge "$NOT_BEFORE" ] || when=$NOT_BEFORE
  if [ "$when" -gt "$(wall)" ]; then
    from="the time the medium was made"
    [ -n "$d" ] && from="an HTTP Date"
    date -s "@$when" >/dev/null 2>&1 && say_log "the clock: set forward to $(date -d "@$when" -u '+%F %T') UTC, from $from"
  fi
  return 0
}

# ── the rebuild lock: another of the system's jobs holding it ─────────────
lock_holder() {   # the unit holding the rebuild lock, if it is not our build
  local dev ino want pid unit l
  [ -e "$LOCKFILE" ] || return 0
  ino=$(stat -c %i "$LOCKFILE" 2>/dev/null) || return 0
  dev=$(stat -c '%Hd %Ld' "$LOCKFILE" 2>/dev/null) || return 0
  want=$(printf '%02x:%02x:%s' ${dev% *} ${dev#* } "$ino")
  while IFS= read -r l; do
    [[ $l == *'->'* ]] && continue
    set -- $l
    [ "${6:-}" = "$want" ] || continue
    pid=$5
    unit=$(sed -n 's#^0::.*/\([^/]*\.service\)$#\1#p' "/proc/$pid/cgroup" 2>/dev/null | head -n1)
    [ "$unit" = golem-setup-build.service ] && return 0
    # (Named by its unit; a process outside one by its own name.)
    [ -n "$unit" ] || unit=$(cat "/proc/$pid/comm" 2>/dev/null)
    printf '%s\n' "${unit%.service}"
    return 0
  done < "$PROC_LOCKS" 2>/dev/null
  return 0
}

# ── the build ─────────────────────────────────────────────────────────────
rung=r1; lowmem=0; fails=0; gc_done=0; carried=0; floor=0
reader=""
load_kept() {
  local k v
  [ -f "$kept_file" ] || return 0
  while IFS='=' read -r k v; do
    case $k in
      carried) [[ $v =~ ^[0-9]+$ ]] && carried=$v ;;
      floor) [[ $v =~ ^[0-9]+$ ]] && floor=$v ;;
      rung) [[ $v =~ ^r[12]$ ]] && rung=$v ;;
    esac
  done < "$kept_file"
}
save_kept() {
  persist "$kept_file" "$(printf 'carried=%s\nfloor=%s\nrung=%s\n' "$carried" "$floor" "$rung")"$'\n'
}
reader_start() {
  rm -f "$RUN/progress"
  setsid bash -c 'exec tail -n +1 -F "$1" 2>/dev/null | jq -nrR --unbuffered --argjson carried "$2" --argjson floor "$3" -f "$4" > "$5"' \
    _ "$log" "$carried" "$floor" "$PROGRESS" "$RUN/progress" </dev/null &
  reader=$!
}
reader_stop() {
  [ -n "$reader" ] || return 0
  sleep 0.5
  kill -- -"$reader" 2>/dev/null || kill "$reader" 2>/dev/null
  wait "$reader" 2>/dev/null
  reader=""
}
worker_active() {
  case "$(systemctl is-active golem-setup-build.service 2>/dev/null)" in
    active | activating | deactivating | reloading) return 0 ;;
  esac
  return 1
}
building=0; paused=0; last_bytes=-1; bytes_at=0
start_try() {
  local n=0
  [ -f "$tries_file" ] && n=$(cat "$tries_file" 2>/dev/null)
  [[ $n =~ ^[0-9]+$ ]] || n=0
  persist "$tries_file" "$((n + 1))"$'\n'
  printf '%s\n' "$rung" > "$RUN/rung"
  if [ "$lowmem" = 1 ]; then echo lowmem > "$RUN/options"; else : > "$RUN/options"; fi
  rm -f "$RUN/worker.rc"
  install -d -m 700 "$VAR/setup"
  : > "$log"
  save_kept
  reader_start
  say_log "try $((n + 1)): $rung${lowmem:+$([ "$lowmem" = 1 ] && echo ', one build at a time')}"
  systemctl start --no-block golem-setup-build.service
  building=1; paused=0; last_bytes=-1; bytes_at=$(now)
  set_state prepare prepare; S[step]=2; bar 5
  S[prep_since]=$(now)
}

# Reads the build's progress into the screen's state.
progress_tick() {
  local line pct done total bd bt phase kept mb_d mb_t
  line=$(tail -n 1 "$RUN/progress" 2>/dev/null) || line=""
  [ -n "$line" ] || return 0
  read -r pct done total bd bt phase kept <<< "$line"
  [[ $pct =~ ^[0-9]+$ ]] || return 0
  bar "$pct"
  mb_d=$(( (done + 524288) / 1048576 )); mb_t=$(( (total + 524288) / 1048576 ))
  [ "$mb_t" -ge "$mb_d" ] || mb_t=$mb_d
  S[dl_done]=$mb_d; S[dl_total]=$mb_t; S[builds_done]=$bd; S[builds_total]=$bt
  case $phase in
    download)
      set_state download download "$mb_d" ; S[arg2]=$mb_t; S[step]=2
      if [ "$done" != "$last_bytes" ]; then last_bytes=$done; bytes_at=$(now); S[stall]=0
      elif [ $(( $(now) - bytes_at )) -ge "$STALL_AFTER" ]; then S[stall]=1; fi ;;
    build | done) set_state build build; S[step]=3; S[stall]=0 ;;
    *) set_state prepare prepare; S[step]=2 ;;
  esac
  return 0
}

# What a try that ended was: ok, network, nocache, enospc, oom, build.
classify() {
  local rc=$1 result
  result=$(systemctl show -p Result --value golem-setup-build.service 2>/dev/null)
  if [ "$rc" = 0 ]; then
    if [ ! -e "$pending" ] && [ "$(readlink -f "$PROFILE")" != "$(readlink -f "$BOOTED")" ]; then echo ok; return; fi
    echo build; return
  fi
  [ "$rc" = 76 ] && { echo nocache; return; }
  [ "$rc" = 75 ] && { echo network; return; }
  if [ "$result" = oom-kill ] || [ "$rc" = 137 ]; then echo oom; return; fi
  if tail -c 65536 "$log" 2>/dev/null | grep -qiE 'unable to download|could not resolve|couldn.t resolve|connection reset|connection refused|timed out|timeout was reached|network is unreachable|failed to connect|ssl connect error|HTTP error 5[0-9][0-9]|stalled'; then
    echo network; return
  fi
  probe
  if ! online; then echo network; return; fi
  if tail -c 65536 "$log" 2>/dev/null | grep -qi 'no space left on device'; then echo enospc; return; fi
  local avail
  avail=$(df -Pk "$STORE" 2>/dev/null | awk 'NR == 2 { print $4 }')
  if [[ $avail =~ ^[0-9]+$ ]] && [ "$avail" -lt 524288 ]; then echo enospc; return; fi
  echo build
}

climb() {
  case $rung in
    r1) rung=r2; fails=0; gc_done=0; lowmem=0
        say_log "the ladder: the version as installed (r2)"
        save_kept; return 0 ;;
    *)  say_log "the ladder: the desktop of today, the build in the background (r3)"
        hand_over failed ;;
  esac
}

# A try ended: what next.
try_ended() {
  local rc kind line
  reader_stop
  rc=$(cat "$RUN/worker.rc" 2>/dev/null)
  [[ $rc =~ ^[0-9]+$ ]] || rc=1
  line=$(tail -n 1 "$RUN/progress" 2>/dev/null) || line=""
  if [ -n "$line" ]; then
    set -- $line
    [[ ${7:-} =~ ^[0-9]+$ ]] && carried=$((carried + $7))
    [[ ${1:-} =~ ^[0-9]+$ ]] && [ "$1" -gt "$floor" ] && floor=$1
  fi
  building=0
  kind=$(classify "$rc")
  say_log "the try ended: exit $rc — $kind"
  [ "$kind" = network ] || net_tries=0
  case $kind in
    ok) finish; return ;;
    nocache) climb ;;
    network) phase=wait-net; net_tries=$((net_tries + 1)); net_at=$(now) ;;
    oom)
      if [ "$lowmem" = 0 ]; then lowmem=1; else climb; fi ;;
    enospc)
      if [ "$gc_done" = 0 ]; then
        gc_done=1
        say_log "the disk is full: collecting what nothing holds"
        nix-store --gc >/dev/null 2>&1
      else climb; fi ;;
    build)
      fails=$((fails + 1))
      [ "$fails" -lt 2 ] || climb ;;
  esac
  save_kept
}

# ── the end of the screen: the machine's own system, or the desktop now ───
finish() {
  local t0 trial
  S[step]=4; S[pct]=100; set_state finish finish
  S[stall]=0; S[long]=0
  rm -f "$kept_file"
  if command -v golem-trial >/dev/null 2>&1; then
    trial=$(golem-trial status 2>/dev/null)
    if [[ $trial == *"new="* ]] && [[ $trial != *"golem_trial=new"* ]]; then
      say_log "the next start's trial is not armed: it starts the new system without one"
    fi
  fi
  [ -e "$CRYPT" ] && S[crypt]=1
  publish
  # The medium still in: the menu would start the installer again.
  if [ -e "$MEDIUM" ]; then
    S[usb]=1; publish
    say_log "the installer's memory stick is still in: waiting for it to be taken out"
    while [ -e "$MEDIUM" ]; do sleep "$TICK"; tui_tick; power_tick; done
    S[usb]=0; publish
  fi
  t0=$(now)
  while [ $(( $(now) - t0 )) -lt "$DONE_HOLD" ]; do sleep "$TICK"; tui_tick; done
  set_state reboot finish; publish
  say_log "done: restarting into this machine's own system"
  rm -f "$tries_file" "$deferred"
  ask_power reboot
}

# The restart (or the clean power-off), asked until it is taken. Inhibitors
# are not asked about (-i): the screen's own stdin is a terminal, and systemctl
# would then refuse while any program held one. A restart that is never taken
# is no dead end either: the build is done and the pending file gone, so the
# desktop of today starts and the next start is this machine's own system.
ask_power() {
  local n
  for n in 1 2 3; do
    if systemctl -i "$1" </dev/null; then
      # (The restart takes the machine; the desktop's start is cancelled with it.)
      sleep "${GOLEM_SETUP_POWER_WAIT:-120}"
      exit 0
    fi
    say_log "systemctl $1 was refused (try $n)"
    sleep 5
  done
  rm -f "$RUN/active"
  [ "$1" = reboot ] && systemctl start --no-block golem-first-boot.service
  exit 0
}

# R3's word on the desktop (the design's "a diary line and a notice"): a note
# the owner's session reads and says once (setup-screen.nix,
# golem-setup-later-notice), gone when the machine's own system starts
# (finished.sh). Not after "use it now": the person chose it, and the screen
# said what follows.
later_notice() {
  install -d -m 755 "$NOTICES" 2>/dev/null
  date +%s > "$NOTICES/setup-later.tmp" && chmod 644 "$NOTICES/setup-later.tmp" && mv -f "$NOTICES/setup-later.tmp" "$NOTICES/setup-later"
  return 0
}

# R3, or the person's "use it now": the desktop of today, and the build
# finishing in the background (first-boot.nix's job: when the desktop is
# up, three tries, again every hour).
hand_over() {   # failed | deferred
  local why=$1 t0
  set_state handover "$([ "$why" = deferred ] && echo deferred || echo handover)"; publish
  if [ "$why" = deferred ]; then
    : > "$deferred"
    golem-diary "Could not finish setting up this computer yet" -- job=setup who=you why="You chose to use the computer now"
  else
    : > "$handed"
    rm -f "$deferred"
    golem-diary "Could not finish setting up this computer yet" -- job=setup ok=no why="It finishes by itself in the background"
    later_notice
  fi
  [ "$building" = 1 ] && worker_active && systemctl stop --no-block golem-setup-build.service
  reader_stop
  rm -f "$RUN/active"
  systemctl start --no-block golem-first-boot.service
  t0=$(now)
  while [ $(( $(now) - t0 )) -lt 3 ]; do sleep "$TICK"; tui_tick; done
  say_log "handed over to the desktop ($why)"
  exit 0
}

# ── the power, every few seconds ──────────────────────────────────────────
power_tick() {
  local t; t=$(now)
  [ $((t - power_at)) -ge "$POWER_EVERY" ] || return 0
  power_at=$t
  read_power
  inhibit
  S[battery]=${batt:-}
  if [ "$on_battery" = 0 ]; then S[power]=ac
  elif [ "${batt:-100}" -le 5 ]; then S[power]=critical
  elif [ "${batt:-100}" -le 7 ]; then S[power]=low
  else S[power]=battery; fi
  case ${S[power]} in
    critical)
      set_state poweroff poweroff; publish
      say_log "the battery is at ${batt} %: turning off cleanly; the next start goes on"
      if [ "$building" = 1 ]; then systemctl stop --no-block golem-setup-build.service; reader_stop; fi
      sleep 3
      ask_power poweroff ;;
    low)
      if [ "$building" = 1 ] && [ "$paused" = 0 ]; then
        say_log "the battery is at ${batt} %: the build waits for the charger"
        paused=1
        systemctl stop --no-block golem-setup-build.service
      fi ;;
    *)
      if [ "$paused" = 1 ]; then
        say_log "the charger: the build goes on"
        paused=2   # (the try that was stopped ends below, and starts again)
      fi ;;
  esac
}

# ── the start ─────────────────────────────────────────────────────────────
trap 'S[state]=shutdown; S[cause]=shutdown; publish; : > "$RUN/stopping"; [ -z "$inhibitor" ] || kill "$inhibitor" 2>/dev/null; reader_stop; sleep 1; exit 0' TERM
trap 'exit 130' INT
cleanup() {
  [ -z "$inhibitor" ] || kill "$inhibitor" 2>/dev/null
  reader_stop
  return 0
}
trap cleanup EXIT
install -d -m 755 "$RUN"
install -d -m 700 "$VAR"
rm -f "$RUN/request" "$RUN/stopping" "$RUN/worker.rc"
: > "$RUN/active"
exec 3<&0
since=$(now)
S[since]=$since
n=$(cat "$tries_file" 2>/dev/null || echo 0)
[[ $n =~ ^[0-9]+$ ]] || n=0
[ "$n" -gt 0 ] && S[resumed]=1
load_kept
[ "$floor" -le 97 ] || floor=97
S[pct]=$floor    # (after a power cut, the bar where it stood)
publish
tui_tick
read_power; inhibit; power_at=$(now)

# After "use it now" (decision 2): the next start looks for the internet a
# few seconds, and goes straight to the desktop without it.
if [ -e "$deferred" ]; then
  t0=$(now)
  while [ $(( $(now) - t0 )) -lt "$DEFER_PROBE" ]; do
    probe
    online && break
    sleep "$TICK"; tui_tick
  done
  if ! online; then
    set_state handover deferred; publish
    rm -f "$RUN/active"
    systemctl start --no-block golem-first-boot.service
    say_log "still no internet: the desktop, as the person chose"
    exit 0
  fi
  rm -f "$deferred"
fi

phase=connect; offline_since=$(now); probe_at=0; net_tries=0; net_at=0; gh_down_since=0
while :; do
  tui_tick
  power_tick
  handle_request
  if [ $(( $(now) - since )) -ge "$LONG_AFTER" ]; then S[long]=1; fi
  case $phase in
    connect)
      S[step]=1
      if [ $(( $(now) - probe_at )) -ge "$PROBE_EVERY" ]; then probe; probe_at=$(now); read_devices; fi
      if online && ! clock_wrong; then
        S[offer]=0; S[wifi_err]=""
        [ "$connected_ssid" != "" ] && S[net]=$connected_ssid
        bar 3
        phase=build; continue
      fi
      # A clock before the medium was made: set it once something answers
      # (a TLS refusal is the clock's own symptom). Offline, the network first.
      if clock_wrong && { online || [ "$probe_why" = tls ] || [ "$probe_why" = portal ]; }; then
        fix_clock; probe_at=0; continue
      fi
      # Why there is no internet, and what to do about it — with the actions
      # this machine has: the Wi-Fi list only where a Wi-Fi card can use it.
      # A Wi-Fi network is named; a cable is said to be one ("by cable").
      if [ "$radio" = soft ]; then radio_on; fi
      wifi_usable=0; [ "$wifi_dev" = 1 ] && [ "$radio" != hard ] && wifi_usable=1
      if [ -n "$connected_ssid" ] && [ "$probe_why" = portal ]; then set_state wifi portal "$connected_ssid"
      elif [ -n "$connected_ssid" ]; then set_state wifi no-internet "$connected_ssid"
      elif [ "$wired" = 1 ] && [ "$wifi_usable" = 1 ]; then
        if [ "$probe_why" = portal ]; then set_state wifi cable-portal-wifi; else set_state wifi cable-wifi; fi
      elif [ "$wired" = 1 ]; then
        if [ "$probe_why" = portal ]; then set_state connect cable-portal; else set_state connect cable; fi
      elif [ "$wifi_dev" = 1 ] && [ "$radio" = hard ]; then set_state connect hardblock
      elif [ "$wifi_dev" = 1 ]; then set_state wifi choose
      else set_state connect no-device; fi
      every=$SCAN_EVERY; [ "$(now)" -ge "$rescan_until" ] || every=$RESCAN_EVERY
      if [ "${S[state]}" = wifi ] && [ $(( $(now) - scan_at )) -ge "$every" ]; then scan; fi
      # (A Wi-Fi card that finds no network: the cable, or the phone — once a
      # radio just turned back on has had its time to look.)
      if [ ! -s "$RUN/wifi" ] && [ "$(now)" -ge "$rescan_until" ]; then
        case ${S[cause]} in
          choose) set_state connect no-device ;;
          cable-wifi) set_state connect cable ;;
          cable-portal-wifi) set_state connect cable-portal ;;
        esac
      fi
      if [ $(( $(now) - offline_since )) -ge "$OFFER_AFTER" ]; then S[offer]=1; fi
      ;;
    wait-net)
      # A network failure never climbs: it waits, and says so.
      S[stall]=0
      if [ $(( $(now) - probe_at )) -ge "$PROBE_EVERY" ]; then probe; probe_at=$(now); fi
      set_state wait-net waiting-net
      b=${BACKOFF[$(( net_tries > ${#BACKOFF[@]} ? ${#BACKOFF[@]} - 1 : net_tries - 1 ))]}
      if [ "$rung" = r1 ] && online && [ "$probe_github" != ok ]; then
        [ "$gh_down_since" != 0 ] || gh_down_since=$(now)
        if [ $(( $(now) - gh_down_since )) -ge "$GITHUB_WAIT" ]; then
          say_log "GitHub has not answered for $GITHUB_WAIT s, the cache does: the version as installed"
          climb; gh_down_since=0; net_tries=0; phase=build; continue
        fi
      elif [ "$probe_github" = ok ]; then gh_down_since=0
      fi
      if online && [ $(( $(now) - net_at )) -ge "$b" ] && { [ "$rung" != r1 ] || [ "$probe_github" = ok ]; }; then
        phase=build; continue
      fi
      if ! online && [ $(( $(now) - net_at )) -ge "$OFFER_AFTER" ]; then
        # Gone for a while: back to the connection step (its Wi-Fi list, its offer).
        phase=connect; offline_since=$net_at; continue
      fi
      ;;
    build)
      if [ "$building" = 0 ]; then
        if [ "$paused" = 1 ] || [ "${S[power]:-ac}" = low ]; then set_state battery-pause battery-low "${batt:-}"
        else paused=0; start_try; fi
      elif worker_active; then
        progress_tick
        holder=$(lock_holder)
        if [ -n "$holder" ]; then set_state waiting-lock lock "$holder"; fi
        if [ "$paused" = 1 ]; then set_state battery-pause battery-low "${batt:-}"; fi
      else
        progress_tick
        if [ "$paused" != 0 ]; then
          # Stopped for the battery: not a failure, and nothing to climb.
          reader_stop
          line=$(tail -n 1 "$RUN/progress" 2>/dev/null) || line=""
          if [ -n "$line" ]; then set -- $line; [[ ${7:-} =~ ^[0-9]+$ ]] && carried=$((carried + $7)); fi
          building=0; save_kept
          [ "$paused" = 2 ] && paused=0
          [ "$paused" = 1 ] && set_state battery-pause battery-low "${batt:-}"
        else
          try_ended
        fi
      fi
      ;;
  esac
  publish
  sleep "$TICK"
done
