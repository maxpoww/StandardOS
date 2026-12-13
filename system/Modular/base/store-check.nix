# base/store-check — every path's contents against its hash, weekly, and
# whatever is damaged fetched again. Moved out of base/nix.nix (2026-10-17)
# so the dev box, whose nix settings are its own (channels), runs the same
# check as every installed Standard (parity P20; Max: "make it work as any
# other Standard machine").
{ config, pkgs, ... }:

let
  unplugged = config.standard.update.unpluggedCommand;   # base/update-wait.nix
in
{
  imports = [ ./quiet-login.nix ];

  # A WEEKLY store check: every path's contents against its hash, and
  # whatever is damaged fetched again (--repair). A store can be damaged
  # without anyone noticing — the ASUS's power cut on 2026-10-03 left two
  # paths "modified" that Nix trusted as valid (before fsync-store-paths),
  # and a failing disk does the same. Idle IO, after the desktop is up
  # (base/quiet-login's gate), caught up if the laptop was off.
  #
  # ON A SPINNING DISK, ONLY WHILE NOBODY IS AT THE COMPUTER (2026-12-13).
  # It reads the whole store: on the ASUS (a 2013 disk, encrypted) that is
  # about 45 minutes of a disk too busy for anything else — the idle IO
  # class does not reach through the encryption — and it ran right after a
  # start, with the owner at the keyboard ("se siente bastante pesado";
  # Max: run it when nobody uses it, stop when they come back). So there it
  # waits, touching nothing, until the screen has been locked (or nobody has
  # been at the seat) for a whole minute, on the charger; it stops within
  # two seconds of the owner coming back and starts over at the next lock.
  # While it only waits it leaves /run/golem-store-check-waits, so the idle
  # sleep does not wait for it (home/idle.nix); while it reads, the sleep
  # does (two hours at most), so a night on the charger finishes it. Stopped,
  # never paused: a paused check would keep the store's collector lock while
  # the owner works. A solid-state disk runs it at once, as before.
  systemd.services.golem-store-check = {
    description = "Golem: check the store's contents and repair what is damaged";
    restartIfChanged = false;   # as nix-gc (store-gc.nix): a switch never starts it
    path = [ config.nix.package pkgs.util-linux pkgs.procps pkgs.gnugrep pkgs.coreutils config.systemd.package unplugged ];
    serviceConfig = {
      Type = "oneshot";
      Nice = 19;
      IOSchedulingClass = "idle";
      Slice = "golem.slice";   # the processor time nobody else wants (./update-wait.nix)
      ExecStartPre = [ "${config.standard.quietLogin}/bin/golem-quiet-login" ];
      TimeoutStartSec = "infinity";
    };
    script = ''
      # (GOLEM_CHECK_*: the check's own, checks.store-check.)
      mark=''${GOLEM_CHECK_MARK:-/run/golem-store-check-waits}
      quietfor=''${GOLEM_CHECK_QUIET:-60} step=''${GOLEM_CHECK_STEP:-5} poll=''${GOLEM_CHECK_POLL:-2}
      out=$(mktemp)
      trap 'rm -f "$out" "$mark"' EXIT
      report() {
        bad=$(grep -c "was modified" "$out" || true)
        echo "golem-store-check: $bad damaged path(s) found and repaired"
        grep "was modified" "$out" || true
      }

      # Anywhere down the store's device stack (LVM, encryption): spinning?
      # (A bind mount reads "device[/path]".)
      src=$(findmnt -no SOURCE --target /nix/store 2>/dev/null || true)
      src=''${src%%\[*}
      if [ -z "$src" ] || ! lsblk -s -no ROTA "$src" 2>/dev/null | grep -q 1; then
        nix-store --verify --check-contents --repair > "$out" 2>&1 || true
        report
        exit 0
      fi

      # Nobody at the computer: on the charger, and the lock screen up, or
      # nobody at the seat, or only the login screen there.
      away() {
        if golem-unplugged > /dev/null; then return 1; fi
        if pgrep -x hyprlock > /dev/null; then return 0; fi
        s=$(loginctl show-seat seat0 -p ActiveSession --value 2>/dev/null || true)
        if [ -z "$s" ]; then return 0; fi
        [ "$(loginctl show-session "$s" -p Class --value 2>/dev/null || true)" = greeter ]
      }

      : > "$mark"
      echo "golem-store-check: a spinning disk — it checks only while nobody is at the computer (locked, on the charger)"
      while :; do
        # A whole minute away first: not for a glance away from the screen.
        quiet=0
        while [ "$quiet" -lt "$quietfor" ]; do
          if away; then quiet=$((quiet + step)); else quiet=0; fi
          sleep "$step"
        done
        rm -f "$mark"
        echo "golem-store-check: nobody at the computer — checking"
        nix-store --verify --check-contents --repair > "$out" 2>&1 &
        pid=$!
        back=0
        while kill -0 "$pid" 2>/dev/null; do
          if ! away; then
            back=1
            kill "$pid" 2>/dev/null || true
            break
          fi
          sleep "$poll"
        done
        wait "$pid" 2>/dev/null || true
        if [ "$back" = 0 ]; then
          report
          exit 0
        fi
        : > "$mark"
        echo "golem-store-check: someone is back — stopped; it starts over the next time nobody is there"
      done
    '';
  };
  systemd.timers.golem-store-check = {
    wantedBy = [ "timers.target" ];
    timerConfig = { OnCalendar = "weekly"; Persistent = true; RandomizedDelaySec = "6h"; };
  };
}
