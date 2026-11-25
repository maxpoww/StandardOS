# base/update-wait-commands — the programs of ./update-wait.nix (its header
# says what they are for), in a file of their own so that the check builds
# them alone (checks.update-wait: ./update-wait-test.nix).
{ pkgs, lib, owner, hasDesktop, holdDays, busyMostDays, diary ? null
, systemctl ? "${pkgs.systemd}/bin/systemctl"
}:

let
  # Where the desktop may read it (the folder is 0755, its files 0644; only
  # root writes there). These files never leave the machine.
  notes = "/var/lib/golem-notices";
  holdFile = "${notes}/update-hold-until";
in
rec {
  held = pkgs.writeShellApplication {
    name = "golem-update-held";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      # Answers 0 and prints when the hold ends (seconds since 1970) while
      # updates are held; answers 1 when they are not.
      f=${holdFile}
      [ -f "$f" ] || exit 1
      until=""
      IFS= read -r until < "$f" || true
      [[ "$until" =~ ^[0-9]{1,12}$ ]] || exit 1
      now=$(date +%s)
      # Further away than a hold can be is no hold (it was set while the
      # clock was wrong: a dead clock battery, then the network's time).
      if [ "$until" -gt "$now" ] && [ "$until" -le $(( now + ${toString holdDays} * 86400 + 3600 )) ]; then
        echo "$until"
        exit 0
      fi
      exit 1
    '';
  };

  hold = pkgs.writeShellApplication {
    name = "golem-update-hold";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      # golem-update-hold on | off — root's half of `update hold`.
      case "''${1:-}" in
        on)
          install -d -m 755 ${notes}
          echo $(( $(date +%s) + ${toString holdDays} * 86400 )) > ${holdFile}.new
          chmod 644 ${holdFile}.new
          mv -f ${holdFile}.new ${holdFile}
          ${lib.optionalString (diary != null) ''${diary}/bin/golem-diary "Updates are held for two weeks" -- job=hold who=you undo=hold-off''}
          ;;
        off)
          if [ -e ${holdFile} ]; then
            rm -f ${holdFile}
            ${lib.optionalString (diary != null) ''${diary}/bin/golem-diary "Updates are no longer held" -- job=hold who=you''}
          fi
          ;;
        *) echo "golem-update-hold: on, or off" >&2; exit 2 ;;
      esac
    '';
  };

  busy = pkgs.writeShellApplication {
    name = "golem-busy";
    runtimeInputs = [ pkgs.coreutils pkgs.findutils ];
    # Answers 0 while the owner's session says a game or a film fills the
    # screen: a plain file, touched in the last two minutes.
    text =
      if !hasDesktop then ''
        exit 1   # no desktop here: nobody is ever busy
      '' else ''
        # (GOLEM_BUSY_RUN: the check's own runtime folder, checks.update-wait.)
        run="''${GOLEM_BUSY_RUN:-}"
        if [ -z "$run" ]; then
          uid=$(id -u ${lib.escapeShellArg owner} 2>/dev/null) || exit 1
          run="/run/user/$uid"
        fi
        found=$(find "$run/standard" -maxdepth 1 -name busy -type f -mmin -2 2>/dev/null || true)
        [ -n "$found" ]
      '';
  };

  waitBusy = pkgs.writeShellApplication {
    name = "golem-wait-busy";
    runtimeInputs = [ busy pkgs.coreutils ];
    text = ''
      # golem-wait-busy [--unless FILE]: waits while the owner is busy, and
      # answers 0 when the job may start. With --unless, a job the owner
      # asked for (FILE is there) does not wait.
      if [ "''${1:-}" = --unless ] && [ -e "''${2:-/nonexistent}" ]; then exit 0; fi
      # (GOLEM_BUSY_STATE and GOLEM_BUSY_STEP are the check's, as
      # golem-busy's GOLEM_BUSY_RUN is: checks.update-wait.)
      state="''${GOLEM_BUSY_STATE:-/var/lib/golem}"
      step="''${GOLEM_BUSY_STEP:-60}"
      since="$state/busy-since"
      most=$(( ${toString busyMostDays} * 86400 ))
      said=0
      while golem-busy; do
        now=$(date +%s)
        from=""
        if [ -s "$since" ]; then IFS= read -r from < "$since" || true; fi
        # (None yet, not a number, or from a clock that was ahead: from now.)
        if ! [[ "$from" =~ ^[0-9]{1,12}$ ]] || [ "$from" -gt "$now" ]; then
          install -d -m 700 "$state"
          echo "$now" > "$since"
          from=$now
        fi
        if [ $(( now - from )) -ge "$most" ]; then
          echo "golem-wait-busy: waited ${toString busyMostDays} days for a quiet moment — going ahead"
          exit 0
        fi
        if [ "$said" = 0 ]; then
          echo "golem-wait-busy: a game or a film fills the screen — waiting for it to end"
          said=1
        fi
        sleep "$step"
      done
      rm -f "$since"
      exit 0
    '';
  };

  # golem-yield UNIT [WEIGHT] — a job that is ALREADY UNDER WAY when the owner
  # starts a game or a film gives way to it: for as long as this runs (the
  # job starts it beside itself and ends it with itself), UNIT gets only the
  # processor time nobody else wants while the owner is busy, and its own
  # WEIGHT again when they are not. The job goes on, slowly; it is never
  # stopped. (A job cannot be frozen instead: systemd refuses a one-shot
  # that is running — "Unit has a pending job" — and a frozen build would
  # keep the rebuild lock, and whatever else it held, for the whole game.
  # Measured on 2026-11-25, updates/RUNBOOK.md.)
  yield = pkgs.writeShellApplication {
    name = "golem-yield";
    bashOptions = [ "nounset" "pipefail" ];
    runtimeInputs = [ busy pkgs.coreutils ];
    text = ''
      unit=''${1:?golem-yield: which unit}
      weight=''${2:-100}
      # (GOLEM_BUSY_STEP: the check's, as golem-wait-busy's.)
      step="''${GOLEM_BUSY_STEP:-15}"
      state=own
      own_again() {
        if [ "$state" = idle ]; then
          ${systemctl} set-property --runtime "$unit" CPUWeight="$weight" 2> /dev/null || true
          state=own
          echo "golem-yield: $unit has its own share of the processor again"
        fi
      }
      trap 'own_again; exit 0' TERM INT
      trap 'own_again' EXIT
      while :; do
        if golem-busy; then
          if [ "$state" = own ] && ${systemctl} set-property --runtime "$unit" CPUWeight=idle 2> /dev/null; then
            state=idle
            echo "golem-yield: a game or a film fills the screen — $unit works on idle time only"
          fi
        else
          own_again
        fi
        sleep "$step" &
        wait $! || true
      done
    '';
  };
}
