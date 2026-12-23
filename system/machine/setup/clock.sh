# setup/clock.sh — THE CLOCK, shared by the "Finishing the installation" screen
# (run.sh) and the installer's build of this machine's own system
# (install-build.sh): one code, sourced. Needs NOT_BEFORE, NTP_WAIT, TICK,
# CACHE_HTTP and say_log; calls clock_begin once and clock_tick every TICK
# while it waits for NTP (no-ops here: a caller redefines them after sourcing).
# shellcheck shell=bash
clock_begin() { :; }
clock_tick() { :; }

# Seconds that only go forward (/proc/uptime): every wait and every "for how
# long" is measured with these. The wall clock is what this screen may put
# right — from 2009 to today in one step — and a wait measured with it ended
# the moment NTP set the clock (fix_clock never saw NTP's answer, and every
# timer here, "taking longer than usual" too, ran out at once: checks.setup-vm,
# clock-ntp). The wall clock (wall) is only asked whether it is wrong.
now() { local up; { read -r up _ < /proc/uptime; } 2>/dev/null && [ -n "$up" ] && { echo "${up%.*}"; return; }; date +%s; }
wall() { date +%s; }

# A dead CMOS battery starts the machine in 2009, 2000 or 2020, and HTTPS then
# fails as "not yet valid". NTP first (it needs no TLS); else the Date of a
# plain HTTP answer — only ever FORWARD, and never earlier than the medium's
# own commit time (nix's signatures, not TLS, decide what is installed).
clock_wrong() { [ "$(wall)" -lt "$NOT_BEFORE" ]; }
fix_clock() {
  local t0 d="" when
  clock_begin
  timedatectl set-ntp true >/dev/null 2>&1
  t0=$(now)
  while [ $(( $(now) - t0 )) -lt "$NTP_WAIT" ]; do
    if [ "$(timedatectl show -p NTPSynchronized --value 2>/dev/null)" = yes ] && ! clock_wrong; then
      say_log "the clock: set by NTP"
      return 0
    fi
    sleep "$TICK"; clock_tick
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
