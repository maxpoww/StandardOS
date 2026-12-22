# base/quiet-login — heavy background jobs wait until the owner's desktop is UP.
#
# WHY (ThinkPad on a USB spinning disk, 2026-10-01): the first boot after an
# install showed a black screen with a pointer for ~50 s before the dock and
# the bar appeared. The dock itself needs ~7 s of cold reads there (its
# libraries 6.7 s, fonts 5.4 s, measured on a quiet disk). The rest was
# golem-first-boot's rebuild (30 s after boot) seeking the same disk: with it
# running, the disk gave the login 20 MB/s instead of 55 and LLVM alone took
# 34 s to read instead of 2.7. IOSchedulingClass=idle (honoured, bfq) is not
# enough on a rotating disk: every seek the rebuild wins costs the login one.
# The same applies to nix-gc: a daily Persistent timer with no delay, so a
# laptop that was off at midnight collected garbage right at boot.
#
# The gate (ExecStartPre): wait until the desktop shell (the waverunner dock)
# has been running for 60 s — the login is over and its files are cached —
# or until 5 min after boot with nobody logged in (the machine is idle at the
# greeter; go ahead). A system without the desktop greeter does not wait.
# Nothing goes ahead while the first start's screen builds this machine's own
# system (/run/golem-setup/active, machine/setup-screen.nix): there is no
# desktop yet, and "5 min with nobody logged in" would open the gate under it.
{ config, pkgs, lib, ... }:

let
  hasDesktop = config.services.greetd.enable or false;
  # A WEAK MACHINE (the memory tier under 6 GB, or a GPU on the light
  # effects): its two cores and its disk are the owner's for the first
  # quarter of an hour, and the heavy work waits for a calm minute besides.
  # On the 2013 MacBook Air the store's collection ran 60 s after the dock
  # was up (Nice 0, best-effort I/O) while the apps were still indexing, and
  # the update's rebuild an hour in, 5 min of both cores (2026-10-29).
  weak = ((config.standard.hardware.ramMB or 0) > 0 && (config.standard.hardware.ramMB or 0) < 6144)
    || (config.standard.desktop.effects or "full") == "light";
  afterShell = if weak then 900 else 60;
  gate = pkgs.writeShellApplication {
    name = "golem-quiet-login";
    runtimeInputs = [ pkgs.procps pkgs.coreutils pkgs.gawk pkgs.getconf ];
    text = ''
      ${lib.optionalString (!hasDesktop) "exit 0"}
      hz=$(getconf CLK_TCK)
      # The dock's age on the MONOTONIC clock: `ps etimes` counts from the
      # wall-clock boot time, and a clock corrected after boot (a dead CMOS
      # battery: the laptop woke in 2020, NTP moved it to today) made every
      # process "6 years old" and opened the gate at once (Acer, 2026-10-03).
      shell_age() {
        local pid st
        # (…/bin/waverunner installed; …/release/waverunner on the dev box,
        # which runs its dock from the checkout.)
        pid=$(ps -eo pid=,args= | awk '$2 ~ /\/(bin|release)\/waverunner$/ { print $1; exit }')
        [ -n "$pid" ] || return 0
        st=$(cat "/proc/$pid/stat" 2>/dev/null) || return 0
        st=''${st##*) }   # after the command name (which may hold spaces)
        awk -v up="$(cut -d' ' -f1 /proc/uptime)" -v hz="$hz" '{ printf "%d\n", up - $20 / hz }' <<< "$st"
      }
      for _ in $(seq 1 720); do
        if [ -e /run/golem-setup/active ]; then sleep 5; continue; fi
        shell_age=$(shell_age)
        if [ -n "$shell_age" ] && [ "$shell_age" -ge ${toString afterShell} ]; then
          ${if weak then ''
          # A weak machine goes ahead only in a calm minute: the load of the
          # last minute under half its processors.
          load=$(cut -d' ' -f1 /proc/loadavg); cpus=$(getconf _NPROCESSORS_ONLN)
          if awk -v l="$load" -v c="$cpus" 'BEGIN { exit !(l * 2 < c) }'; then
            exit 0
          fi
          '' else "exit 0"}
        fi
        up=$(cut -d. -f1 /proc/uptime)
        if [ -z "$shell_age" ] && [ "$up" -ge 300 ]; then
          exit 0
        fi
        sleep 5
      done
      exit 0   # never hold a job forever (1 h cap)
    '';
  };
in
{
  options.standard.quietLogin = lib.mkOption {
    type = lib.types.package;
    internal = true;
    readOnly = true;
    default = gate;
    description = "Waits until the desktop is up (or the machine idles at the greeter) before heavy background work.";
  };

  config = {
    systemd.services.nix-gc.serviceConfig.ExecStartPre = lib.mkBefore [ "${gate}/bin/golem-quiet-login" ];
    systemd.services.nix-gc.serviceConfig.TimeoutStartSec = "infinity";
  };
}
